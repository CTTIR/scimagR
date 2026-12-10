test_that("registry rejects invalid dates, identities and derived values", {
  valid <- data.frame(
    pat_id = "P1", session = "s1",
    study_date = "2024-01-20", modality = "MRT"
  )
  for (bad in c("not-a-date", "2024-02-30", "2024-1-2")) {
    x <- valid
    x$study_date <- bad
    expect_error(validate_registry(x), "date")
  }
  for (bad in c("", NA, "../escape", "a/b", "a\\b", ".")) {
    x <- valid
    x$pat_id <- bad
    expect_error(validate_registry(x), "pat_id")
  }
  x <- valid
  x$artifact_grade <- 1.5
  expect_error(validate_registry(x), "artifact_grade")
  x <- valid
  x$days_post_trauma <- Inf
  expect_error(validate_registry(x), "days_post_trauma")
  x <- valid
  x$days_post_trauma <- "five"
  expect_error(validate_registry(x), "days_post_trauma")
  x <- valid
  x$trauma_date <- "2024-01-15"
  x$days_post_trauma <- 10
  expect_error(validate_registry(x), "inconsistent")
})

test_that("registry date maps must identify patients unambiguously", {
  meta <- data.frame(
    pat_id = "A", session = "s1",
    study_date = "2024-01-20", modality = "MR"
  )
  expect_error(
    create_registry(meta, c(A = "2024-01-01", A = "2024-01-10")),
    "unique"
  )
  expect_error(create_registry(meta, "2024-01-01"), "named")
  expect_error(create_registry(meta, c(A = "2024-02-30")), "date")
  expect_error(
    create_registry(meta, c(A = "2024-01-01"),
      op_dates = c(A = "2024-01-02", A = "2024-01-03")
    ),
    "unique"
  )
  reg <- create_registry(meta, c(A = NA_character_))
  expect_true(is.na(reg$days_post_trauma))
})

test_that("physical metrics reject nonfinite and negative measurements", {
  expect_error(compute_mscc(-5, 8, 8), "nonnegative")
  expect_error(compute_mscc(5, -2, 10), "nonnegative")
  expect_error(compute_mscc(5, Inf, 8), "finite")
  expect_error(compute_compression_ratio(Inf, 12), "finite")
  expect_error(compute_csa_ratio(-1, 70, 72), "nonnegative")
  expect_error(classify_phase(Inf), "finite")
  expect_equal(compute_mscc(1e308, 1e308, 1e308), 0)
  expect_equal(compute_csa_ratio(1e308, 1e308, 1e308), 1)
  expect_equal(compute_mscc(10, 8, 8), -25)
  expect_equal(compute_mscc(0, 8, 8), 100)
  expect_true(is.na(compute_compression_ratio(NA_real_, 12)))
})

test_that("evaluable filtering has an explicit missing grade policy", {
  df <- data.frame(artifact_grade = c(NA, 1, 4), modality = "MRT")
  expect_equal(nrow(filter_evaluable(df, verbose = FALSE)), 1)
  expect_equal(nrow(filter_evaluable(df,
    missing_artifact = "include",
    verbose = FALSE
  )), 2)
  expect_error(filter_evaluable(data.frame(x = 1), verbose = FALSE), "columns")
  expect_error(
    filter_evaluable(transform(df, artifact_grade = -1)),
    "artifact_grade"
  )
  expect_error(filter_evaluable(df, max_artifact = 1.5), "max_artifact")
})

test_that("QC logs preserve textual IDs and reject invalid entries", {
  csv <- withr::local_tempfile(fileext = ".csv")
  writeLines(c("pat_id,session,seg_type,quality", "12,1,sc,good"), csv)
  qc <- create_qc_log(csv)
  expect_identical(qc$pat_id, "12")
  entry <- data.frame(
    pat_id = "12", session = "1", seg_type = "sc",
    quality = "acceptable"
  )
  expect_equal(nrow(update_qc_log(qc, entry)), 2)
  entry$quality <- "excellent"
  expect_error(update_qc_log(qc, entry), "quality")
  expect_error(validate_qc_log(entry), "quality")
  entry$quality <- "good"
  entry$pat_id <- NA_character_
  expect_error(validate_qc_log(entry), "pat_id")
})

test_that("exclusion counts are finite whole counts with a valid order", {
  expect_error(log_exclusion("test", 10.8, 9), "whole")
  expect_error(log_exclusion("test", 10, 12), "n_after")
  expect_error(log_exclusion("test", -1, 0), "nonnegative")
  expect_error(log_exclusion("test", Inf, 0), "finite")
  expect_error(log_exclusion("test", c(10, 20), 0), "single")
})

