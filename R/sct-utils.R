#' Find SCT Executable Path
#'
#' Resolves the path to an SCT executable, checking `SCT_DIR` environment
#' variable first, then falling back to `Sys.which()`.
#'
#' @param cmd Character. The SCT command name (e.g., "sct_deepseg").
#' @return Character. Full path to the executable, or empty string if not found.
#' @keywords internal
sct_find_executable <- function(cmd) {
  check_single_path(cmd)
  sct_dir <- Sys.getenv("SCT_DIR", unset = "")
  if (nzchar(sct_dir)) {
    candidate <- file.path(sct_dir, "bin", cmd)
    if (sct_is_executable(candidate)) {
      return(candidate)
    }
  }
  path <- Sys.which(cmd)
  path <- unname(path)
  if (length(path) == 1L && nzchar(path) && sct_is_executable(path)) path else ""
}

#' Run an SCT Command
#'
#' Internal helper that executes an SCT command via `system2()`, captures
#' output, and returns a structured result list.
#'
#' @param cmd Character. Full SCT command name (e.g., "sct_deepseg").
#' @param args Character vector. Arguments to pass; each one is quoted with
#'   [shQuote()] before the command is run.
#' @param error_msg Character. Message on failure.
#' @param verbose Logical. Print command before running.
#' @return Named list with components: `exit_code`, `stdout`, `stderr`, `cmd`.
#' @keywords internal
sct_run <- function(cmd, args = character(), error_msg = NULL, verbose = TRUE) {
  exe <- sct_find_executable(cmd)
  if (!nzchar(exe)) {
    cli::cli_abort(c(
      "Cannot find {.cmd {cmd}} on PATH.",
      "i" = paste(
        "Set the {.envvar SCT_DIR} environment variable",
        "or add SCT to your PATH."
      ),
      "i" = "Install SCT from {.url https://spinalcordtoolbox.com}."
    ))
  }

  if (!is.character(args) || anyNA(args)) {
    cli::cli_abort("Command arguments must be character strings without missing values.")
  }
  raw_args <- args
  started <- Sys.time()
  # Quote every argument so that paths with spaces reach SCT intact.
  args <- vapply(as.character(args), shQuote, character(1), USE.NAMES = FALSE)
  full_cmd <- paste(c(exe, args), collapse = " ")
  if (verbose) {
    cli::cli_inform("Running: {.code {full_cmd}}")
  }

  result <- tryCatch(
    {
      stdout_file <- tempfile("sct_stdout_")
      stderr_file <- tempfile("sct_stderr_")
      on.exit(unlink(c(stdout_file, stderr_file)), add = TRUE)

      exit_code <- system2(
        command = exe,
        args = args,
        stdout = stdout_file,
        stderr = stderr_file,
        timeout = getOption("scimagR.command_timeout", 0)
      )

      list(
        exit_code = exit_code,
        stdout = readLines(stdout_file, warn = FALSE),
        stderr = readLines(stderr_file, warn = FALSE),
        cmd = full_cmd
      )
    },
    error = function(e) {
      list(
        exit_code = -1L,
        stdout = character(),
        stderr = conditionMessage(e),
        cmd = full_cmd
      )
    }
  )

  log_path <- getOption("scimagR.command_log")
  if (!is.null(log_path)) {
    check_single_path(log_path)
    dir.create(dirname(log_path), recursive = TRUE, showWarnings = FALSE)
    receipt <- list(
      cmd = cmd, executable = exe, args = raw_args,
      exit_code = as.integer(result$exit_code),
      stdout = result$stdout, stderr = result$stderr,
      start = format(started, "%Y-%m-%dT%H:%M:%OS6Z", tz = "UTC"),
      spatial_unit_policy = getOption("scimagR.unknown_spatial_units", "reject"),
      duration_seconds = as.numeric(difftime(Sys.time(), started,
        units = "secs"
      ))
    )
    cat(jsonlite::toJSON(receipt, auto_unbox = TRUE, null = "null"), "\n",
      file = log_path, append = TRUE, sep = ""
    )
  }

  if (result$exit_code != 0L) {
    msg <- error_msg %||% glue::glue("Command failed: {cmd}")
    diagnostics <- c(result$stdout, result$stderr)
    cli::cli_warn(c(
      msg,
      "x" = "Exit code: {result$exit_code}",
      "i" = "Output: {paste(utils::tail(diagnostics, 8), collapse = '\\n')}"
    ))
  }

  result
}

