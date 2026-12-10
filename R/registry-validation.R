# Shared validation for identifiers used in tables and directory names.
check_registry_ids <- function(data, unique_sessions = FALSE) {
  required <- c("pat_id", "session")
  missing <- setdiff(required, names(data))
  if (length(missing)) {
    cli::cli_abort("Missing required columns: {.field {missing}}",
      class = "scimagR_error_input"
    )
  }
  for (name in required) {
    value <- data[[name]]
    if (!is.atomic(value) || is.list(value)) {
      cli::cli_abort("{.arg {name}} must contain text identifiers.",
        class = "scimagR_error_input"
      )
    }
    value <- as.character(value)
    bad <- is.na(value) | !nzchar(trimws(value)) |
      value %in% c(".", "..") |
      grepl("[/\\\\<>:\"|?*[:cntrl:]]|[. ]$", value) |
      grepl("^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\\..*)?$", value,
        ignore.case = TRUE
      )
    if (any(bad)) {
      cli::cli_abort(
        "{.arg {name}} must be nonmissing, path-safe single identifiers.",
        class = "scimagR_error_input"
      )
    }
    data[[name]] <- value
  }
  if (unique_sessions && anyDuplicated(data[required])) {
    cli::cli_abort("Duplicate pat_id x session records.",
      class = "scimagR_error_input"
    )
  }
  data
}

# Parse ISO dates without accepting truncated strings or impossible dates.
as_registry_date <- function(x, name, allow_na = TRUE) {
  if (inherits(x, "Date")) {
    out <- x
    bad <- !is.na(x) & !is.finite(as.numeric(x))
  } else {
    if (is.factor(x)) x <- as.character(x)
    if (is.logical(x) && all(is.na(x))) x <- as.character(x)
    if (!is.character(x)) {
      cli::cli_abort("{.arg {name}} must contain Date values or ISO dates.",
        class = "scimagR_error_input"
      )
    }
    out <- suppressWarnings(as.Date(x, format = "%Y-%m-%d"))
    bad <- !is.na(x) & (is.na(out) |
      !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x) |
      format(out, "%Y-%m-%d") != x)
  }
  if (!allow_na) bad <- bad | is.na(out)
  if (any(bad)) {
    cli::cli_abort("{.arg {name}} contains invalid date values.",
      class = "scimagR_error_input"
    )
  }
  names(out) <- names(x)
  out
}

validate_date_map <- function(x, name) {
  ids <- names(x)
  if (is.null(ids) || length(ids) != length(x) ||
    anyNA(ids) || any(!nzchar(trimws(ids)))) {
    cli::cli_abort("{.arg {name}} must be named by patient ID.",
      class = "scimagR_error_input"
    )
  }
  if (anyDuplicated(ids)) {
    cli::cli_abort("{.arg {name}} must have unique patient ID names.",
      class = "scimagR_error_input"
    )
  }
  as_registry_date(x, name)
}

check_artifact_values <- function(x, name = "artifact_grade") {
  if (!(is.numeric(x) || (is.logical(x) && all(is.na(x)))) ||
    any(!is.na(x) & (!is.finite(x) | x < 0 | x > 4 | x != round(x)))) {
    cli::cli_abort("{.arg {name}} must contain whole grades in 0-4 or NA.",
      class = "scimagR_error_input"
    )
  }
  invisible(TRUE)
}
