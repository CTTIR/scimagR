#' Save Figure with Standard Conventions
#'
#' Saves a ggplot2 plot at publication-ready resolution with white background.
#'
#' @param plot A ggplot2 object.
#' @param filename Character. Output filename (e.g., `"fig1_mscc.png"`).
#' @param path Character. Output directory.
#' @param width Numeric. Figure width in inches. Default `7`.
#' @param height Numeric. Figure height in inches. Default `5`.
#' @param dpi Integer. Resolution. Default `600`.
#' @return Character. Full path to saved file (invisible).
#' @export
#' @examples
#' p <- ggplot2::ggplot(mtcars, ggplot2::aes(wt, mpg)) +
#'   ggplot2::geom_point()
#' out <- save_fig(p, "test_plot.png", tempdir(),
#'   width = 3, height = 2,
#'   dpi = 72
#' )
#' file.exists(out)
#' unlink(out)
save_fig <- function(plot, filename, path, width = 7, height = 5, dpi = 600) {
  rlang::check_required(plot)
  rlang::check_required(filename)
  rlang::check_required(path)
  check_export_filename(filename)

  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE)
  }

  full_path <- file.path(path, filename)

  write_data_atomically(full_path, function(staged) {
    ggplot2::ggsave(
      filename = staged,
      plot = plot,
      width = width,
      height = height,
      dpi = dpi,
      bg = "white"
    )
  })

  cli::cli_alert_success("Figure saved: {.path {full_path}}")
  invisible(full_path)
}

#' Save Table as Excel
#'
#' Saves a data frame as .xlsx via writexl.
#'
#' @param df A data frame.
#' @param filename Character. Output filename (e.g., `"table1.xlsx"`).
#' @param path Character. Output directory.
#' @return Character. Full path to saved file (invisible).
#' @export
#' @examples
#' out <- save_table(mtcars, "cars.xlsx", tempdir())
#' file.exists(out)
#' unlink(out)
save_table <- function(df, filename, path) {
  rlang::check_required(df)
  rlang::check_required(filename)
  rlang::check_required(path)
  check_export_filename(filename)

  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE)
  }

  full_path <- file.path(path, filename)
  write_data_atomically(full_path, function(staged) writexl::write_xlsx(df, staged))

  cli::cli_alert_success("Table saved: {.path {full_path}}")
  invisible(full_path)
}

#' Save R Object as RDS
#'
#' Saves any R object as .rds with a confirmation message.
#'
#' @param obj Any R object.
#' @param filename Character. Output filename (e.g., `"model_fit.rds"`).
#' @param path Character. Output directory.
#' @return Character. Full path to saved file (invisible).
#' @export
#' @examples
#' out <- save_rds(mtcars, "cars.rds", tempdir())
#' identical(readRDS(out), mtcars)
#' unlink(out)
save_rds <- function(obj, filename, path) {
  rlang::check_required(filename)
  rlang::check_required(path)
  check_export_filename(filename)

  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE)
  }

  full_path <- file.path(path, filename)
  write_data_atomically(full_path, function(staged) saveRDS(obj, staged))

  cli::cli_alert_success("RDS saved: {.path {full_path}}")
  invisible(full_path)
}

check_export_filename <- function(filename) {
  if (!is.character(filename) || length(filename) != 1L || is.na(filename) ||
    !nzchar(filename) || filename %in% c(".", "..") ||
    grepl("[/\\\\<>:\"|?*[:cntrl:]]|[. ]$", filename)) {
    cli::cli_abort("{.arg filename} must be a single filename inside {.arg path}.",
      class = "scimagR_error_input"
    )
  }
  invisible(TRUE)
}

# Stage in the destination directory: failed writers leave the old file intact.
write_data_atomically <- function(path, writer) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path)) {
    cli::cli_abort("Output path must be a single nonempty file path.")
  }
  parent <- dirname(path)
  if (!dir.exists(parent) && !dir.create(parent, recursive = TRUE)) {
    cli::cli_abort("Cannot create output directory: {.path {parent}}")
  }
  extension <- tools::file_ext(path)
  staged <- tempfile(".scimagr-write-",
    tmpdir = parent,
    fileext = if (nzchar(extension)) paste0(".", extension) else ""
  )
  on.exit(unlink(staged), add = TRUE)
  writer(staged)
  if (!file.exists(staged) || isTRUE(file.info(staged)$isdir)) {
    cli::cli_abort("Writer did not produce the expected output: {.path {path}}")
  }
  publish_data_files(staged, path, overwrite = TRUE)
  invisible(path)
}