# Cache of SCT major versions, keyed by the path of `sct_version`.
.sct_cache <- new.env(parent = emptyenv())

#' Major Version of the Installed SCT
#'
#' Runs `sct_version` once per executable path and caches the result.
#'
#' @return Integer major version (e.g. `7L`), or `NA_integer_` when SCT is
#'   not installed or reports no version number (git installations print
#'   `git-<branch>-<commit>`).
#' @keywords internal
#' @noRd
sct_major_version <- function() {
  exe <- sct_find_executable("sct_version")
  if (!nzchar(exe)) {
    return(NA_integer_)
  }
  version_file <- file.path(dirname(dirname(exe)), "spinalcordtoolbox", "version.txt")
  info <- file.info(c(exe, version_file))
  signature <- paste(info$size, as.numeric(info$mtime), collapse = ":")
  cached <- .sct_cache[[exe]]
  if (is.list(cached) && identical(cached$signature, signature)) {
    return(cached$major)
  }
  probe <- sct_probe(exe)
  major <- if (probe$ok) parse_sct_major(probe$output) else NA_integer_
  if (is.na(major) && probe$ok && file.exists(version_file)) {
    major <- parse_sct_major(readLines(version_file, warn = FALSE))
  }
  assign(exe, list(signature = signature, major = major), envir = .sct_cache)
  major
}

# Parse the major version from `sct_version` output such as "6.4" or "7.3".
parse_sct_major <- function(x) {
  hit <- regmatches(x, regexpr("^[[:space:]]*[0-9]+\\.[0-9]+", x))
  if (length(hit) == 0L) {
    return(NA_integer_)
  }
  as.integer(sub("\\..*$", "", trimws(hit[[1L]])))
}

#' Task Arguments for `sct_deepseg`
#'
#' SCT 7.0 replaced `sct_deepseg -task <name>` with a positional task name
#' and renamed the tasks; SCT 7 prints a deprecation note and exits with
#' status 0 when it is given `-task`. This helper returns the arguments for
#' the installed version, using the SCT 7 form when the version is unknown.
#'
#' @param task Character. SCT 7 task name: `"spinalcord"` or
#'   `"lesion_sci_t2"`.
#' @param major Integer. SCT major version.
#' @return Character vector of arguments to put before the other options.
#' @keywords internal
#' @noRd
sct_deepseg_task_args <- function(task, major = sct_major_version()) {
  legacy <- c(
    spinalcord = "seg_sc_contrast_agnostic",
    lesion_sci_t2 = "seg_sc_lesion_t2w_sci"
  )
  if (!is.na(major) && major < 7L) {
    c("-task", legacy[[task]])
  } else {
    task
  }
}

# Strip a NIfTI extension (.nii or .nii.gz) from a file name.
nii_stem <- function(path) {
  sub("\\.nii(\\.gz)?$", "", path)
}

# NIfTI extension of a file name (".nii.gz", ".nii" or "").
nii_ext <- function(path) {
  ifelse(grepl("\\.nii\\.gz$", path), ".nii.gz",
    ifelse(grepl("\\.nii$", path), ".nii", "")
  )
}

# Warn and return FALSE when SCT exited with status 0 but did not write the
# file a wrapper expects.
sct_output_exists <- function(path, cmd) {
  if (sct_nonempty_file(path)) {
    return(TRUE)
  }
  cli::cli_warn(c(
    "{.cmd {cmd}} finished but did not write {.path {path}}.",
    "i" = "Check the SCT version and the messages printed by {.cmd {cmd}}."
  ))
  FALSE
}


sct_is_executable <- function(path) {
  file.exists(path) && !dir.exists(path) &&
    (.Platform$OS.type == "windows" || file.access(path, mode = 1L) == 0L)
}

sct_probe <- function(exe, args = character(), success = 0L) {
  if (!nzchar(exe)) {
    return(list(ok = FALSE, output = character()))
  }
  out <- suppressWarnings(tryCatch(
    system2(exe, args = args, stdout = TRUE, stderr = TRUE, timeout = 30),
    error = function(e) structure(character(), status = -1L)
  ))
  status <- attr(out, "status") %||% 0L
  list(
    ok = status %in% success && length(out) > 0L && !anyNA(out),
    output = as.character(out)
  )
}

