#' Create a QC Segmentation Log
#'
#' Creates an empty QC log tibble or reads an existing one from CSV.
#'
#' @param path Character. Optional path to existing QC log CSV.
#' @return Tibble with QC log columns: `pat_id`, `session`, `rater`,
#'   `date`, `seg_type`, `quality`, `notes`.
#' @export
#' @examples
#' qc <- create_qc_log()
create_qc_log <- function(path = NULL) {
  if (!is.null(path) && file.exists(path)) {
    out <- read_id_csv(path)
    return(validate_qc_log(out))
  }

  tibble::tibble(
    pat_id = character(),
    session = character(),
    rater = character(),
    date = as.Date(character()),
    seg_type = character(),
    quality = character(),
    notes = character()
  )
}

#' Update a QC Log
#'
#' Adds one or more QC entries to a QC log.
#'
#' @param qc_log Tibble. Existing QC log (from [create_qc_log()]).
#' @param entries Data frame. New entries with the same columns as `qc_log`.
#' @param output_csv Character. Optional path to save updated log.
#' @details Saving uses an exclusive directory lock and an atomic replacement.
#'   If a file already exists, it must match `qc_log`; otherwise the caller
#'   must reload it before appending, preventing a stale writer losing entries.
#' @return Updated QC log tibble.
#' @export
#' @examples
#' qc <- create_qc_log()
#' entry <- tibble::tibble(
#'   pat_id = "SCI001", session = "ses-01", rater = "RH",
#'   date = Sys.Date(), seg_type = "sc", quality = "good", notes = ""
#' )
#' qc <- update_qc_log(qc, entry)
#' qc
update_qc_log <- function(qc_log, entries, output_csv = NULL) {
  rlang::check_required(qc_log)
  rlang::check_required(entries)

  qc_log <- validate_qc_log(qc_log)
  entries <- validate_qc_log(entries)
  updated <- dplyr::bind_rows(qc_log, entries)

  if (!is.null(output_csv)) {
    parent <- dirname(output_csv)
    if (!dir.exists(parent)) dir.create(parent, recursive = TRUE)
    lock <- paste0(output_csv, ".lock")
    if (!dir.create(lock, showWarnings = FALSE)) {
      cli::cli_abort("QC output is locked: {.path {lock}}")
    }
    on.exit(unlink(lock, recursive = TRUE), add = TRUE)
    if (file.exists(output_csv)) {
      previous <- validate_qc_log(read_id_csv(output_csv))
      canonical <- function(x) {
        lapply(x[sort(names(x))], function(value) {
          value <- as.character(value)
          value[is.na(value) | value == ""] <- NA_character_
          value
        })
      }
      if (!identical(canonical(previous), canonical(qc_log))) {
        cli::cli_abort("QC log changed on disk; reload it before saving a stale update.")
      }
    }
    write_data_atomically(output_csv, function(path) readr::write_csv(updated, path))
    cli::cli_alert_success("QC log updated: {.path {output_csv}}")
  }

  updated
}

#' Validate a QC Log
#'
#' Checks required columns and valid quality values.
#' IDs are preserved as text. Invalid or missing quality/identifiers and
#' unrecognised segmentation types cause an error. Supported types are `sc`,
#' `lesion`, `vertebral`, `vertebrae` and `labels`.
#'
#' @param qc_log Data frame or path to CSV.
#' @return Invisibly returns the validated QC log.
#' @export
#' @examples
#' qc <- tibble::tibble(
#'   pat_id = "SCI001", session = "ses-01", rater = "RH",
#'   date = as.Date("2025-01-10"), seg_type = "sc", quality = "good",
#'   notes = ""
#' )
#' validate_qc_log(qc)
validate_qc_log <- function(qc_log) {
  if (is.character(qc_log) && length(qc_log) == 1) {
    qc_log <- read_id_csv(qc_log)
  }
  qc_log <- tibble::as_tibble(qc_log)

  required_cols <- c("pat_id", "session", "seg_type", "quality")
  missing_cols <- setdiff(required_cols, names(qc_log))
  if (length(missing_cols) > 0) {
    cli::cli_abort("QC log missing columns: {.field {missing_cols}}")
  }
  qc_log <- check_registry_ids(qc_log)
  if ("date" %in% names(qc_log)) {
    qc_log$date <- as_registry_date(qc_log$date, "date")
  }
  valid_types <- c("sc", "lesion", "vertebral", "vertebrae", "labels")
  if (anyNA(qc_log$seg_type) || any(!qc_log$seg_type %in% valid_types)) {
    cli::cli_abort("Invalid seg_type values; expected {.val {valid_types}}.")
  }

  valid_quality <- c("good", "acceptable", "poor", "failed")
  if ("quality" %in% names(qc_log)) {
    bad <- is.na(qc_log$quality) | !qc_log$quality %in% valid_quality
    if (any(bad)) {
      cli::cli_abort(c(
        "Invalid quality values: {unique(qc_log$quality[bad])}.",
        "i" = "Expected: {paste(valid_quality, collapse = ', ')}"
      ))
    }
  }

  cli::cli_alert_success("QC log validation passed.")
  invisible(qc_log)
}