# Publication is serialized per destination directory. The lock file remains in
# place; its operating-system lock is released even when a process is killed.
data_publication_lock <- function(directory) {
  path <- file.path(directory, ".scimagr-publication.lock")
  if (dir.exists(path) || nzchar(data_symlink_target(path))) {
    cli::cli_abort("Invalid publication lock path: {.path {path}}")
  }
  lock <- filelock::lock(path, timeout = 0)
  if (is.null(lock)) cli::cli_abort("Output publication is locked: {.path {directory}}")
  lock
}

data_symlink_target <- function(path) {
  value <- Sys.readlink(path)
  if (length(value) == 1L && !is.na(value)) value else ""
}

data_file_identity <- function(path) {
  link <- data_symlink_target(path)
  if (nzchar(link)) {
    return(paste0("link:", link))
  }
  if (dir.exists(path)) {
    return("directory")
  }
  if (!file.exists(path)) {
    return("")
  }
  paste0("sha256:", digest::digest(file = path, algo = "sha256"))
}

data_write_journal <- function(state, path) {
  staged <- tempfile(".scimagr-journal-", tmpdir = dirname(path))
  on.exit(unlink(staged), add = TRUE)
  jsonlite::write_json(state, staged, auto_unbox = TRUE, pretty = TRUE)
  if (!file.rename(staged, path)) cli::cli_abort("Cannot save recovery journal: {.path {path}}")
}

# Restore an incomplete generation, or finish cleaning a committed generation.
# A journal is retained whenever recovery is uncertain or cannot finish.
recover_data_transaction <- function(journal) {
  state <- tryCatch(jsonlite::read_json(journal, simplifyVector = TRUE),
    error = function(e) NULL
  )
  valid <- is.list(state) && identical(state$schema, 1L) &&
    length(state$status) == 1L && state$status %in% c("pending", "committed") &&
    is.character(state$targets) && length(state$targets) > 0L &&
    !anyNA(state$targets) && !anyDuplicated(state$targets) &&
    all(basename(state$targets) == state$targets) &&
    !any(grepl("[/\\\\[:cntrl:]]|^\\.scimagr-", state$targets)) &&
    !any(state$targets %in% c("", ".", "..")) &&
    identical(state$backups, paste0(basename(journal), ".backup-", seq_along(state$targets))) &&
    is.character(state$before) && is.character(state$after) &&
    length(state$before) == length(state$targets) &&
    length(state$after) == length(state$targets) &&
    !anyNA(c(state$before, state$after)) && all(nzchar(state$after)) &&
    !nzchar(data_symlink_target(journal))
  if (!isTRUE(valid)) cli::cli_abort("Invalid recovery journal; inspection required: {.path {journal}}")
  targets <- file.path(dirname(journal), state$targets)
  backups <- file.path(dirname(journal), state$backups)
  current <- vapply(targets, data_file_identity, character(1))
  saved <- vapply(backups, data_file_identity, character(1))
  if (state$status == "committed") {
    if (!identical(unname(current), state$after)) {
      cli::cli_abort("Committed outputs changed; recovery journal retained: {.path {journal}}")
    }
  } else {
    # Check every path before altering any, including backups from prior recovery.
    for (i in seq_along(targets)) {
      allowed <- if (nzchar(saved[[i]])) c("", state$before[[i]], state$after[[i]]) else if (nzchar(state$before[[i]])) state$before[[i]] else c("", state$after[[i]])
      if (!current[[i]] %in% allowed ||
        (nzchar(saved[[i]]) && !identical(saved[[i]], state$before[[i]]))) {
        cli::cli_abort("Output or backup changed; recovery journal retained: {.path {journal}}")
      }
    }
    for (i in seq_along(targets)) {
      if (nzchar(saved[[i]])) {
        if (nzchar(current[[i]])) unlink(targets[[i]])
        if (!file.rename(backups[[i]], targets[[i]])) {
          cli::cli_abort("Cannot restore output; recovery journal retained: {.path {journal}}")
        }
      } else if (!nzchar(state$before[[i]]) && nzchar(current[[i]])) {
        if (unlink(targets[[i]]) != 0L) {
          cli::cli_abort("Cannot remove partial output; recovery journal retained: {.path {journal}}")
        }
      }
    }
  }
  if (unlink(backups) != 0L || unlink(journal) != 0L) {
    cli::cli_abort("Cannot clean recovery state: {.path {journal}}")
  }
  invisible(TRUE)
}

