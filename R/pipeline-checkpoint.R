# Hash content, not modification times: files can change without changing size.
pipeline_file_identity <- function(paths) {
  paths <- paths[!is.na(paths) & nzchar(paths)]
  lapply(stats::setNames(paths, names(paths)), function(path) {
    if (!file.exists(path) || dir.exists(path)) {
      return(list(path = path, missing = TRUE))
    }
    list(
      path = normalizePath(path, winslash = "/", mustWork = TRUE),
      bytes = unname(file.info(path)$size),
      sha256 = digest::digest(file = path, algo = "sha256")
    )
  })
}

pipeline_tool_signature <- function(task = NULL) {
  info <- check_sct(verbose = FALSE)
  if (!isTRUE(info$available)) cli::cli_abort("A working SCT installation is required to execute images.")
  commands <- c(
    "sct_version", "sct_deepseg", "sct_label_vertebrae",
    "sct_process_segmentation", "sct_analyze_lesion", "sct_qc"
  )
  executables <- stats::setNames(vapply(commands, sct_find_executable, character(1)), commands)
  root <- dirname(dirname(info$path))
  native <- list.files(file.path(root, "bin"), pattern = "^isct_", full.names = TRUE)
  executables <- c(executables, stats::setNames(native, basename(native)))
  data_dir <- file.path(root, "data")
  model_dirs <- switch(task %||% "all",
    segment_sc = file.path(
      data_dir, "deepseg_models",
      c(
        "model_seg_sc_contrast_agnostic_nnunet",
        list.files(file.path(data_dir, "deepseg_models"), pattern = "^model_(detect_canal_sc|sc_crop)")
      )
    ),
    segment_lesion = file.path(data_dir, "deepseg_models", "model_seg_sci_multiclass_sc_lesion_nnunet"),
    label_vertebrae = file.path(data_dir, c("PAM50", "c2c3_disc_models")),
    all = data_dir,
    character()
  )
  models <- unlist(lapply(model_dirs[dir.exists(model_dirs)], function(path) {
    list.files(path, full.names = TRUE, recursive = TRUE)
  }), use.names = FALSE)
  source_files <- list.files(file.path(root, "spinalcordtoolbox"),
    pattern = "\\.py$",
    recursive = TRUE, full.names = TRUE
  )
  environment_root <- file.path(root, "python", "envs", "venv_sct")
  metadata <- c(
    Sys.glob(file.path(
      environment_root, "lib", "python*", "site-packages",
      "*.dist-info", "*"
    )),
    Sys.glob(file.path(environment_root, "Lib", "site-packages", "*.dist-info", "*"))
  )
  metadata <- metadata[basename(metadata) %in% c("METADATA", "RECORD", "direct_url.json", "entry_points.txt")]
  packages <- c("RNifti", "digest", "jsonlite", "filelock", "readxl", "readr")
  list(
    version = info$version, executables = pipeline_file_identity(executables),
    source = pipeline_file_identity(sort(source_files)),
    python_environment = pipeline_file_identity(sort(metadata)),
    r_runtime = list(
      version = as.character(getRversion()),
      packages = stats::setNames(lapply(packages, function(x) as.character(utils::packageVersion(x))), packages)
    ),
    models = pipeline_file_identity(sort(models))
  )
}

pipeline_tools_unchanged <- function(before, after) {
  # Lazy installation may add model files, but may not replace existing bytes.
  before_models <- before$models
  after_models <- after$models
  before$models <- after$models <- NULL
  if (!identical(before, after)) {
    return(FALSE)
  }
  if (!length(before_models)) {
    return(TRUE)
  }
  after_paths <- vapply(after_models, function(x) x$path, character(1))
  all(vapply(before_models, function(x) {
    index <- match(x$path, after_paths)
    !is.na(index) && !isTRUE(x$missing) && identical(x, after_models[[index]])
  }, logical(1)))
}

pipeline_code_signature <- function() {
  namespace <- environment(pipeline_code_signature)
  nms <- sort(ls(namespace, all.names = TRUE))
  functions <- lapply(nms, function(nm) {
    value <- get(nm, envir = namespace)
    if (is.function(value)) {
      list(
        name = nm, formals = deparse(formals(value), control = "keepInteger"),
        body = deparse(body(value), control = "keepInteger")
      )
    } else {
      NULL
    }
  })
  digest::digest(functions, algo = "sha256")
}