sct_nonempty_file <- function(path) {
  is.character(path) && length(path) == 1L && !is.na(path) &&
    file.exists(path) && !dir.exists(path) && isTRUE(file.info(path)$size > 0)
}

# Validate images before any external tool sees them. Lesion masks may be empty;
# spinal cord masks may not. Soft masks retain values in [0, 1].
sct_validate_image <- function(path, reference = NULL, mask = FALSE,
                               allow_empty = FALSE, warn = TRUE) {
  reason <- tryCatch(
    {
      if (!sct_nonempty_file(path) || !grepl("\\.nii(\\.gz)?$", path)) {
        stop("missing, empty or unsupported NIfTI file")
      }
      # Check the on-disk payload before loading: NIfTI readers may pad missing
      # data with zeroes, which must not turn a truncated mask into a valid mask.
      con <- if (grepl("\\.gz$", path)) gzfile(path, "rb") else file(path, "rb")
      bytes <- tryCatch(
        {
          total <- 0
          first <- TRUE
          repeat {
            chunk <- readBin(con, "raw", n = 1048576L)
            if (first) {
              first <- FALSE
              sizes <- c(
                readBin(chunk, "integer", n = 1L, size = 4L, endian = "little"),
                readBin(chunk, "integer", n = 1L, size = 4L, endian = "big")
              )
              if (length(chunk) < 352L || !any(sizes %in% c(348L, 540L))) {
                stop("invalid or truncated NIfTI header")
              }
            }
            total <- total + length(chunk)
            if (!length(chunk)) break
          }
          total
        },
        warning = function(e) stop(conditionMessage(e)),
        finally = close(con)
      )
      header <- RNifti::niftiHeader(path)
      sct_spatial_units_mm(header)
      nd <- header$dim[[1L]]
      if (nd != 3L || !all(header$dim[2:4] > 0) ||
        !header$magic %in% c("n+1", "n+2") || header$bitpix <= 0) {
        stop("invalid 3D NIfTI header")
      }
      expected <- header$vox_offset + prod(as.double(header$dim[2:4])) * header$bitpix / 8
      if (!is.finite(expected) || expected <= header$vox_offset) stop("invalid voxel count")
      if (bytes < expected) stop("truncated voxel payload")
      image <- RNifti::readNifti(path)
      dims <- dim(image)
      if (length(dims) != 3L || any(dims < 1L)) stop("expected a 3D image")
      values <- as.numeric(image)
      if (length(values) != prod(dims) || !all(is.finite(values))) {
        stop("nonfinite or incomplete voxel data")
      }
      affine <- RNifti::xform(image)
      if (any(!is.finite(affine)) || abs(det(affine[1:3, 1:3])) < 1e-12) {
        stop("invalid image geometry")
      }
      if (mask && (any(values < -1e-6) || any(values > 1 + 1e-6))) {
        stop("mask values must be between zero and one")
      }
      if (mask && !allow_empty && !any(values > 0)) stop("empty spinal cord mask")
      if (!is.null(reference)) {
        if (!sct_validate_image(reference, warn = FALSE)) stop("invalid reference image")
        ref <- RNifti::readNifti(reference)
        ref_affine <- RNifti::xform(ref)
        if (!identical(as.integer(dims), as.integer(dim(ref))) ||
          any(!is.finite(ref_affine)) || any(abs(affine - ref_affine) > 1e-4)) {
          stop("image geometry does not match the reference")
        }
      }
      NULL
    },
    error = function(e) conditionMessage(e),
    warning = function(e) conditionMessage(e)
  )
  if (!is.null(reason)) {
    if (warn) cli::cli_warn("Invalid NIfTI image {.path {path}}: {reason}.")
    return(FALSE)
  }
  TRUE
}

# SCT's distances and morphometry are defined in millimetres. Unknown legacy
# units require an explicit, recorded assumption; known non-mm units never pass.
sct_spatial_units_mm <- function(header) {
  units <- bitwAnd(as.integer(header$xyzt_units), 7L)
  if (length(units) == 1L && !is.na(units)) {
    if (units == 2L) {
      return(invisible(TRUE))
    }
    if (units == 0L && identical(
      getOption("scimagR.unknown_spatial_units", "reject"),
      "assume_mm"
    )) {
      return(invisible(TRUE))
    }
  }
  stop("spatial units must be millimetres; unknown legacy units require explicit scimagR.unknown_spatial_units = 'assume_mm'")
}