test_that("batch conversion validates IDs and preserves an empty schema", {
  expect_error(convert_batch(data.frame(pat_id = "../escape", session = "s1"),
    tempdir(), tempdir(),
    verbose = FALSE
  ), "pat_id")
  out <- convert_batch(data.frame(pat_id = character(), session = character()),
    tempdir(), tempdir(),
    verbose = FALSE
  )
  expect_named(out, c("pat_id", "session", "status", "n_files"))
  local_mocked_bindings(convert_dcm2niix = function(...) character())
  out <- convert_batch(data.frame(pat_id = "A", session = "s1"),
    tempdir(), tempdir(),
    verbose = FALSE
  )
  expect_identical(out$status, "error")
})

test_that("conversion cannot return unrelated old files on no-op success", {
  din <- withr::local_tempdir()
  dout <- withr::local_tempdir()
  stale <- file.path(dout, "old.nii.gz")
  writeBin(as.raw(1:10), stale)
  local_mocked_bindings(check_dcm2niix = function(...) {
    list(available = TRUE, version = "test", path = "fake")
  })
  testthat::local_mocked_bindings(
    system2 = function(...) character(),
    .package = "base"
  )
  expect_error(convert_dcm2niix(din, dout, verbose = FALSE), "no.*NIfTI")
  expect_identical(readBin(stale, "raw", n = 10), as.raw(1:10))
})

test_that("metadata extraction rejects exit-zero without an output", {
  din <- withr::local_tempdir()
  out <- withr::local_tempfile(fileext = ".csv")
  writeLines("STALE", out)
  local_mocked_bindings(check_pydicom = function(...) {
    list(available = TRUE, version = "test", path = "fake")
  })
  testthat::local_mocked_bindings(system2 = function(...) 0L, .package = "base")
  expect_error(extract_dicom_metadata(din, out), "output")
  expect_identical(readLines(out), "STALE")
})

test_that("scaffold escapes text and anchors its configuration to its project", {
  parent <- withr::local_tempdir()
  proj <- file.path(parent, "quoted project")
  sci_create_project(proj,
    title = "A \"quoted\" study",
    author = "An \"Author\"", open = FALSE
  )
  expect_true(file.exists(file.path(proj, ".here")))
  if (requireNamespace("yaml", quietly = TRUE)) {
    expect_identical(
      yaml::read_yaml(file.path(proj, "analysis/_site.yml"))$name,
      "A \"quoted\" study"
    )
  }
  env <- new.env()
  sys.source(file.path(proj, "code/00-config.R"), envir = env)
  expect_identical(
    normalizePath(env$dir_data),
    normalizePath(file.path(proj, "data"))
  )
})

test_that("exports reject filenames that escape their output directory", {
  dir <- withr::local_tempdir()
  expect_error(save_rds(1, "../escape.rds", dir), "filename")
  expect_error(save_table(data.frame(x = 1), "../escape.xlsx", dir), "filename")
  f <- save_rds(list(x = 1), "result.rds", dir)
  expect_identical(readRDS(f), list(x = 1))
})

test_that("QC persistence rejects a stale writer and retains prior decisions", {
  file <- withr::local_tempfile(fileext = ".csv")
  old <- create_qc_log()
  entry <- data.frame(
    pat_id = "P1", session = "s1", seg_type = "sc",
    quality = "good"
  )
  current <- update_qc_log(old, entry, output_csv = file)
  before <- readLines(file)
  expect_error(update_qc_log(old, entry, output_csv = file), "changed|stale")
  expect_identical(readLines(file), before)
  expect_equal(nrow(update_qc_log(create_qc_log(file), entry, output_csv = file)), 2)
})

test_that("registry validates phases and surgery intervals when supplied", {
  x <- data.frame(
    pat_id = "P1", session = "s1", study_date = "2024-01-20",
    modality = "MRT", days_post_trauma = 5, phase = "chronic"
  )
  expect_error(validate_registry(x), "phase")
  x$phase <- "acute"
  x$days_post_op <- Inf
  expect_error(validate_registry(x), "days_post_op")
})

test_that("grouped output publication restores previous files after move failure", {
  dir <- withr::local_tempdir()
  old <- file.path(dir, c("one.txt", "two.txt"))
  new <- file.path(dir, c("staged-one.txt", "staged-two.txt"))
  for (p in old) writeLines("old", p)
  for (p in new) writeLines("new", p)
  rename <- base::file.rename
  testthat::local_mocked_bindings(file.rename = function(from, to) {
    if (identical(from, new[[2]])) FALSE else rename(from, to)
  }, .package = "base")
  expect_error(publish_data_files(new, old, overwrite = TRUE), "publish")
  expect_identical(readLines(old[1]), "old")
  expect_identical(readLines(old[2]), "old")
})

test_that("batch conversion rejects an output symlink escape", {
  skip_on_os("windows")
  root <- withr::local_tempdir()
  outside <- withr::local_tempdir()
  file.symlink(outside, file.path(root, "P1"))
  expect_error(convert_batch(data.frame(pat_id = "P1", session = "s1"),
    tempdir(), root,
    verbose = FALSE
  ), "escapes")
})
