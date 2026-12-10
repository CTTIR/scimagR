#' Execute and Resume a Manifest of Spinal Cord Images
#'
#' Runs the installed Spinal Cord Toolbox on explicitly selected NIfTI images.
#' Unlike [sci_run_pipeline()], this function executes external tools. A manifest
#' identifies each image and any supplied cord, lesion or vertebral masks.
#' Source images are never modified. Each attempt writes into its own directory;
#' successful checkpoints record SHA-256 fingerprints of inputs, outputs, tools,
#' model files and package code. A matching, complete checkpoint can be reused.
#'
#' Tasks run in dependency order. A failed or absent dependency blocks downstream
#' tasks; independent tasks and other subjects continue unless `stop_on_error`
#' is true. Failed attempts retain their logs and do not replace the last
#' successful checkpoint. QC reports still require a human review: a generated
#' report is not an approval of the segmentation.
#'
#' Lesion inference is opt-in and intended for T2-weighted SCI images. The default
#' workflow does not assume that a healthy image has a lesion. Supplied masks can
#' support isolated morphometry or lesion analysis without running segmentation.
#' An empty lesion mask is a valid negative result: lesion analysis is marked
#' `"skipped"`; no surrogate injury level or tissue-bridge measurement is invented.
#' When SCIsegV2 generates a cord/lesion pair, lesion analysis uses that paired
#' cord, even if a separate contrast-agnostic cord mask also exists.
#'
#' @param manifest Data frame or CSV path. Required character columns are
#'   `pat_id`, `session`, `input`. Patient/session pairs must be unique; identifiers
#'   contain letters, digits, dots, underscores or hyphens and start with a letter
#'   or digit. Optional columns: `contrast` (`"t2"`, default, or `"t1"`), `sc_seg`,
#'   `lesion_seg`, `vert_labels`. Paths refer to existing NIfTI files; supplied
#'   masks must share the image geometry. CSV columns are read as text.
#' @param output_dir Directory for derived images, logs and checkpoints.
#' @param tasks Character vector from `"segment_sc"`, `"segment_lesion"`,
#'   `"label_vertebrae"`, `"morphometry"`, `"analyze_lesion"`, `"qc"`.
#'   Defaults to cord segmentation, labelling, morphometry and QC.
#' @param resume Logical. Reuse matching, validated checkpoints. Default `TRUE`.
#' @param overwrite Logical. Force new attempts even if a checkpoint matches.
#'   Prior complete artifacts are preserved. Default `FALSE`.
#' @param stop_on_error Logical. Stop on the first failed or blocked task after
#'   saving its status. Default `FALSE`.
#' @param verbose Logical. Print progress. Default `TRUE`.
#' @return Tibble with `pat_id`, `session`, `task`, `status`, `output`, `receipt`,
#'   `message` and `duration_seconds`. Status is `"complete"`, `"cached"`,
#'   `"failed"`, `"blocked"` or `"skipped"`. The same table is saved as `pipeline-status.csv`.
#' @export
#' @examples
#' # A manifest is explicit; merely constructing it does not process any image.
#' manifest <- data.frame(
#'   pat_id = "sub-001", session = "ses-01",
#'   input = "sub-001_T2w.nii.gz"
#' )
#' \donttest{
#' if (interactive() && check_sct(FALSE)$available && file.exists(manifest$input)) {
#'   result <- sci_process_images(manifest, file.path(tempdir(), "sci-derived"))
#' }
#' }
sci_process_images <- function(manifest, output_dir,
                               tasks = c("segment_sc", "label_vertebrae", "morphometry", "qc"),
                               resume = TRUE, overwrite = FALSE,
                               stop_on_error = FALSE, verbose = TRUE) {
  tasks <- pipeline_tasks(tasks)
  manifest <- pipeline_read_manifest(manifest)
  check_single_path(output_dir)
  if (!nzchar(output_dir)) cli::cli_abort("{.arg output_dir} must not be empty.")
  for (name in c("resume", "overwrite", "stop_on_error", "verbose")) {
    value <- get(name)
    if (!is.logical(value) || length(value) != 1L || is.na(value)) {
      cli::cli_abort("{.arg {name}} must be TRUE or FALSE.")
    }
  }
  if ("segment_lesion" %in% tasks && any(manifest$contrast != "t2")) {
    cli::cli_abort("SCI lesion segmentation requires contrast = 't2'.")
  }
  code_signature <- pipeline_code_signature()
  unit_policy <- getOption("scimagR.unknown_spatial_units", "reject")
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(output_dir)) cli::cli_abort("Cannot create {.arg output_dir}.")
  output_dir <- normalizePath(output_dir, winslash = "/", mustWork = TRUE)
  lock <- filelock::lock(file.path(output_dir, ".pipeline.lock"), timeout = 0)
  if (is.null(lock)) cli::cli_abort("Another workflow holds the output directory lock.")
  on.exit(filelock::unlock(lock), add = TRUE)
  results <- list()
  for (i in seq_len(nrow(manifest))) {
    row <- manifest[i, , drop = FALSE]
    state <- as.list(row[c("sc_seg", "lesion_seg", "vert_labels")])
    state$lesion_sc_seg <- NA_character_
    for (task in tasks) {
      start <- Sys.time()
      task_dir <- pipeline_task_directory(output_dir, c(row$pat_id, row$session, task))
      receipt_path <- file.path(task_dir, "receipt.rds")
      dependencies <- pipeline_dependencies(task, state)
      missing <- dependencies
      missing <- missing[vapply(state[missing], function(x) is.na(x) || !file.exists(x), logical(1))]
      result <- list(status = "blocked", output = NA_character_, message = "")
      if (length(missing)) {
        result$message <- paste("Missing or failed dependencies:", paste(missing, collapse = ", "))
      } else if (task == "analyze_lesion" &&
        all(as.numeric(RNifti::readNifti(state$lesion_seg)) == 0)) {
        result$status <- "skipped"
        result$message <- "No lesion voxels; lesion analysis is not applicable without an explicitly supplied injury level."
      } else {
        tool_signature <- pipeline_tool_signature(task)
        inputs <- c(input = row$input, unlist(state[dependencies], use.names = TRUE))
        input_identity_before <- pipeline_file_identity(inputs)
        key <- digest::digest(
          list(
            task = task, contrast = row$contrast,
            inputs = input_identity_before, tools = tool_signature, code = code_signature,
            unknown_spatial_units = unit_policy
          ),
          algo = "sha256"
        )
        cached <- if (resume && !overwrite) {
          pipeline_read_checkpoint(receipt_path, key, task, row$input)
        } else {
          NULL
        }
        if (!is.null(cached)) {
          result <- list(status = "cached", output = cached$output, message = "Validated checkpoint")
        } else {
          result <- pipeline_execute_task(task, row, state, task_dir, verbose)
          if (identical(result$status, "complete") &&
            !identical(input_identity_before, pipeline_file_identity(inputs))) {
            result$status <- "failed"
            result$output <- NA_character_
            result$message <- "Input content changed during execution; output was not checkpointed."
            jsonlite::write_json(result, file.path(result$attempt, "attempt.json"),
              auto_unbox = TRUE, pretty = TRUE, na = "null"
            )
          }
          if (identical(result$status, "complete")) {
            tools_before <- tool_signature
            tool_signature <- pipeline_tool_signature(task)
            if (!pipeline_tools_unchanged(tools_before, tool_signature)) {
              result$status <- "failed"
              result$output <- NA_character_
              result$message <- "Tool or existing model content changed during execution; output was not checkpointed."
              jsonlite::write_json(result, file.path(result$attempt, "attempt.json"),
                auto_unbox = TRUE, pretty = TRUE, na = "null"
              )
            }
          }
          if (identical(result$status, "complete")) {
            key <- digest::digest(
              list(
                task = task, contrast = row$contrast,
                inputs = input_identity_before, tools = tool_signature, code = code_signature,
                unknown_spatial_units = unit_policy
              ),
              algo = "sha256"
            )
            artifacts <- sort(list.files(result$attempt,
              recursive = TRUE, full.names = TRUE,
              all.files = TRUE, no.. = TRUE
            ))
            artifacts <- artifacts[!dir.exists(artifacts)]
            receipt <- list(
              schema = 1L, status = "complete", task = task, key = key,
              input = row$input, contrast = row$contrast, output = result$output,
              completed_at = format(Sys.time(), tz = "UTC", usetz = TRUE),
              tools = tool_signature, tools_before = tools_before, code = code_signature,
              unknown_spatial_units = unit_policy,
              inputs = input_identity_before, artifacts = pipeline_file_identity(artifacts)
            )
            pipeline_write_receipt(receipt, receipt_path)
          }
        }
      }
      state_name <- switch(task,
        segment_sc = "sc_seg",
        segment_lesion = "lesion_seg",
        label_vertebrae = "vert_labels",
        NULL
      )
      if (!is.null(state_name)) state[[state_name]] <- result$output
      if (task == "segment_lesion") {
        state$lesion_sc_seg <- if (!is.na(result$output)) pipeline_lesion_cord(result$output) else NA_character_
        if (is.na(state$sc_seg)) state$sc_seg <- state$lesion_sc_seg
      }
      results[[length(results) + 1L]] <- tibble::tibble(
        pat_id = row$pat_id, session = row$session,
        task = task, status = result$status, output = result$output,
        receipt = if (result$status %in% c("complete", "cached")) receipt_path else NA_character_,
        message = result$message, duration_seconds = as.numeric(difftime(Sys.time(), start, units = "secs"))
      )
      combined <- dplyr::bind_rows(results)
      pipeline_write_status(combined, file.path(output_dir, "pipeline-status.csv"))
      if (verbose) cli::cli_inform("{row$pat_id}/{row$session}: {task} \u2014 {result$status}")
      if (stop_on_error && result$status %in% c("failed", "blocked")) {
        cli::cli_abort("Task {.str {task}} {result$status}: {result$message}")
      }
    }
  }
  dplyr::bind_rows(results)
}