sct_require_image <- function(path, label = "Input file", reference = NULL,
                              mask = FALSE, allow_empty = FALSE) {
  check_single_path(path)
  if (!sct_recover_outputs(path)) cli::cli_abort("Input image has an unresolved publication transaction.")
  if (!file.exists(path)) cli::cli_abort("{label} not found: {.path {path}}")
  if (!sct_validate_image(path, reference, mask, allow_empty, warn = FALSE)) {
    cli::cli_abort("Invalid NIfTI image: {.path {path}}.",
      class = "scimagR_error_input"
    )
  }
  invisible(path)
}

sct_check_flag <- function(x, arg = rlang::caller_arg(x)) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    cli::cli_abort("{.arg {arg}} must be TRUE or FALSE.",
      class = "scimagR_error_input"
    )
  }
}

sct_canonical_path <- function(path) {
  check_single_path(path)
  if (file.exists(path) || dir.exists(path)) {
    return(normalizePath(path, winslash = "/", mustWork = TRUE))
  }
  parent <- dirname(path)
  if (identical(parent, path)) cli::cli_abort("Cannot resolve output path.")
  parent <- sct_canonical_path(parent)
  tail <- basename(path)
  if (tail == ".") {
    return(parent)
  }
  if (tail == "..") {
    return(dirname(parent))
  }
  file.path(parent, tail)
}

sct_protect_inputs <- function(outputs, inputs) {
  paths <- vapply(c(outputs, inputs), sct_canonical_path, character(1))
  if (any(paths[seq_along(outputs)] %in% paths[length(outputs) + seq_along(inputs)])) {
    cli::cli_abort("An output path must not overwrite an input image.",
      class = "scimagR_error_input"
    )
  }
}

sct_temp_dir <- function(parent = tempdir(), prefix = "scimagR_sct_") {
  path <- tempfile(prefix, tmpdir = parent)
  if (!dir.create(path)) cli::cli_abort("Cannot create a temporary SCT directory.")
  path
}

# Every target is marked before a group becomes live. A killed writer leaves
# enough durable state for the next wrapper call to restore the previous group.
sct_transaction_marker <- function(path) {
  paste0(
    file.path(sct_canonical_path(dirname(path)), basename(path)),
    ".scimagR-transaction"
  )
}

sct_transaction_write <- function(backup, transaction) {
  staged <- tempfile("manifest_", tmpdir = backup)
  on.exit(unlink(staged), add = TRUE)
  jsonlite::write_json(transaction, staged, auto_unbox = TRUE, pretty = TRUE)
  if (!file.rename(staged, file.path(backup, "transaction.json"))) {
    stop("Cannot persist SCT publication transaction")
  }
}

sct_transaction_pointer <- function(marker) {
  tryCatch(
    {
      value <- jsonlite::fromJSON(file.path(marker, "transaction.json"))$backup
      if (!is.character(value) || length(value) != 1L || is.na(value)) {
        return(NA_character_)
      }
      value
    },
    error = function(e) NA_character_
  )
}

sct_transaction_alive <- function(transaction) {
  if (!identical(transaction$hostname, unname(Sys.info()[["nodename"]]))) {
    return(TRUE)
  }
  pid <- suppressWarnings(as.integer(transaction$pid))
  if (length(pid) != 1L || is.na(pid) || pid < 1L) {
    return(TRUE)
  }
  # Only inspect the process table. A signal-zero probe can terminate the
  # target on Windows. Treat incomplete inspection as a live owner.
  tryCatch(
    {
      pids <- ps::ps_pids()
      if (!Sys.getpid() %in% pids) {
        return(TRUE)
      }
      if (!pid %in% pids) {
        return(FALSE)
      }
      # A terminated POSIX child can remain visible until its parent reaps it.
      !identical(ps::ps_status(ps::ps_handle(pid)), "zombie")
    },
    error = function(e) TRUE,
    warning = function(w) TRUE
  )
}