pipeline_write_receipt <- function(value, path) {
  tmp <- tempfile("receipt-", tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  saveRDS(value, tmp, version = 2)
  pipeline_atomic_publish(tmp, path)
  json_tmp <- tempfile("receipt-json-", tmpdir = dirname(path))
  on.exit(unlink(json_tmp), add = TRUE)
  jsonlite::write_json(value, json_tmp,
    auto_unbox = TRUE, pretty = TRUE,
    null = "null", na = "null"
  )
  pipeline_atomic_publish(json_tmp, paste0(path, ".json"))
  invisible(path)
}

pipeline_atomic_publish <- function(tmp, path) {
  if (!file.rename(tmp, path)) {
    # Windows does not atomically replace an existing destination.
    old <- paste0(path, ".previous")
    if (file.exists(path) && !file.rename(path, old)) cli::cli_abort("Cannot preserve checkpoint.")
    if (!file.rename(tmp, path)) {
      if (file.exists(old)) file.rename(old, path)
      cli::cli_abort("Cannot publish checkpoint.")
    }
    unlink(old)
  }
  invisible(path)
}

pipeline_write_status <- function(value, path) {
  tmp <- tempfile("status-", tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  readr::write_csv(value, tmp)
  pipeline_atomic_publish(tmp, path)
}

pipeline_read_checkpoint <- function(path, key, task, input) {
  tryCatch(pipeline_read_checkpoint_impl(path, key, task, input),
    error = function(e) NULL, warning = function(w) NULL
  )
}

pipeline_read_checkpoint_impl <- function(path, key, task, input) {
  if (!file.exists(path)) {
    return(NULL)
  }
  receipt <- tryCatch(readRDS(path), error = function(e) NULL)
  if (!is.list(receipt) || !identical(receipt$schema, 1L) || !identical(receipt$status, "complete") ||
    !identical(receipt$key, key) || !identical(receipt$task, task) ||
    !length(receipt$artifacts)) {
    return(NULL)
  }
  recorded_key <- digest::digest(list(
    task = receipt$task, contrast = receipt$contrast,
    inputs = receipt$inputs, tools = receipt$tools, code = receipt$code,
    unknown_spatial_units = receipt$unknown_spatial_units
  ), algo = "sha256")
  if (!identical(recorded_key, key) || !identical(receipt$input, input)) {
    return(NULL)
  }
  expected <- receipt$artifacts
  paths <- vapply(expected, function(x) x$path, character(1))
  task_dir <- normalizePath(dirname(path), winslash = "/", mustWork = TRUE)
  canonical <- normalizePath(paths, winslash = "/", mustWork = TRUE)
  if (anyDuplicated(canonical) || !identical(unname(paths), unname(canonical)) ||
    any(!startsWith(canonical, paste0(task_dir, "/attempt-")))) {
    return(NULL)
  }
  relative <- substring(canonical, nchar(task_dir) + 2L)
  attempts <- sub("/.*$", "", relative)
  if (length(unique(attempts)) != 1L || any(!grepl("/", relative, fixed = TRUE))) {
    return(NULL)
  }
  if (!is.character(receipt$output) || length(receipt$output) != 1L ||
    is.na(receipt$output) || !receipt$output %in% canonical) {
    return(NULL)
  }
  if (task == "segment_lesion" && !pipeline_lesion_cord(receipt$output) %in% canonical) {
    return(NULL)
  }
  if (!identical(pipeline_file_identity(paths), expected)) {
    return(NULL)
  }
  if (!pipeline_output_valid(receipt$output, task, input,
    lesion = receipt$inputs$lesion_seg$path %||% NULL
  )) {
    return(NULL)
  }
  receipt
}

pipeline_output_valid <- function(output, task, input, lesion = NULL) {
  if (!is.character(output) || length(output) != 1L || is.na(output) ||
    !file.exists(output) || dir.exists(output) || file.info(output)$size <= 0) {
    return(FALSE)
  }
  if (task %in% c("segment_sc", "segment_lesion", "label_vertebrae")) {
    ok <- sct_validate_image(output,
      reference = input,
      mask = task != "label_vertebrae",
      allow_empty = task == "segment_lesion", warn = FALSE
    )
    if (isTRUE(ok) && task == "label_vertebrae") {
      values <- as.numeric(RNifti::readNifti(output))
      ok <- all(values >= 0 & values == round(values)) && any(values > 0)
    }
    if (isTRUE(ok) && task == "segment_lesion") {
      ok <- sct_validate_image(pipeline_lesion_cord(output),
        reference = input,
        mask = TRUE, warn = FALSE
      )
    }
    return(isTRUE(ok))
  }
  if (task == "morphometry") {
    result <- tryCatch(utils::read.csv(output, check.names = FALSE), error = function(e) NULL)
    return(is.data.frame(result) && nrow(result) > 0 && "MEAN(area)" %in% names(result) &&
      is.numeric(result[["MEAN(area)"]]) && all(is.finite(result[["MEAN(area)"]])) &&
      all(result[["MEAN(area)"]] > 0))
  }
  if (task == "qc") {
    return(sct_qc_valid(dirname(output)))
  }
  if (task == "analyze_lesion") {
    empty <- is.null(lesion) || all(as.numeric(RNifti::readNifti(lesion)) == 0)
    return(sct_valid_lesion_table(output, allow_empty = empty))
  }
  FALSE
}

pipeline_lesion_cord <- function(lesion) {
  paste0(sub("_lesion_seg$", "", nii_stem(lesion)), "_sc_seg", nii_ext(lesion))
}
