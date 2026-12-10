#' Filter to Evaluable Imaging Sessions
#'
#' Filters a dataset to sessions that meet artefact grade and modality
#' criteria for analysis.
#'
#' @param df Data frame with `artifact_grade` and `modality` columns.
#' @param max_artifact Integer. Maximum artefact grade to include. Default `2`.
#' @param modalities Character vector. Modalities to include.
#'   Default `c("MRT", "CT+MRT")`.
#' @param verbose Logical. Print exclusion summary. Default `TRUE`.
#' @param missing_artifact How to handle unknown artefact grades: `"exclude"`
#'   (default), `"include"`, or `"error"`. Invalid grades are always rejected.
#' @return Filtered data frame.
#' @export
#' @examples
#' reg <- validate_registry(
#'   system.file("extdata", "example_registry.csv", package = "scimagR")
#' )
#' evaluable <- filter_evaluable(reg, max_artifact = 1)
#' evaluable
filter_evaluable <- function(df,
                             max_artifact = 2,
                             modalities = c("MRT", "CT+MRT"),
                             verbose = TRUE,
                             missing_artifact = c("exclude", "include", "error")) {
  rlang::check_required(df)
  df <- tibble::as_tibble(df)
  missing_artifact <- match.arg(missing_artifact)
  missing <- setdiff(c("artifact_grade", "modality"), names(df))
  if (length(missing)) {
    cli::cli_abort("Missing required columns: {.field {missing}}")
  }
  check_artifact_values(df$artifact_grade)
  if (!is.numeric(max_artifact) || length(max_artifact) != 1L ||
    is.na(max_artifact)) {
    cli::cli_abort("{.arg max_artifact} must be one whole grade in 0-4.")
  }
  check_artifact_values(max_artifact, "max_artifact")
  if (!is.character(modalities) || !length(modalities) || anyNA(modalities) ||
    any(!modalities %in% c("CT", "MRT", "CT+MRT"))) {
    cli::cli_abort("{.arg modalities} must contain CT, MRT or CT+MRT.")
  }
  if (missing_artifact == "error" && anyNA(df$artifact_grade)) {
    cli::cli_abort("Unknown artifact_grade values need an explicit policy.")
  }

  n_before <- nrow(df)

  if ("artifact_grade" %in% names(df)) {
    df <- dplyr::filter(
      df,
      (is.na(.data$artifact_grade) & missing_artifact == "include") |
        (!is.na(.data$artifact_grade) & .data$artifact_grade <= max_artifact)
    )
  }

  if ("modality" %in% names(df)) {
    df <- dplyr::filter(df, .data$modality %in% modalities)
  }

  n_after <- nrow(df)

  if (verbose) {
    cli::cli_inform(
      "Filtered: {n_before} -> {n_after} ({n_before - n_after} excluded)"
    )
  }

  df
}

#' Log an Exclusion Step
#'
#' Records before/after row counts and reason for an exclusion step.
#' Useful for building a CONSORT-style exclusion flow.
#'
#' @param step Character. Name of the exclusion step.
#' @param n_before Integer. Row count before filtering.
#' @param n_after Integer. Row count after filtering.
#' @param reason Character. Reason for exclusion.
#' @return A 1-row tibble with columns: `step`, `n_before`, `n_after`,
#'   `n_excluded`, `reason`.
#' @export
#' @examples
#' log_exclusion("Artefact filter", 100, 85, "artifact_grade > 2")
log_exclusion <- function(step, n_before, n_after, reason = "") {
  rlang::check_required(step)
  rlang::check_required(n_before)
  rlang::check_required(n_after)
  for (name in c("n_before", "n_after")) {
    value <- get(name)
    if (!is.numeric(value) || length(value) != 1L) {
      cli::cli_abort("{.arg {name}} must be a single numeric count.")
    }
    if (is.na(value) || !is.finite(value)) {
      cli::cli_abort("{.arg {name}} must be finite.")
    }
    if (value < 0) cli::cli_abort("{.arg {name}} must be nonnegative.")
    if (value != round(value)) cli::cli_abort("{.arg {name}} must be a whole count.")
  }
  if (n_after > n_before) {
    cli::cli_abort("{.arg n_after} cannot exceed {.arg n_before}.")
  }
  count <- function(x) if (x <= .Machine$integer.max) as.integer(x) else x

  tibble::tibble(
    step = step,
    n_before = count(n_before),
    n_after = count(n_after),
    n_excluded = count(n_before - n_after),
    reason = reason
  )
}
