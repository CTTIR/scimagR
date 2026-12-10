test_that("Python DICOM helpers preserve identity, source data and failure status", {
  skip_on_cran()
  py <- check_pydicom(verbose = FALSE)
  skip_if_not(py$available, "pydicom not available")
  script <- testthat::test_path("..", "python", "test_dicom_safety.py")
  fixture <- system.file("extdata", "dicom", "SCI001", "ses-01", "IM0001.dcm",
    package = "scimagR"
  )
  code <- suppressWarnings(system2(py$path,
    args = vapply(
      c(script, system.file("python", package = "scimagR"), fixture),
      shQuote, character(1)
    ), stdout = TRUE, stderr = TRUE
  ))
  expect_null(attr(code, "status"), info = paste(code, collapse = "\n"))
})
