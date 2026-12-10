#' Extract DICOM Header Metadata
#'
#' Walks a DICOM directory tree and checks header fields (StudyDate,
#' Modality, SeriesDescription, MagneticFieldStrength, etc.) across the DICOM
#' files in each session, using the bundled Python script and 'pydicom'.
#'
#' The `pat_id` and `session` columns are taken from the folder names
#' (`<dicom_dir>/<pat_id>/<session>/`), so that they match the paths that
#' [convert_batch()] builds from the registry. The `PatientID` header,
#' which may hold an identifying hospital number, is not exported.
#' `modality` holds the DICOM code (`"MR"`, `"CT"`); [create_registry()]
#' maps `"MR"` to the registry code `"MRT"`.
#'
#' @param dicom_dir Character. Root DICOM directory (expects
#'   `<pat_id>/<session>/` structure).
#' @param output_csv Character. Path for output CSV.
#' @param python Character. Python executable. Default uses `PYTHON_BIN`
#'   environment variable or `"python3"`.
#' @param per_series Return one row per DICOM series instead of per session.
#'   Default `FALSE`. Mixed dates or modalities within a session require this
#'   explicit mode. Aggregate series before calling [create_registry()].
#' @return Character. Path to output CSV (invisible). The CSV has one row
#'   per session with the columns `pat_id`, `session`, `dcm_path`,
#'   `study_date`, `modality`, `series_description`, `field_strength`,
#'   `manufacturer`, `scanner_model`, `slice_thickness`, `pixel_spacing`,
#'   `rows`, `columns`, `institution`, `series_uid`, `study_uid`, `n_instances`,
#'   `n_series` and `mixed_fields`. Varying descriptions are joined; other
#'   varying optional fields are blank and named in `mixed_fields`. Different
#'   dates or modalities require explicit series mode. Invalid or missing
#'   sessions cause an error and preserve the previous output. A JSON receipt
#'   accompanies the CSV. Metadata and receipts may still identify subjects
#'   through folder paths and free text; keep them secure.
#' @export
#' @examples
#' \donttest{
#' # Needs Python 3 with 'pydicom'. The bundled DICOM files are synthetic
#' # 8 x 8 pixel slices of one made-up patient with two sessions.
#' if (check_pydicom(verbose = FALSE)$available) {
#'   dicom_root <- system.file("extdata", "dicom", package = "scimagR")
#'   csv <- extract_dicom_metadata(
#'     dicom_root,
#'     file.path(tempdir(), "dicom_metadata.csv")
#'   )
#'   meta <- utils::read.csv(csv)
#'   meta[, c("pat_id", "session", "study_date", "modality")]
#' }
#' }
extract_dicom_metadata <- function(dicom_dir,
                                   output_csv,
                                   python = Sys.getenv("PYTHON_BIN", "python3"),
                                   per_series = FALSE) {
  rlang::check_required(dicom_dir)
  rlang::check_required(output_csv)

  if (!dir.exists(dicom_dir)) {
    cli::cli_abort("DICOM directory not found: {.path {dicom_dir}}")
  }

  pydicom_check <- check_pydicom(python = python, verbose = FALSE)
  if (!pydicom_check$available) {
    cli::cli_abort(c(
      "pydicom is required for DICOM metadata extraction.",
      "i" = "Install with: {.code pip install pydicom}"
    ))
  }

  script <- system.file(
    "python", "extract_dicom_metadata.py",
    package = "scimagR"
  )
  if (!nzchar(script)) {
    cli::cli_abort(
      "Bundled Python script not found. Is scimagR installed correctly?"
    )
  }

  output_dir <- dirname(output_csv)
  if (!dir.exists(output_dir)) {
    dir.create(output_dir, recursive = TRUE)
  }
  if (!is.logical(per_series) || length(per_series) != 1L || is.na(per_series)) {
    cli::cli_abort("{.arg per_series} must be TRUE or FALSE.")
  }
  staged <- tempfile(".scimagr-metadata-", tmpdir = output_dir, fileext = ".csv")
  on.exit(unlink(c(staged, paste0(staged, ".receipt.json"))), add = TRUE)
  args <- c(script, dicom_dir, staged)
  if (per_series) args <- c(args, "--per-series")

  exit_code <- system2(
    command = pydicom_check$path,
    args = vapply(args, shQuote, character(1)),
    stdout = "", stderr = ""
  )

  if (exit_code != 0L) {
    failure_receipt <- paste0(staged, ".receipt.json")
    if (file.exists(failure_receipt)) {
      publish_data_files(failure_receipt, paste0(output_csv, ".last-failure.json"),
        overwrite = TRUE
      )
    }
    cli::cli_abort(
      "DICOM metadata extraction failed with exit code {exit_code}."
    )
  }
  meta <- tryCatch(read_id_csv(staged), error = function(e) NULL)
  required <- c("pat_id", "session", "study_date", "modality")
  if (is.null(meta) || !nrow(meta) || !all(required %in% names(meta))) {
    cli::cli_abort("Metadata extraction did not produce a valid nonempty output CSV.")
  }
  check_registry_ids(meta, unique_sessions = !per_series)
  if (per_series && (!"series_uid" %in% names(meta) || anyNA(meta$series_uid) ||
    any(!nzchar(meta$series_uid)) ||
    anyDuplicated(meta[c("pat_id", "session", "series_uid")]))) {
    cli::cli_abort("Series metadata must have unique nonmissing series_uid values per session.")
  }
  as_registry_date(meta$study_date, "study_date")
  files <- staged
  targets <- output_csv
  if (file.exists(paste0(staged, ".receipt.json"))) {
    files <- c(files, paste0(staged, ".receipt.json"))
    targets <- c(targets, paste0(output_csv, ".receipt.json"))
  }
  publish_data_files(files, targets, overwrite = TRUE)

  cli::cli_alert_success("DICOM metadata saved: {.path {output_csv}}")
  invisible(output_csv)
}