recover_data_transactions <- function(directory, locked = FALSE) {
  if (!locked) {
    lock <- data_publication_lock(directory)
    on.exit(filelock::unlock(lock), add = TRUE)
  }
  journals <- list.files(directory,
    pattern = "^\\.scimagr-transaction-.*\\.json$",
    all.files = TRUE, full.names = TRUE
  )
  for (journal in journals) recover_data_transaction(journal)
  invisible(TRUE)
}

# All current callers publish within one directory. Persist the complete recovery
# mapping before the first move; backups retain relative symlink semantics.
publish_data_files <- function(from, to, overwrite = FALSE) {
  if (!length(from) || length(from) != length(to) || anyDuplicated(to)) {
    cli::cli_abort("Invalid output publication manifest.")
  }
  parents <- unique(normalizePath(dirname(to), winslash = "/", mustWork = TRUE))
  if (length(parents) != 1L) cli::cli_abort("A publication group must share one output directory.")
  to <- file.path(parents, basename(to))
  if (anyDuplicated(to) || any(grepl("^\\.scimagr-", basename(to)))) {
    cli::cli_abort("Invalid or reserved output publication path.")
  }
  lock <- data_publication_lock(parents)
  on.exit(filelock::unlock(lock), add = TRUE)
  recover_data_transactions(parents, locked = TRUE)
  if (any(!file.exists(from)) || any(file.info(from)$isdir) ||
    any(vapply(from, function(x) nzchar(data_symlink_target(x)), logical(1)))) {
    cli::cli_abort("Missing staged output files.")
  }
  if (any(dir.exists(to))) cli::cli_abort("An output destination is a directory.")
  before <- unname(vapply(to, data_file_identity, character(1)))
  existing <- nzchar(before)
  if (any(existing) && !overwrite) {
    cli::cli_abort("Output already exists: {.path {to[existing]}}; use overwrite = TRUE.")
  }
  if (any(normalizePath(from, winslash = "/", mustWork = TRUE) %in% to)) {
    cli::cli_abort("Staged files must be separate from publication targets.")
  }
  journal <- tempfile(".scimagr-transaction-", tmpdir = parents, fileext = ".json")
  backups <- paste0(journal, ".backup-", seq_along(to))
  state <- list(
    schema = 1L, status = "pending", targets = basename(to),
    backups = basename(backups), before = before,
    after = unname(vapply(from, data_file_identity, character(1))),
    staged = normalizePath(from, winslash = "/", mustWork = TRUE)
  )
  data_write_journal(state, journal)
  complete <- FALSE
  on.exit(
    {
      if (!complete) {
        tryCatch(recover_data_transaction(journal), error = function(e) {
          warning(conditionMessage(e), call. = FALSE)
        })
      }
    },
    add = TRUE,
    after = FALSE
  )
  for (i in seq_along(to)) {
    if (existing[i]) {
      if (!file.rename(to[i], backups[i])) {
        cli::cli_abort("Cannot preserve previous output: {.path {to[i]}}")
      }
    }
    if (!file.rename(from[i], to[i])) {
      cli::cli_abort("Cannot publish output: {.path {to[i]}}")
    }
  }
  state$status <- "committed"
  data_write_journal(state, journal)
  recover_data_transaction(journal)
  complete <- TRUE
  invisible(to)
}
