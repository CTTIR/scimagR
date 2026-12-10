# Tests for pipeline orchestration (pipeline-run.R)

make_project <- function(envir = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = envir)
  proj <- file.path(dir, "proj")
  dir.create(file.path(proj, "code"), recursive = TRUE)
  writeLines("# config", file.path(proj, "code", "00-config.R"))
  proj
}

test_that("sci_run_pipeline errors when project dir is missing", {
  expect_error(
    sci_run_pipeline(file.path(tempdir(), "no-proj-xyz")),
    "Project directory not found"
  )
})

test_that("sci_run_pipeline errors when config file is absent", {
  dir <- withr::local_tempdir()
  proj <- file.path(dir, "proj")
  dir.create(proj)
  expect_error(sci_run_pipeline(proj), "Config file not found")
})

test_that("sci_run_pipeline reports steps as pending, never complete", {
  proj <- make_project()
  res <- sci_run_pipeline(proj, steps = c(1, 3, 4), verbose = FALSE)
  expect_equal(nrow(res), 3)
  expect_true(all(res$status == "pending"))
  expect_false(any(res$status == "complete"))
  expect_equal(res$message, c(
    "run extract_dicom_metadata()",
    "run convert_batch()",
    "run sct_segment_sc()"
  ))
  expect_named(res, c("step", "name", "status", "message"))
})

test_that("sci_run_pipeline skips step 2 when anonymize is FALSE", {
  proj <- make_project()
  res <- sci_run_pipeline(proj, steps = 2, verbose = FALSE)
  expect_equal(res$status, "skipped")
  expect_equal(res$message, "anonymize = FALSE")
})

test_that("sci_run_pipeline runs step 2 when anonymize is TRUE", {
  proj <- make_project()
  res <- sci_run_pipeline(proj, steps = 2, anonymize = TRUE, verbose = FALSE)
  expect_equal(res$status, "pending")
  expect_equal(res$message, "run anonymize_dicom()")
})

test_that("sci_run_pipeline warns on and skips invalid step numbers", {
  proj <- make_project()
  res <- NULL
  warns <- character()
  withCallingHandlers(
    res <- sci_run_pipeline(proj, steps = c(0, 9), verbose = FALSE),
    warning = function(w) {
      warns <<- c(warns, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_true(any(grepl("invalid step", warns)))
  expect_equal(nrow(res), 0)
})

test_that("sci_run_pipeline emits a QC pause after step 5 when verbose", {
  proj <- make_project()
  expect_message(
    sci_run_pipeline(proj, steps = 5, verbose = TRUE),
    "QC PAUSE"
  )
})

test_that("sci_pipeline_status returns an empty tibble before any processing", {
  proj <- make_project()
  res <- sci_pipeline_status(proj)
  expect_equal(nrow(res), 0)
  expect_named(res, c(
    "pat_id", "session", "converted", "sc_seg",
    "lesion_seg", "vert_labels", "qc_done",
    "params_extracted"
  ))
})

test_that("sci_pipeline_status errors when the project dir is missing", {
  expect_error(
    sci_pipeline_status(file.path(tempdir(), "no-proj-xyz")),
    "Project directory not found"
  )
})

test_that("sci_pipeline_status detects per-session processing artefacts", {
  proj <- make_project()
  ses <- file.path(proj, "data", "nifti", "SCI001", "ses-01")
  dir.create(ses, recursive = TRUE)
  for (name in c("img.nii.gz", "img_seg.nii.gz", "img_lesion_seg.nii.gz", "img_labels-disc.nii.gz")) {
    write_sct_nifti(array(1, c(4, 4, 4)), file.path(ses, name))
  }
  writeLines(c("VertLevel,MEAN(area)", "2,64"), file.path(ses, "img_csa.csv"))
  write_pipeline_qc(file.path(ses, "qc"))

  res <- sci_pipeline_status(proj)
  expect_equal(nrow(res), 1)
  expect_true(res$converted)
  expect_true(res$sc_seg)
  expect_true(res$lesion_seg)
  expect_true(res$vert_labels)
  expect_true(res$qc_done)
  expect_true(res$params_extracted)
})

test_that("sci_pipeline_status recognises the file names SCT writes", {
  proj <- make_project()
  ses <- file.path(proj, "data", "nifti", "SCI002", "ses-01")
  dir.create(ses, recursive = TRUE)
  for (name in c("t2.nii.gz", "t2_lesion_seg.nii.gz", "t2_seg_labeled.nii.gz")) {
    write_sct_nifti(array(1, c(4, 4, 4)), file.path(ses, name))
  }
  writexl::write_xlsx(
    list(measures = data.frame("volume [mm3]" = 4, check.names = FALSE)),
    file.path(ses, "t2_lesion_seg_analysis.xlsx")
  )

  res <- sci_pipeline_status(proj)
  expect_true(res$converted)
  # a lesion mask alone is not a spinal cord segmentation
  expect_false(res$sc_seg)
  expect_true(res$lesion_seg)
  expect_true(res$vert_labels)
  expect_true(res$params_extracted)
  expect_false(res$qc_done)
})

test_that("sci_pipeline_status counts the SCIsegV2 cord mask as sc_seg", {
  proj <- make_project()
  ses <- file.path(proj, "data", "nifti", "SCI003", "ses-01")
  dir.create(ses, recursive = TRUE)
  for (name in c("t2.nii.gz", "t2_sc_seg.nii.gz")) {
    write_sct_nifti(array(1, c(4, 4, 4)), file.path(ses, name))
  }
  res <- sci_pipeline_status(proj)
  expect_true(res$sc_seg)
  expect_false(res$lesion_seg)
  expect_false(res$vert_labels)
  expect_false(res$params_extracted)
})

test_that("sci_pipeline_status keeps its columns when no session exists", {
  proj <- make_project()
  dir.create(file.path(proj, "data", "nifti", "SCI001"), recursive = TRUE)
  res <- sci_pipeline_status(proj)
  expect_equal(nrow(res), 0)
  expect_named(res, c(
    "pat_id", "session", "converted", "sc_seg",
    "lesion_seg", "vert_labels", "qc_done",
    "params_extracted"
  ))
})

test_that("sci_run_pipeline never runs a step or touches the project", {
  proj <- make_project()
  before <- list.files(proj, recursive = TRUE, all.files = TRUE)
  res <- sci_run_pipeline(proj, verbose = FALSE)
  expect_equal(res$step, 1:8)
  expect_setequal(unique(res$status), c("pending", "skipped"))
  expect_equal(list.files(proj, recursive = TRUE, all.files = TRUE), before)
})

test_that("planner skips nonfinite and fractional steps without coercion", {
  proj <- make_project()
  for (step in c(1.5, NA_real_, Inf)) {
    expect_warning(
      result <- sci_run_pipeline(proj, steps = step, verbose = FALSE),
      "invalid step"
    )
    expect_equal(nrow(result), 0L)
  }
  expect_error(sci_run_pipeline(proj, steps = "4"), "numeric")
})

test_that("status does not promote placeholders or unrelated files", {
  proj <- make_project()
  ses <- file.path(proj, "data", "nifti", "SCI001", "ses-01")
  dir.create(ses, recursive = TRUE)
  file.create(file.path(ses, c("bad.nii.gz", "bad_seg.nii.gz", "unrelated.csv")))
  dir.create(file.path(ses, "qc"))
  res <- sci_pipeline_status(proj)
  expect_false(res$converted)
  expect_false(res$sc_seg)
  expect_false(res$qc_done)
  expect_false(res$params_extracted)
})
