#' Convert DICOM to NIfTI
#'
#' Converts a single session's DICOM files to NIfTI format using dcm2niix.
#'
#' @param dicom_dir Character. Path to session DICOM directory.
#' @param output_dir Character. Path for NIfTI output.
#' @param compress Logical. Gzip output. Default `TRUE`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @param overwrite Replace conflicting output filenames after a complete,
#'   validated conversion. Default `FALSE`.
#' @return Character vector of the NIfTI paths produced by this conversion.
#'   An error is raised on converter failure or no valid generated image.
#' @details Conversion runs in an isolated staging directory. Only newly
#'   generated images and sidecars are published, with rollback on move failure.
#'   A recovery journal restores an interrupted publication before the next
#'   conversion or export to the same directory. Locks release when a process
#'   terminates. Legacy directory locks have no owner record and require
#'   inspection before manual removal. Abandoned conversion staging directories
#'   are retained after abrupt termination and are never reused as outputs.
#' @export
#' @examples
#' \donttest{
#' # Needs the external 'dcm2niix' converter. Converts one session of the
#' # bundled synthetic DICOM files.
#' if (check_dcm2niix(verbose = FALSE)$available) {
#'   session <- system.file("extdata", "dicom", "SCI001", "ses-01",
#'     package = "scimagR"
#'   )
#'   convert_dcm2niix(session, file.path(tempdir(), "nifti", "ses-01"))
#' }
#' }
convert_dcm2niix <- function(dicom_dir,
                             output_dir,
                             compress = TRUE,
                             verbose = TRUE,
                             overwrite = FALSE) {
  rlang::check_required(dicom_dir)
  rlang::check_required(output_dir)

  if (!dir.exists(dicom_dir)) {
    cli::cli_abort("DICOM directory not found: {.path {dicom_dir}}")
  }

  dcm2niix_check <- check_dcm2niix(verbose = FALSE)
  if (!dcm2niix_check$available) {
    cli::cli_abort(c(
      "dcm2niix is required for DICOM conversion.",
      "i" = "Install from {.url https://github.com/rordenlab/dcm2niix}"
    ))
  }

  if (!dir.exists(output_dir)) {
    dir.create(output_dir, recursive = TRUE)
  }
  if (any(vapply(
    list(compress, verbose, overwrite),
    function(x) !is.logical(x) || length(x) != 1L || is.na(x),
    logical(1)
  ))) {
    cli::cli_abort("{.arg compress}, {.arg verbose} and {.arg overwrite} must be TRUE or FALSE.")
  }
  raw <- normalizePath(dicom_dir, winslash = "/", mustWork = TRUE)
  destination <- normalizePath(output_dir, winslash = "/", mustWork = TRUE)
  if (identical(raw, destination) || startsWith(destination, paste0(raw, "/"))) {
    cli::cli_abort("The conversion output must be outside the raw DICOM directory.")
  }
  legacy_lock <- file.path(output_dir, ".scimagr-conversion.lock")
  if (file.exists(legacy_lock) || dir.exists(legacy_lock)) {
    cli::cli_abort("Legacy conversion lock requires owner inspection before removal: {.path {legacy_lock}}")
  }
  lock_path <- file.path(output_dir, ".scimagr-conversion.lockfile")
  if (dir.exists(lock_path) || nzchar(data_symlink_target(lock_path))) {
    cli::cli_abort("Invalid conversion lock path: {.path {lock_path}}")
  }
  lock <- filelock::lock(lock_path, timeout = 0)
  if (is.null(lock)) cli::cli_abort("Conversion output is locked: {.path {output_dir}}")
  on.exit(filelock::unlock(lock), add = TRUE)
  recover_data_transactions(output_dir)
  staged <- tempfile(".scimagr-convert-", tmpdir = output_dir)
  if (!dir.create(staged)) cli::cli_abort("Cannot create conversion staging directory.")
  on.exit(unlink(staged, recursive = TRUE), add = TRUE)

  compress_flag <- if (compress) "y" else "n"
  args <- c("-z", compress_flag, "-o", shQuote(staged), shQuote(raw))

  if (verbose) cli::cli_inform("Converting: {.path {dicom_dir}}")

  log <- suppressWarnings(
    system2(dcm2niix_check$path, args = args, stdout = TRUE, stderr = TRUE)
  )
  status <- attr(log, "status")
  if (!is.null(status) && status != 0L) {
    cli::cli_abort(c(
      "dcm2niix failed with exit code {status} for {.path {dicom_dir}}.",
      "i" = "{utils::tail(log, 3)}"
    ))
  }

  ext <- if (compress) "\\.nii\\.gz$" else "\\.nii$"
  outputs <- list.files(staged, pattern = ext, full.names = TRUE)
  if (!length(outputs)) {
    cli::cli_abort("dcm2niix produced no NIfTI output images.")
  }
  for (output in outputs) {
    valid <- tryCatch(
      {
        if (file.size(output) == 0) stop("empty image")
        image <- withCallingHandlers(RNifti::readNifti(output),
          warning = function(w) stop(conditionMessage(w), call. = FALSE)
        )
        affine <- RNifti::xform(image)
        length(dim(image)) >= 3L && all(dim(image) > 0) && all(is.finite(image)) &&
          all(is.finite(affine)) && abs(det(affine[1:3, 1:3])) > 1e-12
      },
      error = function(e) FALSE
    )
    if (!isTRUE(valid)) cli::cli_abort("Invalid generated NIfTI output: {.path {output}}")
  }
  files <- list.files(staged, full.names = TRUE)
  if (any(dir.exists(files))) cli::cli_abort("Unexpected directory in conversion outputs.")
  targets <- file.path(output_dir, basename(files))
  publish_data_files(files, targets, overwrite = overwrite)
  outputs <- file.path(output_dir, basename(outputs))

  if (verbose) {
    cli::cli_alert_success(
      "Converted {length(outputs)} file{?s} to {.path {output_dir}}"
    )
  }

  outputs
}

