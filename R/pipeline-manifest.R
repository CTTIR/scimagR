# Read and validate the explicit inputs without evaluating project code.
pipeline_read_manifest <- function(manifest) {
  if (is.character(manifest) && length(manifest) == 1L && !is.na(manifest)) {
    check_single_path(manifest)
    if (!file.exists(manifest)) cli::cli_abort("Manifest file does not exist.")
    manifest <- readr::read_csv(manifest,
      col_types = readr::cols(.default = "c"),
      show_col_types = FALSE, progress = FALSE
    )
  }
  if (!is.data.frame(manifest) || nrow(manifest) == 0L) {
    cli::cli_abort("{.arg manifest} must be a data frame or CSV with at least one row.")
  }
  required <- c("pat_id", "session", "input")
  missing <- setdiff(required, names(manifest))
  if (length(missing)) cli::cli_abort("Manifest is missing columns: {missing}.")
  manifest <- as.data.frame(manifest, stringsAsFactors = FALSE)
  for (field in c("pat_id", "session")) {
    x <- manifest[[field]]
    if (!is.character(x) || anyNA(x) || any(!grepl("^[A-Za-z0-9][A-Za-z0-9._-]*$", x)) ||
      any(x %in% c(".", ".."))) {
      cli::cli_abort("Manifest {.field {field}} must contain safe, nonempty character identifiers.")
    }
  }
  if (anyDuplicated(manifest[c("pat_id", "session")])) {
    cli::cli_abort("Duplicate patient/session rows in manifest; use distinct session identifiers.")
  }
  if (!"contrast" %in% names(manifest)) manifest$contrast <- "t2"
  if (anyNA(manifest$contrast) || any(!manifest$contrast %in% c("t1", "t2"))) {
    cli::cli_abort("Manifest {.field contrast} must be {.str t1} or {.str t2}.")
  }
  for (field in c("sc_seg", "lesion_seg", "vert_labels")) {
    if (!field %in% names(manifest)) manifest[[field]] <- NA_character_
  }
  for (i in seq_len(nrow(manifest))) {
    for (field in c("input", "sc_seg", "lesion_seg", "vert_labels")) {
      path <- manifest[[field]][[i]]
      optional <- field != "input"
      if (optional && (is.na(path) || identical(path, ""))) {
        manifest[[field]][[i]] <- NA_character_
        next
      }
      if (!is.character(path) || length(path) != 1L || is.na(path) ||
        !file.exists(path) || dir.exists(path)) {
        cli::cli_abort("Manifest row {i}: invalid {.field {field}} file.")
      }
      reference <- if (optional) manifest$input[[i]] else NULL
      if (!sct_validate_image(path,
        reference = reference,
        mask = field %in% c("sc_seg", "lesion_seg"),
        allow_empty = field %in% c("input", "lesion_seg"),
        warn = FALSE
      )) {
        cli::cli_abort("Manifest row {i}: invalid {.field {field}} image or geometry.")
      }
      if (field == "vert_labels") {
        values <- as.numeric(RNifti::readNifti(path))
        if (any(values < 0 | values != round(values)) || !any(values > 0)) {
          cli::cli_abort("Manifest row {i}: {.field vert_labels} must contain positive integer labels.")
        }
      }
      manifest[[field]][[i]] <- normalizePath(path, winslash = "/", mustWork = TRUE)
    }
  }
  manifest
}

pipeline_tasks <- function(tasks) {
  order <- c(
    "segment_sc", "segment_lesion", "label_vertebrae", "morphometry",
    "analyze_lesion", "qc"
  )
  if (!is.character(tasks) || !length(tasks) || anyNA(tasks) ||
    any(!tasks %in% order) || anyDuplicated(tasks)) {
    cli::cli_abort("{.arg tasks} must contain distinct names from: {order}.")
  }
  order[order %in% tasks]
}

pipeline_dependencies <- function(task, state = NULL) {
  lesion_cord <- if (!is.null(state) && !is.null(state$lesion_sc_seg) &&
    !is.na(state$lesion_sc_seg)) {
    "lesion_sc_seg"
  } else {
    "sc_seg"
  }
  qc_deps <- if (!is.null(state) && !is.na(state$lesion_seg)) {
    c(lesion_cord, "lesion_seg")
  } else {
    "sc_seg"
  }
  switch(task,
    label_vertebrae = "sc_seg",
    morphometry = c("sc_seg", "vert_labels"),
    analyze_lesion = c(lesion_cord, "lesion_seg"),
    qc = qc_deps,
    character()
  )
}
