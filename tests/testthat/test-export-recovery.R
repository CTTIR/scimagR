test_that("hard interruption leaves recoverable publication state", {
  skip_on_os("windows")
  for (interrupt_after in c("backup", "first-output", "commit", "changed-output")) {
    d <- normalizePath(withr::local_tempdir(), winslash = "/", mustWork = TRUE)
    old <- file.path(d, c("one.txt", "two.txt"))
    staged <- file.path(d, c("staged-one.txt", "staged-two.txt"))
    retry <- file.path(d, c("retry-one.txt", "retry-two.txt"))
    for (p in old) writeLines("old", p)
    for (p in c(staged, retry)) writeLines("new", p)
    job <- parallel::mcparallel(
      {
        env <- new.env(parent = environment(publish_data_files))
        fn <- publish_data_files
        environment(fn) <- env
        env$file.rename <- function(from, to) {
          ok <- base::file.rename(from, to)
          selected <- if (interrupt_after == "backup") {
            identical(from, old[[1L]])
          } else {
            interrupt_after %in% c("first-output", "changed-output") && identical(from, staged[[1L]])
          }
          if (all(ok) && selected) tools::pskill(Sys.getpid(), signal = 9L)
          ok
        }
        env$data_write_journal <- function(state, path) {
          data_write_journal(state, path)
          if (interrupt_after == "commit" && state$status == "committed") {
            tools::pskill(Sys.getpid(), signal = 9L)
          }
        }
        fn(staged, old, overwrite = TRUE)
      },
      silent = TRUE
    )
    suppressWarnings(parallel::mccollect(job))
    journals <- list.files(d, pattern = "^\\.scimagr-transaction-.*\\.json$", all.files = TRUE)
    expect_length(journals, 1L)
    if (interrupt_after == "changed-output") {
      writeLines("later user edit", old[[1L]])
      expect_error(publish_data_files(retry, old, overwrite = TRUE), "changed.*retained")
      expect_identical(readLines(old[[1L]]), "later user edit")
      expect_true(file.exists(file.path(d, journals)))
      next
    }
    # Recovery precedes conflict detection and restores the entire old generation.
    expect_error(publish_data_files(retry, old, overwrite = FALSE), "already exists")
    expect_true(all(file.exists(old)))
    expected <- if (interrupt_after == "commit") "new" else "old"
    if (all(file.exists(old))) expect_equal(lapply(old, readLines), list(expected, expected))
    expect_length(list.files(d, pattern = "^\\.scimagr-transaction-", all.files = TRUE), 0L)
  }
})

test_that("failed restoration retains its journal and recoverable old bytes", {
  d <- withr::local_tempdir()
  old <- file.path(d, c("one.txt", "two.txt"))
  staged <- file.path(d, c("staged-one.txt", "staged-two.txt"))
  for (p in old) writeLines("old", p)
  for (p in staged) writeLines("new", p)
  fail <- function() {
    rename <- base::file.rename
    testthat::local_mocked_bindings(file.rename = function(from, to) {
      if (identical(from, staged[[2L]]) || grepl("\\.backup-[0-9]+$", from)) {
        FALSE
      } else {
        rename(from, to)
      }
    }, .package = "base")
    expect_warning(expect_error(
      publish_data_files(staged, old, overwrite = TRUE),
      "publish"
    ), "recovery journal retained")
  }
  fail()
  expect_length(list.files(d,
    pattern = "^\\.scimagr-transaction-.*\\.json$",
    all.files = TRUE
  ), 1L)
  backups <- list.files(d, pattern = "\\.backup-[0-9]+$", all.files = TRUE, full.names = TRUE)
  expect_equal(lapply(backups, readLines), list("old", "old"))
  recover_data_transactions(d)
  expect_equal(lapply(old, readLines), list("old", "old"))
})

test_that("unrecognised recovery state fails closed without changing files", {
  d <- withr::local_tempdir()
  journal <- file.path(d, ".scimagr-transaction-test.json")
  writeLines("broken", journal)
  target <- file.path(d, "output.txt")
  staged <- file.path(d, "new.txt")
  writeLines("old", target)
  writeLines("new", staged)
  expect_error(publish_data_files(staged, target, overwrite = TRUE), "Invalid recovery journal")
  expect_identical(readLines(target), "old")
  expect_true(file.exists(journal))
})

test_that("legacy conversion locks are preserved for explicit owner inspection", {
  din <- withr::local_tempdir()
  dout <- withr::local_tempdir()
  lock <- file.path(dout, ".scimagr-conversion.lock")
  dir.create(lock)
  local_mocked_bindings(check_dcm2niix = function(...) {
    list(available = TRUE, version = "test", path = "fake")
  })
  expect_error(convert_dcm2niix(din, dout, verbose = FALSE), "owner inspection")
  expect_true(dir.exists(lock))
})

test_that("conversion lock ownership expires on process termination", {
  skip_on_os("windows")
  din <- withr::local_tempdir()
  dout <- withr::local_tempdir()
  local_mocked_bindings(check_dcm2niix = function(...) {
    list(available = TRUE, version = "test", path = "fake")
  })
  job <- parallel::mcparallel(
    {
      env <- new.env(parent = environment(convert_dcm2niix))
      fn <- convert_dcm2niix
      environment(fn) <- env
      env$system2 <- function(...) tools::pskill(Sys.getpid(), signal = 9L)
      fn(din, dout, verbose = FALSE)
    },
    silent = TRUE
  )
  suppressWarnings(parallel::mccollect(job))
  testthat::local_mocked_bindings(system2 = fake_conversion_output, .package = "base")
  expect_length(convert_dcm2niix(din, dout, verbose = FALSE), 1L)
})