sct_transaction_cleanup <- function(transaction, backup) {
  markers <- vapply(transaction$to, sct_transaction_marker, character(1))
  for (marker in markers) {
    if (!file.exists(marker)) next
    if (!identical(sct_transaction_pointer(marker), backup)) {
      if (transaction$state == "staging") next
      return(FALSE)
    }
    unlink(marker, recursive = TRUE)
    if (file.exists(marker)) {
      return(FALSE)
    }
  }
  unlink(backup, recursive = TRUE)
  !dir.exists(backup)
}

sct_transaction_matches <- function(paths, hashes) {
  all(vapply(seq_along(paths), function(i) {
    if (!nzchar(hashes[[i]])) {
      return(!file.exists(paths[[i]]))
    }
    file.exists(paths[[i]]) && !dir.exists(paths[[i]]) &&
      identical(unname(tools::md5sum(paths[[i]])), hashes[[i]])
  }, logical(1)))
}

sct_recover_transaction <- function(backup, force = FALSE, copy = file.copy,
                                    expected_markers = character()) {
  failure <- function(message) {
    cli::cli_warn("{message}; recovery files remain in {.path {backup}}.")
    FALSE
  }
  transaction <- tryCatch(jsonlite::fromJSON(file.path(backup, "transaction.json")),
    error = function(e) NULL
  )
  states <- c("staging", "prepared", "recovery_required", "committed", "rolled_back")
  if (is.null(transaction) ||
    !all(c("schema", "state", "to", "old_hash", "new_hash", "existed", "pid", "hostname") %in% names(transaction)) ||
    !identical(transaction$schema, 1L) || length(transaction$state) != 1L ||
    !transaction$state %in% states || !is.character(transaction$to) ||
    !length(transaction$to) || anyNA(transaction$to) ||
    !is.character(transaction$old_hash) || anyNA(transaction$old_hash) ||
    !is.character(transaction$new_hash) || anyNA(transaction$new_hash) ||
    !is.logical(transaction$existed) || anyNA(transaction$existed) ||
    length(transaction$old_hash) != length(transaction$to) ||
    length(transaction$new_hash) != length(transaction$to) ||
    length(transaction$existed) != length(transaction$to)) {
    return(failure("Invalid SCT publication transaction"))
  }
  declared_markers <- vapply(transaction$to, sct_transaction_marker, character(1))
  if (!all(expected_markers %in% declared_markers)) {
    return(failure("SCT publication marker is outside the declared target group"))
  }
  if (!force && transaction$state != "recovery_required" &&
    sct_transaction_alive(transaction)) {
    return(failure("SCT output publication is owned by a live or unverifiable process"))
  }
  if (transaction$state %in% c("committed", "rolled_back")) {
    hashes <- if (transaction$state == "committed") transaction$new_hash else transaction$old_hash
    if (!sct_transaction_matches(transaction$to, hashes)) {
      return(failure("Completed SCT publication does not match its transaction"))
    }
  } else if (transaction$state != "staging") {
    markers <- vapply(transaction$to, sct_transaction_marker, character(1))
    if (!all(vapply(markers, function(p) identical(sct_transaction_pointer(p), backup), logical(1)))) {
      return(failure("SCT publication markers are incomplete or inconsistent"))
    }
    old <- file.path(backup, seq_along(transaction$to))
    exists <- as.logical(transaction$existed)
    if (!sct_transaction_matches(old[exists], transaction$old_hash[exists])) {
      return(failure("Previous SCT output backups are missing or corrupt"))
    }
    unchanged <- vapply(seq_along(transaction$to), function(i) {
      path <- transaction$to[[i]]
      if (!file.exists(path)) {
        return(TRUE)
      }
      if (dir.exists(path)) {
        return(FALSE)
      }
      current <- unname(tools::md5sum(path))
      !is.na(current) && current %in% c(transaction$old_hash[[i]], transaction$new_hash[[i]])
    }, logical(1))
    if (!all(unchanged)) {
      return(failure("SCT publication targets were modified outside the interrupted transaction"))
    }
    restored <- vapply(seq_along(transaction$to), function(i) {
      target <- transaction$to[[i]]
      if (dir.exists(target)) {
        return(FALSE)
      }
      unlink(target)
      if (!exists[[i]]) {
        return(!file.exists(target))
      }
      isTRUE(tryCatch(suppressWarnings(copy(old[[i]], target, overwrite = TRUE)),
        error = function(e) FALSE
      ))
    }, logical(1))
    if (!all(restored) || !sct_transaction_matches(transaction$to, transaction$old_hash)) {
      transaction$state <- "recovery_required"
      sct_transaction_write(backup, transaction)
      return(failure("Could not restore previous SCT outputs"))
    }
    transaction$state <- "rolled_back"
    sct_transaction_write(backup, transaction)
  }
  if (!sct_transaction_cleanup(transaction, backup)) {
    return(failure("Could not clear SCT publication markers"))
  }
  TRUE
}

