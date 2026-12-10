image_workflow_fixture <- function() {
  root <- tempfile("image-workflow-")
  dir.create(root)
  image <- file.path(root, "input image.nii.gz")
  write_sct_nifti(array(1, c(8, 8, 8)), image)
  list(
    root = root, input = image, output = file.path(root, "derived"),
    manifest = data.frame(pat_id = "001", session = "ses-01", input = image)
  )
}

mock_image_workflow <- function(fail_label = FALSE, .env = parent.frame()) {
  testthat::local_mocked_bindings(
    pipeline_tool_signature = function(...) list(version = "fixture-1"),
    sct_segment_sc = function(input, output_dir, ...) {
      out <- file.path(output_dir, "cord.nii.gz")
      write_sct_nifti(array(1, c(8, 8, 8)), out)
      out
    },
    sct_label_vertebrae = function(input, segmentation, output_dir, ...) {
      if (fail_label) {
        return(NA_character_)
      }
      out <- file.path(output_dir, "levels.nii.gz")
      write_sct_nifti(array(2, c(8, 8, 8)), out)
      out
    },
    sct_process_segmentation = function(sc_seg, vert_labels, output_dir, ...) {
      out <- file.path(output_dir, "cord_csa.csv")
      writeLines(c("VertLevel,MEAN(area)", "2,64"), out)
      out
    },
    sct_generate_qc = function(input, segmentation, qc_dir, ...) {
      write_pipeline_qc(qc_dir)
      0L
    },
    .env = .env
  )
}

test_that("image manifest validation happens before output creation", {
  f <- image_workflow_fixture()
  bad <- f$manifest
  bad$pat_id <- "../escape"
  expect_error(sci_process_images(bad, f$output), "pat_id")
  expect_false(dir.exists(f$output))
  expect_error(
    sci_process_images(rbind(f$manifest, f$manifest), f$output),
    "Duplicate"
  )
  bad <- f$manifest
  bad$session <- NA_character_
  expect_error(sci_process_images(bad, f$output), "session")
  bad <- f$manifest
  bad$input <- file.path(f$root, "absent.nii.gz")
  expect_error(sci_process_images(bad, f$output), "input")
  expect_error(
    sci_process_images(f$manifest, f$output, tasks = "typo"),
    "tasks"
  )
  expect_false(dir.exists(f$output))
})

test_that("workflow executes dependency order and preserves raw image", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  before <- unname(tools::md5sum(f$input))
  result <- sci_process_images(f$manifest, f$output,
    tasks = c("qc", "morphometry", "label_vertebrae", "segment_sc"), verbose = FALSE
  )
  expect_identical(
    result$task,
    c("segment_sc", "label_vertebrae", "morphometry", "qc")
  )
  expect_identical(result$status, rep("complete", 4))
  expect_true(all(file.exists(result$output)))
  expect_true(all(file.exists(result$receipt)))
  expect_identical(unname(tools::md5sum(f$input)), before)
  expect_identical(result$pat_id, rep("001", 4))
})

test_that("unchanged valid work is reused and corrupt work is repaired", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  first <- sci_process_images(f$manifest, f$output, verbose = FALSE)
  second <- sci_process_images(f$manifest, f$output, verbose = FALSE)
  expect_identical(second$status, rep("cached", 4))
  writeLines("truncated", first$output[[1]])
  repaired <- sci_process_images(f$manifest, f$output, verbose = FALSE)
  expect_identical(repaired$status[[1]], "complete")
  expect_true(all(repaired$status %in% c("complete", "cached")))
  expect_silent(RNifti::readNifti(repaired$output[[1]]))
})

test_that("equivalent wrapper path spellings produce canonical reusable outputs", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  calls <- 0L
  testthat::local_mocked_bindings(sct_segment_sc = function(input, output_dir, ...) {
    calls <<- calls + 1L
    expect_identical(output_dir, normalizePath(output_dir, winslash = "/", mustWork = TRUE))
    output <- file.path(output_dir, ".", "cord.nii.gz")
    write_sct_nifti(array(1, c(8, 8, 8)), output)
    output
  })
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expected <- normalizePath(first$output, winslash = "/", mustWork = TRUE)
  expect_identical(first$output, expected)
  expect_identical(readRDS(first$receipt)$output, expected)
  second <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(second$status, "cached")
  expect_identical(second$output, expected)
  expect_identical(calls, 1L)
})

test_that("input and tool changes invalidate checkpoint identity", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  write_sct_nifti(array(2, c(8, 8, 8)), f$input)
  changed <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(changed$status, "complete")
  testthat::local_mocked_bindings(pipeline_tool_signature = function(...) list(version = "fixture-2"))
  changed_tool <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(changed_tool$status, "complete")
})