#' Batch Convert DICOM to NIfTI
#'
#' Iterates over a registry and converts all sessions from DICOM to NIfTI.
#'
#' @param registry Data frame with `pat_id` and `session` columns.
#' @param dicom_root Character. Root DICOM directory.
#' @param nifti_root Character. Root NIfTI output directory.
#' @param compress Logical. Gzip output. Default `TRUE`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @param overwrite Replace conflicting conversion outputs. Default `FALSE`.
#' @return Tibble with columns: `pat_id`, `session`, `status`, `n_files`.
#' @export
#' @examples
#' reg <- validate_registry(
#'   system.file("extdata", "example_registry.csv", package = "scimagR")
#' )
#' # A session that cannot be converted (here: its DICOM folder is missing)
#' # gets status "error" and a warning; the batch carries on.
#' convert_batch(reg[1, ],
#'   dicom_root = file.path(tempdir(), "dicom"),
#'   nifti_root = file.path(tempdir(), "nifti")
#' )
#'
#' \donttest{
#' # Needs the external 'dcm2niix' converter: both sessions of the bundled
#' # synthetic DICOM files.
#' if (check_dcm2niix(verbose = FALSE)$available) {
#'   convert_batch(reg[1:2, ],
#'     dicom_root = system.file("extdata", "dicom", package = "scimagR"),
#'     nifti_root = file.path(tempdir(), "nifti")
#'   )
#' }
#' }
convert_batch <- function(registry,
                          dicom_root,
                          nifti_root,
                          compress = TRUE,
                          verbose = TRUE,
                          overwrite = FALSE) {
  rlang::check_required(registry)
  rlang::check_required(dicom_root)
  rlang::check_required(nifti_root)

  required_cols <- c("pat_id", "session")
  missing_cols <- setdiff(required_cols, names(registry))
  if (length(missing_cols) > 0) {
    cli::cli_abort("Registry missing columns: {.field {missing_cols}}")
  }
  registry <- check_registry_ids(tibble::as_tibble(registry), unique_sessions = TRUE)
  if (!nrow(registry)) {
    return(tibble::tibble(
      pat_id = character(), session = character(),
      status = character(), n_files = integer()
    ))
  }

  results <- vector("list", nrow(registry))

  for (i in seq_len(nrow(registry))) {
    pid <- registry$pat_id[i]
    ses <- registry$session[i]

    dicom_dir <- file.path(dicom_root, pid, ses)
    nifti_dir <- file.path(nifti_root, pid, ses)
    assert_data_containment(dicom_dir, dicom_root)
    assert_data_containment(nifti_dir, nifti_root)

    status <- "success"
    n_files <- 0L

    tryCatch(
      {
        outputs <- convert_dcm2niix(
          dicom_dir, nifti_dir,
          compress = compress, verbose = verbose, overwrite = overwrite
        )
        n_files <- length(outputs)
        if (!n_files) cli::cli_abort("Conversion produced no NIfTI files.")
      },
      error = function(e) {
        status <<- "error"
        if (verbose) {
          cli::cli_warn(
            "Conversion failed for {pid}/{ses}: {conditionMessage(e)}"
          )
        }
      }
    )

    results[[i]] <- tibble::tibble(
      pat_id = pid,
      session = ses,
      status = status,
      n_files = n_files
    )
  }

  result_df <- dplyr::bind_rows(results)

  if (verbose) {
    n_ok <- sum(result_df$status == "success")
    n_err <- sum(result_df$status == "error")
    cli::cli_inform("Batch conversion: {n_ok} succeeded, {n_err} failed.")
  }

  result_df
}

# Resolve existing ancestors so a symlink cannot redirect a pending output.
resolved_data_path <- function(path) {
  path <- path.expand(path)
  if (file.exists(path) || dir.exists(path)) {
    return(normalizePath(path, winslash = "/", mustWork = TRUE))
  }
  parent <- dirname(path)
  if (identical(parent, path)) cli::cli_abort("Cannot resolve data path: {.path {path}}")
  file.path(resolved_data_path(parent), basename(path))
}

assert_data_containment <- function(path, root) {
  child <- resolved_data_path(path)
  parent <- resolved_data_path(root)
  if (.Platform$OS.type == "windows") {
    child <- tolower(child)
    parent <- tolower(parent)
  }
  if (!startsWith(child, paste0(sub("/$", "", parent), "/"))) {
    cli::cli_abort("Data path escapes its declared root: {.path {path}}",
      class = "scimagR_error_input"
    )
  }
  invisible(TRUE)
}