sct_recover_outputs <- function(paths) {
  markers <- unique(vapply(paths, sct_transaction_marker, character(1)))
  markers <- markers[file.exists(markers)]
  if (!length(markers)) {
    return(TRUE)
  }
  pointers <- vapply(markers, sct_transaction_pointer, character(1))
  backups <- unique(pointers)
  if (anyNA(backups)) {
    cli::cli_warn("An SCT publication marker is incomplete; cached output cannot be accepted.")
    return(FALSE)
  }
  all(vapply(backups, function(backup) {
    sct_recover_transaction(backup, expected_markers = markers[pointers == backup])
  }, logical(1)))
}

# Backups are durable checkpoints beside the destination, outside runtime
# scratch directories that launchers can remove after termination. Marker
# directories are acquired exclusively; a concurrent writer cannot replace them.
sct_publish_files <- function(from, to, remove = character()) {
  from <- c(from, rep(NA_character_, length(remove)))
  to <- c(to, remove)
  stopifnot(length(from) == length(to), !anyDuplicated(to))
  if (!length(from) || !sct_recover_outputs(to)) {
    return(FALSE)
  }
  to <- vapply(to, function(path) {
    file.path(sct_canonical_path(dirname(path)), basename(path))
  }, character(1), USE.NAMES = FALSE)
  if (anyDuplicated(to) || any(dir.exists(to))) {
    cli::cli_warn("Could not save SCT output: destinations overlap or contain a directory.")
    return(FALSE)
  }
  for (path in unique(dirname(to))) {
    if (!dir.exists(path) && !dir.create(path, recursive = TRUE, showWarnings = FALSE)) {
      cli::cli_warn("Could not save SCT output: cannot create {.path {path}}.")
      return(FALSE)
    }
  }
  backup <- sct_temp_dir(parent = dirname(to[[1L]]), prefix = ".scimagR-recovery-")
  manifest_written <- FALSE
  on.exit(
    {
      if (dir.exists(backup)) {
        if (manifest_written) {
          sct_recover_transaction(backup, force = TRUE, copy = file.copy)
        } else {
          unlink(backup, recursive = TRUE)
        }
      }
    },
    add = TRUE
  )
  existed <- file.exists(to)
  old <- file.path(backup, seq_along(to))
  utils::write.csv(
    data.frame(
      backup_file = basename(old), destination = to,
      existed = existed
    ),
    file.path(backup, "destinations.csv"),
    row.names = FALSE
  )
  if (any(existed) && !all(file.copy(to[existed], old[existed], overwrite = TRUE))) {
    cli::cli_warn("Could not back up previous SCT outputs.")
    return(FALSE)
  }
  hash <- function(paths) {
    vapply(paths, function(path) {
      if (is.na(path)) "" else unname(tools::md5sum(path))
    }, character(1), USE.NAMES = FALSE)
  }
  old_hash <- rep("", length(to))
  old_hash[existed] <- hash(old[existed])
  transaction <- list(
    schema = 1L, state = "staging", pid = Sys.getpid(),
    hostname = unname(Sys.info()[["nodename"]]), to = to,
    existed = existed, old_hash = old_hash, new_hash = hash(from)
  )
  if (anyNA(transaction$new_hash) || anyNA(old_hash)) stop("Cannot hash SCT publication files")
  sct_transaction_write(backup, transaction)
  manifest_written <- TRUE
  markers <- vapply(to, sct_transaction_marker, character(1))
  for (marker in markers) {
    if (!dir.create(marker, showWarnings = FALSE)) {
      cli::cli_warn("Another SCT publication owns {.path {marker}}.")
      return(FALSE)
    }
    jsonlite::write_json(list(backup = backup), file.path(marker, "transaction.json"),
      auto_unbox = TRUE
    )
  }
  transaction$state <- "prepared"
  sct_transaction_write(backup, transaction)
  for (i in seq_along(to)) {
    if (file.exists(to[[i]])) unlink(to[[i]])
    if (!is.na(from[[i]]) &&
      !copy_sct_output(from[[i]], to[[i]], "SCT output")) {
      return(FALSE)
    }
  }
  if (!sct_transaction_matches(to, transaction$new_hash)) {
    cli::cli_warn("Published SCT output does not match the staged files.")
    return(FALSE)
  }
  transaction$state <- "committed"
  sct_transaction_write(backup, transaction)
  sct_transaction_cleanup(transaction, backup)
}