test_that("partial receipts never qualify as cached work", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  writeLines('{"status":"complete"', first$receipt)
  expect_identical(sci_process_images(f$manifest, f$output,
    tasks = "segment_sc",
    verbose = FALSE
  )$status, "complete")
})

test_that("readable but malformed checkpoint records trigger repair", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  receipt <- readRDS(first$receipt)
  receipt$artifacts <- list(list())
  saveRDS(receipt, first$receipt)
  repaired <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(repaired$status, "complete")
})

test_that("failed dependency blocks downstream tasks without false success", {
  f <- image_workflow_fixture()
  mock_image_workflow(fail_label = TRUE)
  result <- sci_process_images(f$manifest, f$output, verbose = FALSE)
  expect_identical(result$status, c("complete", "failed", "blocked", "complete"))
  expect_true(is.na(result$output[[2]]))
  expect_true(is.na(result$output[[3]]))
  expect_error(sci_process_images(f$manifest, f$output,
    stop_on_error = TRUE,
    verbose = FALSE
  ), "label_vertebrae")
})

test_that("valid supplied masks support isolated morphometry", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  f$manifest$sc_seg <- file.path(f$root, "manual cord.nii.gz")
  f$manifest$vert_labels <- file.path(f$root, "manual levels.nii.gz")
  write_sct_nifti(array(1, c(8, 8, 8)), f$manifest$sc_seg)
  write_sct_nifti(array(2, c(8, 8, 8)), f$manifest$vert_labels)
  result <- sci_process_images(f$manifest, f$output, tasks = "morphometry", verbose = FALSE)
  expect_identical(result$status, "complete")
  expect_equal(utils::read.csv(result$output, check.names = FALSE)[["MEAN(area)"]], 64)
})

test_that("missing dependencies are blocked and invalid supplied geometry rejected", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  expect_identical(sci_process_images(f$manifest, f$output,
    tasks = "morphometry",
    verbose = FALSE
  )$status, "blocked")
  f$manifest$sc_seg <- file.path(f$root, "bad geometry.nii.gz")
  write_sct_nifti(array(1, c(4, 4, 4)), f$manifest$sc_seg)
  expect_error(sci_process_images(f$manifest, f$output, tasks = "qc"), "sc_seg")
})

test_that("subjects with matching image basenames remain separate", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  manifest <- rbind(f$manifest, transform(f$manifest, pat_id = "002"))
  result <- sci_process_images(manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(result$status, c("complete", "complete"))
  expect_equal(length(unique(result$output)), 2L)
})

test_that("failed reruns retain the last complete artifacts and do not cache failure", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  before <- unname(tools::md5sum(first$output))
  testthat::local_mocked_bindings(sct_segment_sc = function(...) NA_character_)
  failed <- sci_process_images(f$manifest, f$output,
    tasks = "segment_sc",
    overwrite = TRUE, verbose = FALSE
  )
  expect_identical(failed$status, "failed")
  expect_identical(unname(tools::md5sum(first$output)), before)
})

test_that("CSV manifests retain textual IDs and reject zero-row inputs", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  csv <- file.path(f$root, "manifest.csv")
  utils::write.csv(f$manifest, csv, row.names = FALSE)
  result <- sci_process_images(csv, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(result$pat_id, "001")
  expect_error(sci_process_images(f$manifest[FALSE, ], f$output), "row")
})

test_that("pre-existing subject symlinks cannot write outside the output root", {
  skip_on_os("windows")
  f <- image_workflow_fixture()
  mock_image_workflow()
  outside <- file.path(f$root, "outside")
  dir.create(outside)
  dir.create(f$output)
  expect_true(file.symlink(outside, file.path(f$output, "001")))
  expect_error(
    sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE),
    "symbolic|escapes"
  )
  expect_length(list.files(outside, all.files = TRUE, no.. = TRUE), 0L)
})

test_that("status publication cannot follow a symlink into an input image", {
  skip_on_os("windows")
  f <- image_workflow_fixture()
  mock_image_workflow()
  dir.create(f$output)
  before <- unname(tools::md5sum(f$input))
  expect_true(file.symlink(f$input, file.path(f$output, "pipeline-status.csv")))
  result <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(result$status, "complete")
  expect_identical(unname(tools::md5sum(f$input)), before)
})

