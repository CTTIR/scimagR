#' Create an Imaging Registry from DICOM Metadata
#'
#' Takes raw DICOM metadata (from [extract_dicom_metadata()]), restructures
#' it into a proper imaging registry with computed fields (days_post_trauma,
#' phase classification), and optionally saves to CSV.
#'
#' The DICOM modality code `"MR"` is recoded to the registry code `"MRT"`
#' used by [validate_registry()] and the plotting palettes; `"CT"` and
#' `"CT+MRT"` are kept.
#'
#' Trauma and surgery dates are matched to the patients by name, comparing
#' `pat_id` as text, so numeric patient IDs (e.g. folders named `1`, `2`,
#' ...) get their own dates. A CSV is read with `pat_id` and `session` as
#' text.
#' Date maps must have unique, nonempty patient names. Dates must be `Date`
#' values or valid ISO `YYYY-MM-DD` strings; missing dates remain missing.
#'
#' @param dicom_meta Data frame or character path to DICOM metadata CSV.
#' @param trauma_dates Named vector: names = pat_id, values = trauma date
#'   (Date or character coercible to Date).
#' @param op_dates Named vector: names = pat_id, values = OP date. Optional.
#' @param output_csv Character. Path to save registry. Optional.
#' @return Tibble with registry columns.
#' @export
#' @examples
#' # Metadata as returned by extract_dicom_metadata() (synthetic values).
#' meta <- data.frame(
#'   pat_id = c("SCI001", "SCI001", "SCI002"),
#'   session = c("ses-01", "ses-02", "ses-01"),
#'   study_date = c("2024-01-20", "2024-03-15", "2024-02-25"),
#'   modality = c("MR", "MR", "CT"),
#'   series_description = c("T2w_sag", "T2w_sag", "CT_cervical"),
#'   field_strength = c(3, 3, NA)
#' )
#' trauma <- c(SCI001 = "2024-01-15", SCI002 = "2024-02-20")
#' reg <- create_registry(meta, trauma)
#' reg
create_registry <- function(dicom_meta,
                            trauma_dates,
                            op_dates = NULL,
                            output_csv = NULL) {
  rlang::check_required(dicom_meta)
  rlang::check_required(trauma_dates)

  if (is.character(dicom_meta) && length(dicom_meta) == 1) {
    dicom_meta <- read_id_csv(dicom_meta)
  }
  dicom_meta <- tibble::as_tibble(dicom_meta)

  required_cols <- c("pat_id", "session", "study_date", "modality")
  missing_cols <- setdiff(required_cols, names(dicom_meta))
  if (length(missing_cols) > 0) {
    cli::cli_abort("DICOM metadata missing columns: {.field {missing_cols}}")
  }

  dicom_meta <- check_registry_ids(dicom_meta, unique_sessions = TRUE)
  dicom_meta$study_date <- as_registry_date(dicom_meta$study_date, "study_date")
  trauma_dates <- validate_date_map(trauma_dates, "trauma_dates")

  # Look dates up by name: indexing a named vector with a numeric patient ID
  # would pick dates by position and silently give patients wrong dates.
  no_date <- setdiff(
    unique(as.character(dicom_meta$pat_id)), names(trauma_dates)
  )
  if (length(no_date) > 0) {
    cli::cli_warn(
      paste(
        "No trauma date for {.val {no_date}};",
        "their days_post_trauma and phase are NA."
      )
    )
  }

  registry <- dicom_meta |>
    dplyr::mutate(
      modality = dplyr::if_else(
        .data$modality %in% "MR", "MRT", as.character(.data$modality)
      ),
      study_date = as.Date(.data$study_date),
      trauma_date = trauma_dates[as.character(.data$pat_id)],
      days_post_trauma = as.integer(
        difftime(.data$study_date, .data$trauma_date, units = "days")
      ),
      phase = classify_phase(.data$days_post_trauma)
    )

  if (!is.null(op_dates)) {
    op_dates <- validate_date_map(op_dates, "op_dates")
    registry <- registry |>
      dplyr::mutate(
        op_date = op_dates[as.character(.data$pat_id)],
        days_post_op = as.integer(
          difftime(.data$study_date, .data$op_date, units = "days")
        )
      )
  }

  if (!is.null(output_csv)) {
    output_dir <- dirname(output_csv)
    if (!dir.exists(output_dir)) {
      dir.create(output_dir, recursive = TRUE)
    }
    write_data_atomically(output_csv, function(path) readr::write_csv(registry, path))
    cli::cli_alert_success("Registry saved: {.path {output_csv}}")
  }

  registry
}