sct_with_sidecars <- function(from, to) {
  side_from <- paste0(nii_stem(from), ".json")
  side_to <- paste0(nii_stem(to), ".json")
  present <- file.exists(side_from)
  valid <- vapply(side_from[present], function(path) {
    tryCatch(
      {
        jsonlite::fromJSON(path)
        TRUE
      },
      error = function(e) FALSE
    )
  }, logical(1))
  if (!all(valid)) {
    cli::cli_warn("SCT wrote an invalid model sidecar.")
    return(NULL)
  }
  list(
    from = c(from, side_from[present]), to = c(to, side_to[present]),
    remove = side_to[!present]
  )
}

sct_valid_labels <- function(path, reference = NULL, warn = TRUE) {
  if (!sct_validate_image(path, reference = reference, warn = warn)) {
    return(FALSE)
  }
  values <- as.numeric(RNifti::readNifti(path))
  valid <- all(values >= 0 & values == round(values)) && any(values > 0)
  if (!valid && warn) cli::cli_warn("Invalid vertebral labels in {.path {path}}.")
  valid
}

sct_qc_valid <- function(path) {
  html <- file.path(path, "index.html")
  entries <- list.files(file.path(path, "_json"), pattern = "\\.json$", full.names = TRUE)
  if (!sct_nonempty_file(html) || !length(entries)) {
    return(FALSE)
  }
  all(vapply(entries, function(f) {
    tryCatch(
      {
        entry <- jsonlite::fromJSON(f)
        assets <- unlist(entry[intersect(c("backgroundImage", "overlayImage"), names(entry))],
          use.names = FALSE
        )
        length(assets) >= 1L && all(vapply(file.path(path, assets), sct_nonempty_file, logical(1)))
      },
      error = function(e) FALSE
    )
  }, logical(1)))
}

# SCT lesion analysis reorients copied inputs in place and preserves their file
# mode. A private writable copy allows protected source datasets to stay intact.
sct_stage_input <- function(path, directory) {
  dir.create(directory, recursive = TRUE, showWarnings = FALSE)
  staged <- file.path(directory, basename(path))
  if (!file.copy(path, staged, copy.mode = FALSE) ||
    !Sys.chmod(staged, mode = "0600")) {
    cli::cli_abort("Cannot stage input image {.path {path}}.")
  }
  staged
}

# SCT 7.4's crop path saves over a memory-mapped temporary .nii. Gzip staging
# avoids that upstream SIGBUS while preserving every uncompressed input byte.
sct_stage_deepseg_input <- function(path, directory) {
  if (!grepl("\\.nii$", path)) {
    return(path)
  }
  directory <- file.path(directory, "input")
  if (!dir.create(directory)) cli::cli_abort("Cannot stage uncompressed SCT input.")
  staged <- file.path(directory, paste0(basename(path), ".gz"))
  source <- file(path, "rb")
  on.exit(close(source), add = TRUE)
  target <- gzfile(staged, "wb")
  on.exit(close(target), add = TRUE, after = FALSE)
  repeat {
    bytes <- readBin(source, "raw", n = 1048576L)
    if (!length(bytes)) break
    writeBin(bytes, target)
  }
  staged
}

sct_valid_lesion_table <- function(path, allow_empty = FALSE) {
  if (!sct_nonempty_file(path)) {
    return(FALSE)
  }
  tryCatch(
    {
      sheets <- readxl::excel_sheets(path)
      if (!"measures" %in% sheets) {
        return(FALSE)
      }
      data <- readxl::read_excel(path, sheet = "measures")
      if (!"volume [mm3]" %in% names(data)) {
        return(FALSE)
      }
      if (!nrow(data)) {
        return(isTRUE(allow_empty))
      }
      volume <- data[["volume [mm3]"]]
      is.numeric(volume) && all(is.finite(volume) & volume >= 0)
    },
    error = function(e) FALSE
  )
}