test_that("a model downloaded during execution is captured in the checkpoint", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  marker <- file.path(f$root, "downloaded-model")
  testthat::local_mocked_bindings(
    pipeline_tool_signature = function(...) {
      list(
        version = "fixture",
        models = pipeline_file_identity(if (file.exists(marker)) marker else character())
      )
    },
    sct_segment_sc = function(input, output_dir, ...) {
      writeLines("model", marker)
      output <- file.path(output_dir, "cord.nii.gz")
      write_sct_nifti(array(1, c(8, 8, 8)), output)
      output
    }
  )
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_length(readRDS(first$receipt)$tools$models, 1L)
  second <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(second$status, "cached")
})

test_that("SCI lesion analysis uses its paired cord and can run without separate cord inference", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  testthat::local_mocked_bindings(
    sct_segment_lesion = function(input, output_dir, ...) {
      output <- file.path(output_dir, "sci_lesion_seg.nii.gz")
      lesion <- array(0, c(8, 8, 8))
      lesion[4, 4, 4] <- 1
      write_sct_nifti(lesion, output)
      write_sct_nifti(array(0.75, c(8, 8, 8)), file.path(output_dir, "sci_sc_seg.nii.gz"))
      output
    },
    sct_analyze_lesion = function(lesion_seg, sc_seg, output_dir, ...) {
      output <- file.path(output_dir, "sci_analysis.xlsx")
      writexl::write_xlsx(list(measures = data.frame(
        "volume [mm3]" = 0, cord_mean = mean(RNifti::readNifti(sc_seg)), check.names = FALSE
      )), output)
      output
    }
  )
  result <- sci_process_images(f$manifest, f$output,
    tasks = c("segment_sc", "segment_lesion", "analyze_lesion"), verbose = FALSE
  )
  expect_identical(result$status, rep("complete", 3))
  expect_equal(readxl::read_excel(result$output[[3]])$cord_mean, 0.75)
  only_lesion <- sci_process_images(f$manifest, file.path(f$root, "lesion-only"),
    tasks = c("segment_lesion", "analyze_lesion", "qc"), verbose = FALSE
  )
  expect_identical(only_lesion$status, rep("complete", 3))
})

test_that("an input changed during execution is never signed as a completed checkpoint", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  testthat::local_mocked_bindings(sct_segment_sc = function(input, output_dir, ...) {
    output <- file.path(output_dir, "cord.nii.gz")
    write_sct_nifti(array(1, c(8, 8, 8)), output)
    write_sct_nifti(array(2, c(8, 8, 8)), input)
    output
  })
  result <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(result$status, "failed")
  expect_match(result$message, "changed during")
  expect_true(is.na(result$receipt))
})

test_that("an HTML shell without QC entries and images is incomplete", {
  dir <- withr::local_tempdir()
  html <- file.path(dir, "index.html")
  writeLines("<html>incomplete report</html>", html)
  expect_false(pipeline_output_valid(html, "qc", NULL))
})

test_that("an empty lesion skips analysis without inventing surrogate measurements", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  f$manifest$sc_seg <- file.path(f$root, "cord.nii.gz")
  f$manifest$lesion_seg <- file.path(f$root, "empty-lesion.nii.gz")
  write_sct_nifti(array(1, c(8, 8, 8)), f$manifest$sc_seg)
  write_sct_nifti(array(0, c(8, 8, 8)), f$manifest$lesion_seg)
  testthat::local_mocked_bindings(sct_analyze_lesion = function(...) stop("must not run"))
  result <- sci_process_images(f$manifest, f$output, tasks = "analyze_lesion", verbose = FALSE)
  expect_identical(result$status, "skipped")
  expect_match(result$message, "No lesion")
  expect_true(is.na(result$output))
})

test_that("checkpoint outputs must belong to the hashed attempt and task", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  first <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  receipt <- readRDS(first$receipt)
  original <- receipt
  receipt$output <- f$input
  saveRDS(receipt, first$receipt)
  expect_null(pipeline_read_checkpoint(first$receipt, original$key, "segment_sc", f$input))
  receipt <- original
  receipt$task <- "segment_lesion"
  saveRDS(receipt, first$receipt)
  expect_null(pipeline_read_checkpoint(first$receipt, original$key, "segment_sc", f$input))
  receipt <- original
  receipt$output <- f$input
  receipt$artifacts <- pipeline_file_identity(f$input)
  saveRDS(receipt, first$receipt)
  expect_null(pipeline_read_checkpoint(first$receipt, original$key, "segment_sc", f$input))
  receipt <- original
  receipt$inputs <- list()
  saveRDS(receipt, first$receipt)
  expect_null(pipeline_read_checkpoint(first$receipt, original$key, "segment_sc", f$input))
})