#' Validate an Imaging Registry
#'
#' Checks: required columns present, no duplicate `pat_id` x `session`,
#' dates are valid, `days_post_trauma` >= 0, `artifact_grade` in 0--4,
#' `modality` in allowed values (`"CT"`, `"MRT"`, `"CT+MRT"`).
#' Patient and session IDs must be nonmissing path-safe components. Observed
#' dates must be valid ISO dates, artefact grades whole numbers, and intervals
#' finite whole days. Supplied interval and phase columns must agree with the
#' corresponding dates and days. Missing dates/measurements remain allowed.
#'
#' @param registry Data frame or character path to CSV.
#' @param strict Logical. Stop on errors (`TRUE`) or warn (`FALSE`).
#'   Default `TRUE`.
#' @return Invisibly returns the validated registry tibble.
#' @export
#' @examples
#' reg_file <- system.file("extdata", "example_registry.csv",
#'   package = "scimagR"
#' )
#' reg <- validate_registry(reg_file)
#' reg
validate_registry <- function(registry, strict = TRUE) {
  if (!is.logical(strict) || length(strict) != 1L || is.na(strict)) {
    cli::cli_abort("{.arg strict} must be TRUE or FALSE.")
  }
  if (is.character(registry) && length(registry) == 1) {
    registry <- read_id_csv(registry)
  }
  registry <- tibble::as_tibble(registry)

  issues <- character()

  required_cols <- c("pat_id", "session", "study_date", "modality")
  missing_cols <- setdiff(required_cols, names(registry))
  if (length(missing_cols) > 0) {
    issues <- c(issues, glue::glue(
      "Missing required columns: {paste(missing_cols, collapse = ', ')}"
    ))
  }

  capture_issue <- function(expr) {
    tryCatch(expr, error = function(e) {
      issues <<- c(issues, conditionMessage(e))
      NULL
    })
  }
  if (all(c("pat_id", "session") %in% names(registry))) {
    checked <- capture_issue(check_registry_ids(registry, unique_sessions = TRUE))
    if (!is.null(checked)) registry <- checked
  }
  for (name in intersect(c("study_date", "trauma_date", "op_date"), names(registry))) {
    checked <- capture_issue(as_registry_date(registry[[name]], name))
    if (!is.null(checked)) registry[[name]] <- checked
  }

  if ("days_post_trauma" %in% names(registry)) {
    days <- registry$days_post_trauma
    if (!is.numeric(days) && !(is.logical(days) && all(is.na(days)))) {
      issues <- c(issues, "days_post_trauma must be numeric")
    } else if (any(!is.na(days) & (!is.finite(days) | days < 0 | days != round(days)))) {
      issues <- c(issues, "days_post_trauma must be finite whole days, not negative")
    }
  }
  if ("days_post_op" %in% names(registry)) {
    days <- registry$days_post_op
    if (!(is.numeric(days) || (is.logical(days) && all(is.na(days)))) ||
      any(!is.na(days) & (!is.finite(days) | days != round(days)))) {
      issues <- c(issues, "days_post_op must contain finite whole days or NA")
    }
  }
  if ("phase" %in% names(registry)) {
    phase <- as.character(registry$phase)
    allowed <- c("hyperacute", "acute", "subacute", "intermediate", "chronic")
    if (any(!is.na(phase) & !phase %in% allowed)) {
      issues <- c(issues, "phase contains invalid values")
    }
    if ("days_post_trauma" %in% names(registry) &&
      is.numeric(registry$days_post_trauma) &&
      all(is.na(registry$days_post_trauma) |
        (is.finite(registry$days_post_trauma) & registry$days_post_trauma >= 0))) {
      expected <- as.character(classify_phase(registry$days_post_trauma))
      if (any(xor(is.na(expected), is.na(phase)) |
        (!is.na(expected) & !is.na(phase) & expected != phase))) {
        issues <- c(issues, "phase is inconsistent with days_post_trauma")
      }
    }
  }

  if ("artifact_grade" %in% names(registry)) {
    capture_issue(check_artifact_values(registry$artifact_grade))
  }

  for (item in list(
    c("trauma_date", "days_post_trauma"),
    c("op_date", "days_post_op")
  )) {
    if (all(c("study_date", item) %in% names(registry)) &&
      inherits(registry$study_date, "Date") &&
      inherits(registry[[item[1]]], "Date") && is.numeric(registry[[item[2]]])) {
      expected <- as.numeric(registry$study_date - registry[[item[1]]])
      actual <- registry[[item[2]]]
      bad <- xor(is.na(expected), is.na(actual)) |
        (!is.na(expected) & !is.na(actual) & expected != actual)
      if (any(bad)) issues <- c(issues, paste(item[2], "is inconsistent with dates"))
    }
  }

  allowed_modalities <- c("CT", "MRT", "CT+MRT")
  if ("modality" %in% names(registry)) {
    bad_mod <- !is.na(registry$modality) &
      !registry$modality %in% allowed_modalities
    if (any(bad_mod)) {
      bad_vals <- unique(registry$modality[bad_mod])
      issues <- c(
        issues,
        glue::glue(
          "Invalid modality values: {paste(bad_vals, collapse = ', ')}. ",
          "Allowed: {paste(allowed_modalities, collapse = ', ')}"
        )
      )
    }
  }

  if (length(issues) > 0) {
    report_fn <- if (strict) cli::cli_abort else cli::cli_warn
    report_fn(c(
      "Registry validation failed:",
      stats::setNames(issues, rep("x", length(issues)))
    ))
  } else {
    cli::cli_alert_success("Registry validation passed.")
  }

  invisible(registry)
}

# Read a metadata or registry CSV with the patient and session ID columns
# as text, so that IDs such as "12" stay IDs instead of becoming numbers.
read_id_csv <- function(path) {
  header <- names(readr::read_csv(path, n_max = 0, show_col_types = FALSE))
  id_cols <- intersect(c("pat_id", "session"), header)
  id_types <- stats::setNames(
    rep(list(readr::col_character()), length(id_cols)), id_cols
  )
  col_types <- do.call(
    readr::cols, c(id_types, list(.default = readr::col_guess()))
  )
  readr::read_csv(path, col_types = col_types)
}