pipeline_task_directory <- function(root, components) {
  current <- root
  for (component in components) {
    current <- file.path(current, component)
    link <- Sys.readlink(current)
    if (!is.na(link) && nzchar(link)) {
      cli::cli_abort("Task output directory contains a symbolic link.")
    }
    if (!dir.exists(current)) dir.create(current, showWarnings = FALSE)
    if (!dir.exists(current) ||
      !startsWith(normalizePath(current, winslash = "/"), paste0(root, "/"))) {
      cli::cli_abort("Task output directory escapes {.arg output_dir} or cannot be created.")
    }
  }
  current
}

pipeline_execute_task <- function(task, row, state, task_dir, verbose) {
  attempt <- tempfile("attempt-", tmpdir = task_dir)
  dir.create(attempt)
  attempt <- normalizePath(attempt, winslash = "/", mustWork = TRUE)
  old_options <- options(scimagR.command_log = file.path(attempt, "commands.jsonl"))
  on.exit(options(old_options), add = TRUE)
  messages <- character()
  lesion_cord <- if (!is.na(state$lesion_sc_seg)) state$lesion_sc_seg else state$sc_seg
  output <- tryCatch(withCallingHandlers(
    {
      switch(task,
        segment_sc = sct_segment_sc(row$input, output_dir = attempt, overwrite = TRUE, verbose = verbose),
        segment_lesion = sct_segment_lesion(row$input, output_dir = attempt, overwrite = TRUE, verbose = verbose),
        label_vertebrae = sct_label_vertebrae(row$input, state$sc_seg,
          contrast = row$contrast,
          output_dir = attempt, overwrite = TRUE, verbose = verbose
        ),
        morphometry = sct_process_segmentation(state$sc_seg, state$vert_labels,
          output_dir = attempt, verbose = verbose
        ),
        analyze_lesion = sct_analyze_lesion(state$lesion_seg, lesion_cord,
          output_dir = attempt, verbose = verbose
        ),
        qc = {
          qc_dir <- file.path(attempt, "qc")
          status <- if (!is.na(state$lesion_seg)) {
            sct_generate_qc(row$input, lesion_cord,
              qc_dir = qc_dir,
              process = "sct_deepseg_lesion", lesion = state$lesion_seg, verbose = verbose
            )
          } else {
            sct_generate_qc(row$input, state$sc_seg, qc_dir = qc_dir, verbose = verbose)
          }
          if (identical(as.integer(status), 0L)) file.path(qc_dir, "index.html") else NA_character_
        }
      )
    },
    warning = function(w) {
      messages <<- c(messages, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  ), error = function(e) {
    messages <<- c(messages, conditionMessage(e))
    NA_character_
  })
  valid <- pipeline_output_valid(output, task, row$input,
    lesion = if (task == "analyze_lesion") state$lesion_seg else NULL
  )
  if (!valid && !length(messages)) messages <- "Tool did not produce a valid expected output."
  result <- list(
    status = if (valid) "complete" else "failed",
    output = if (valid) normalizePath(output, winslash = "/", mustWork = TRUE) else NA_character_,
    message = paste(messages, collapse = "\n"), attempt = attempt
  )
  jsonlite::write_json(result, file.path(attempt, "attempt.json"),
    auto_unbox = TRUE,
    pretty = TRUE, na = "null"
  )
  result
}