test_that("current tools are fingerprinted for every subject before cache reuse", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  manifest <- rbind(f$manifest, transform(f$manifest, pat_id = "002"))
  version <- "before"
  testthat::local_mocked_bindings(
    pipeline_tool_signature = function(...) list(version = version),
    pipeline_code_signature = function() "fixture-code"
  )
  sci_process_images(manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  reader <- pipeline_read_checkpoint
  calls <- 0L
  testthat::local_mocked_bindings(pipeline_read_checkpoint = function(...) {
    out <- reader(...)
    calls <<- calls + 1L
    if (calls == 1L) version <<- "after"
    out
  })
  result <- sci_process_images(manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(result$status, c("cached", "complete"))
})

test_that("replacement of existing model bytes during inference cannot be checkpointed", {
  f <- image_workflow_fixture()
  mock_image_workflow()
  model <- file.path(f$root, "model")
  writeLines("before", model)
  testthat::local_mocked_bindings(
    pipeline_tool_signature = function(...) list(version = "fixture", models = pipeline_file_identity(model)),
    sct_segment_sc = function(input, output_dir, ...) {
      writeLines("after", model)
      out <- file.path(output_dir, "cord.nii.gz")
      write_sct_nifti(array(1, c(8, 8, 8)), out)
      out
    }
  )
  result <- sci_process_images(f$manifest, f$output, tasks = "segment_sc", verbose = FALSE)
  expect_identical(result$status, "failed")
  expect_match(result$message, "Tool or existing model content changed")
  expect_true(is.na(result$receipt))
})

test_that("cached CSA requires every area to be finite and positive", {
  csv <- tempfile(fileext = ".csv")
  writeLines(c("MEAN(area)", "12", "-1"), csv)
  expect_false(pipeline_output_valid(csv, "morphometry", NULL))
  writeLines(c("MEAN(area)", "12", "NA"), csv)
  expect_false(pipeline_output_valid(csv, "morphometry", NULL))
})

test_that("labelling fingerprints the C2/C3 detector and native helpers", {
  root <- withr::local_tempdir()
  bin <- file.path(root, "bin")
  models <- file.path(root, "data", "c2c3_disc_models")
  dir.create(bin)
  dir.create(models, recursive = TRUE)
  exe <- file.path(bin, "sct_version")
  native <- file.path(bin, "isct_spine_detect")
  model <- file.path(models, "t2_model")
  writeLines("executable", exe)
  writeLines("native-before", native)
  writeLines("model-before", model)
  testthat::local_mocked_bindings(
    check_sct = function(...) list(available = TRUE, version = "fixture", path = exe),
    sct_find_executable = function(...) exe
  )
  before <- pipeline_tool_signature("label_vertebrae")
  writeLines("model-after", model)
  after_model <- pipeline_tool_signature("label_vertebrae")
  expect_false(identical(before, after_model))
  writeLines("native-after", native)
  expect_false(identical(after_model, pipeline_tool_signature("label_vertebrae")))
})

test_that("code identity ignores source locations but detects executable changes", {
  signature <- function(source) {
    namespace <- new.env(parent = baseenv())
    namespace$pipeline_code_signature <- pipeline_code_signature
    environment(namespace$pipeline_code_signature) <- namespace
    namespace$example <- eval(parse(text = source, keep.source = TRUE), namespace)
    namespace$pipeline_code_signature()
  }
  first <- signature("function(x) { x + 1L }")
  formatted <- signature("function(x) {\n  # same operation in a relocated source\n  x + 1L\n}")
  expect_identical(first, formatted)
  expect_false(identical(first, signature("function(x) { x + 2L }")))
})

test_that("tool identity tracks installed Python dependency metadata", {
  root <- withr::local_tempdir()
  bin <- file.path(root, "bin")
  metadata <- file.path(
    root, "python", "envs", "venv_sct", "lib", "python3.11",
    "site-packages", "example-1.dist-info", "METADATA"
  )
  dir.create(bin)
  dir.create(dirname(metadata), recursive = TRUE)
  exe <- file.path(bin, "sct_version")
  writeLines("executable", exe)
  writeLines("Version: 1", metadata)
  testthat::local_mocked_bindings(
    check_sct = function(...) list(available = TRUE, version = "fixture", path = exe),
    sct_find_executable = function(...) exe
  )
  before <- pipeline_tool_signature("segment_sc")
  writeLines("Version: 2", metadata)
  expect_false(identical(before, pipeline_tool_signature("segment_sc")))
})
