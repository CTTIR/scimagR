test_that("image validation checks contents, geometry and empty-mask semantics", {
  d <- withr::local_tempdir()
  good <- touch(file.path(d, "good.nii.gz"))
  zero <- file.path(d, "zero.nii.gz")
  write_sct_nifti(array(0, c(5, 6, 7)), zero)
  expect_true(sct_validate_image(good, mask = TRUE))
  expect_false(sct_validate_image(zero, mask = TRUE, warn = FALSE))
  expect_true(sct_validate_image(zero, mask = TRUE, allow_empty = TRUE))
  bad <- file.path(d, "bad.nii.gz")
  file.create(bad)
  expect_false(sct_validate_image(bad, warn = FALSE))
  writeLines("not an image", bad)
  expect_false(sct_validate_image(bad, warn = FALSE))
  other <- file.path(d, "other.nii.gz")
  write_sct_nifti(array(1, c(5, 6, 8)), other)
  expect_false(sct_validate_image(other, reference = good, warn = FALSE))
  im <- RNifti::asNifti(array(1, c(5, 6, 7)))
  mat <- RNifti::xform(im)
  mat[1, 4] <- 10
  attr(mat, "code") <- 1L
  RNifti::qform(im) <- mat
  RNifti::sform(im) <- mat
  write_sct_nifti(im, other)
  expect_false(sct_validate_image(other, reference = good, warn = FALSE))
  write_sct_nifti(array(2, c(5, 6, 7)), other)
  expect_false(sct_validate_image(other, mask = TRUE, warn = FALSE))
  write_sct_nifti(array(NaN, c(5, 6, 7)), other)
  expect_false(sct_validate_image(other, warn = FALSE))
})

test_that("image validation rejects truncated voxel payloads", {
  d <- withr::local_tempdir()
  full <- file.path(d, "full.nii")
  write_sct_nifti(array(1, c(5, 6, 7)), full)
  bytes <- readBin(full, "raw", n = file.info(full)$size)
  short <- file.path(d, "short.nii")
  writeBin(bytes[seq_len(400)], short)
  expect_false(sct_validate_image(short, warn = FALSE))
  expect_false(sct_validate_image(full, reference = short, warn = FALSE))
  compressed <- file.path(d, "short.nii.gz")
  con <- gzfile(compressed, "wb")
  writeBin(bytes[seq_len(400)], con)
  close(con)
  expect_false(sct_validate_image(compressed, warn = FALSE))
})

test_that("physical geometry requires millimetres and explicit legacy assumptions", {
  d <- withr::local_tempdir()
  reference <- touch(file.path(d, "mm.nii.gz"))
  other <- file.path(d, "other.nii.gz")
  withr::local_options(scimagR.unknown_spatial_units = "reject")
  for (units in c("m", "um")) {
    write_sct_nifti(array(1, c(5, 6, 7)), other, units = units)
    expect_false(sct_validate_image(other, reference, warn = FALSE))
    expect_false(sct_validate_image(other, warn = FALSE))
  }
  write_sct_nifti(array(1, c(5, 6, 7)), other, units = "unknown")
  expect_false(sct_validate_image(other, warn = FALSE))
  withr::local_options(scimagR.unknown_spatial_units = "assume_mm")
  expect_true(sct_validate_image(other, reference, warn = FALSE))
  write_sct_nifti(array(1, c(5, 6, 7)), other, units = "m")
  expect_false(sct_validate_image(other, warn = FALSE))
})

test_that("SCT discovery rejects directories and non-executable files", {
  skip_on_os("windows")
  d <- withr::local_tempdir()
  dir.create(file.path(d, "bin"))
  p <- file.path(d, "bin", "sct_fake")
  file.create(p)
  Sys.chmod(p, "644")
  withr::local_envvar(SCT_DIR = d, PATH = "")
  expect_identical(sct_find_executable("sct_fake"), "")
  unlink(p)
  dir.create(p)
  expect_identical(sct_find_executable("sct_fake"), "")
})

test_that("version probes respect executable status and tool-specific version exits", {
  local_mocked_bindings(sct_find_executable = function(cmd) "version-stub")
  testthat::local_mocked_bindings(system2 = function(...) {
    structure("7.4", status = 1L)
  }, .package = "base")
  expect_false(check_sct(FALSE)$available)
  testthat::local_mocked_bindings(
    system2 = function(...) "git-HEAD-1234567",
    .package = "base"
  )
  expect_true(check_sct(FALSE)$available)
  testthat::local_mocked_bindings(
    Sys.which = function(...) "version-stub",
    .package = "base"
  )
  testthat::local_mocked_bindings(system2 = function(...) {
    structure("Chris Rorden's dcm2niiX version v1.0.20260724", status = 3L)
  }, .package = "base")
  expect_true(check_dcm2niix(FALSE)$available)
  testthat::local_mocked_bindings(system2 = function(...) {
    structure("3.0.1", status = 1L)
  }, .package = "base")
  expect_false(check_pydicom(verbose = FALSE)$available)
})

test_that("segmentation never overwrites an input or accepts invalid caches", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  rec <- local_fake_sct()
  expect_error(sct_segment_sc(input, output = input), "input")
  expect_error(sct_segment_lesion(input, output = input), "input")
  out <- file.path(d, "input_seg.nii.gz")
  file.create(out)
  expect_warning(res <- sct_segment_sc(input, verbose = FALSE), "invalid|Invalid")
  expect_true(is.na(res))
  expect_length(rec$calls, 0)
  expect_equal(file.info(out)$size, 0)
})

test_that("a failed overwrite preserves previous outputs", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  out <- touch(file.path(d, "input_seg.nii.gz"))
  before <- unname(tools::md5sum(c(input, out)))
  local_mocked_bindings(sct_run = function(cmd, args, ...) {
    writeLines("partial", arg_value(args, "-o"))
    list(exit_code = 9L)
  })
  expect_true(is.na(sct_segment_sc(input, overwrite = TRUE, verbose = FALSE)))
  expect_identical(unname(tools::md5sum(c(input, out))), before)
})

test_that("path aliases cannot overwrite raw images", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  alias <- file.path(d, "not-created", "..", "input.nii.gz")
  local_fake_sct()
  expect_error(sct_segment_sc(input, output = alias, overwrite = TRUE), "input")
})

test_that("multi-file publication rolls back a partially failed promotion", {
  d <- withr::local_tempdir()
  from <- touch(file.path(d, c("new-a.nii.gz", "new-b.nii.gz")))
  to <- touch(file.path(d, c("old-a.nii.gz", "old-b.nii.gz")))
  write_sct_nifti(array(0.5, c(5, 6, 7)), to[[1]])
  original <- unname(tools::md5sum(to))
  n <- 0L
  local_mocked_bindings(copy_sct_output = function(from, to, what) {
    n <<- n + 1L
    if (n == 2L) {
      return(FALSE)
    }
    file.copy(from, to, overwrite = TRUE)
  })
  expect_false(sct_publish_files(from, to))
  expect_equal(unname(tools::md5sum(to)), original)
})

test_that("failed rollback retains recovery copies and destination mapping", {
  d <- withr::local_tempdir()
  from <- touch(file.path(d, c("new-a.nii.gz", "new-b.nii.gz")))
  to <- touch(file.path(d, c("old-a.nii.gz", "old-b.nii.gz")))
  env <- new.env(parent = environment(sct_publish_files))
  publish <- sct_publish_files
  environment(publish) <- env
  backup <- file.path(d, "backup")
  env$sct_temp_dir <- function(...) {
    dir.create(backup)
    backup
  }
  rollback_copies <- 0L
  env$file.copy <- function(from, to, ...) {
    if (all(normalizePath(dirname(from), winslash = "/", mustWork = TRUE) ==
      normalizePath(backup, winslash = "/", mustWork = TRUE))) {
      rollback_copies <<- rollback_copies + length(from)
      return(rep(FALSE, length(from)))
    }
    file.copy(from, to, ...)
  }
  n <- 0L
  env$copy_sct_output <- function(from, to, what) {
    n <<- n + 1L
    if (n == 2L) {
      return(FALSE)
    }
    file.copy(from, to, overwrite = TRUE)
  }
  expect_warning(expect_false(publish(from, to)), "recover|backup")
  expect_identical(rollback_copies, 2L)
  expect_true(all(file.exists(file.path(backup, c("1", "2", "destinations.csv")))))
})

test_that("hard interruption restores the whole cached SCI pair before reuse", {
  skip_on_os("windows")
  for (scenario in c("runtime-cleanup", "external-edit")) {
    d <- withr::local_tempdir()
    withr::local_envvar(R_TESTS = "")
    input <- touch(file.path(d, "image.nii.gz"))
    to <- touch(file.path(d, c("image_lesion_seg.nii.gz", "image_sc_seg.nii.gz")))
    from <- file.path(d, c("new-lesion.nii.gz", "new-cord.nii.gz"))
    write_sct_nifti(array(0.25, c(5, 6, 7)), to[[1]])
    write_sct_nifti(array(0.5, c(5, 6, 7)), from[[1]])
    write_sct_nifti(array(0.75, c(5, 6, 7)), from[[2]])
    original <- unname(tools::md5sum(to))
    ready <- file.path(d, "ready")
    runtime <- file.path(d, "runtime")
    dir.create(runtime)
    script <- file.path(d, "interrupt.R")
    quote_r <- function(x) paste(capture.output(dput(x)), collapse = "\n")
    project <- normalizePath(test_path("..", ".."))
    load_command <- if (file.exists(file.path(project, "R", "sct-utils.R"))) {
      sprintf("pkgload::load_all(%s, quiet=TRUE)", quote_r(project))
    } else {
      "library(scimagR)"
    }
    writeLines(c(
      sprintf(".libPaths(%s)", quote_r(.libPaths())),
      load_command,
      sprintf(
        "from <- %s; to <- %s; ready <- %s",
        quote_r(from), quote_r(to), quote_r(ready)
      ),
      "f <- scimagR:::sct_publish_files; env <- new.env(parent=environment(f)); environment(f) <- env",
      "n <- 0L",
      "env$copy_sct_output <- function(from,to,what) { ok <- file.copy(from,to,overwrite=TRUE); n <<- n+1L; if(n==1L) { writeLines(c(as.character(Sys.getpid()),scimagR:::sct_transaction_pointer(scimagR:::sct_transaction_marker(to))),ready); Sys.sleep(30) }; ok }",
      "f(from,to)"
    ), script)
    system2(real_rscript(), shQuote(script),
      wait = FALSE,
      env = paste0("TMPDIR=", shQuote(runtime)),
      stdout = file.path(d, "stdout"), stderr = file.path(d, "stderr")
    )
    deadline <- Sys.time() + 20
    while (!file.exists(ready) && Sys.time() < deadline) Sys.sleep(0.05)
    expect_true(file.exists(ready))
    if (!file.exists(ready)) {
      return(invisible(NULL))
    }
    state <- readLines(ready)
    pid <- as.integer(state[[1L]])
    backup <- state[[2L]]
    expect_true(tools::pskill(pid, signal = 9L))
    Sys.sleep(0.2)
    expect_false(identical(unname(tools::md5sum(to)), original))
    if (scenario == "external-edit") {
      write_sct_nifti(array(0.125, c(5, 6, 7)), to[[2L]])
      edited <- unname(tools::md5sum(to))
      expect_warning(result <- sct_segment_lesion(input, verbose = FALSE), "changed|modified")
      expect_true(is.na(result))
      expect_equal(unname(tools::md5sum(to)), edited)
      expect_true(dir.exists(backup))
      next
    }
    unlink(runtime, recursive = TRUE)
    expect_true(dir.exists(backup))
    expect_equal(sct_segment_lesion(input, verbose = FALSE), to[[1]])
    expect_equal(unname(tools::md5sum(to)), original)
    expect_false(dir.exists(backup))
  }
})

test_that("owner inspection leaves a live process running and recognizes its exit", {
  d <- withr::local_tempdir()
  script <- file.path(d, "inspect-owner.R")
  result <- file.path(d, "owner.rds")
  args <- file.path(d, "args.rds")
  saveRDS(list(
    libs = .libPaths(), project = normalizePath(test_path("..", "..")),
    result = result
  ), args)
  writeLines(c(
    "args <- readRDS(commandArgs(TRUE)[1L])",
    ".libPaths(args$libs)",
    'if (file.exists(file.path(args$project, "R", "sct-utils.R"))) {',
    "  pkgload::load_all(args$project, quiet = TRUE)",
    "} else { library(scimagR) }",
    'owner <- list(hostname = unname(Sys.info()[["nodename"]]), pid = Sys.getpid())',
    "stopifnot(scimagR:::sct_transaction_alive(owner))",
    "saveRDS(owner, args$result)"
  ), script)
  withr::local_envvar(R_TESTS = "")
  log <- file.path(d, "inspect.log")
  status <- system2(real_rscript(), c("--vanilla", shQuote(script), shQuote(args)),
    stdout = log, stderr = log
  )
  expect_equal(status, 0L, info = paste(readLines(log), collapse = "\n"))
  expect_true(file.exists(result))
  if (file.exists(result)) expect_false(sct_transaction_alive(readRDS(result)))
})

test_that("live publication cannot be recovered or read as a cache", {
  d <- withr::local_tempdir()
  from <- touch(file.path(d, c("from-a.nii.gz", "from-b.nii.gz")))
  to <- touch(file.path(d, c("to-a.nii.gz", "to-b.nii.gz")))
  local_mocked_bindings(copy_sct_output = function(from, target, what) {
    expect_warning(expect_false(sct_recover_outputs(to)), "live|unverifiable")
    file.copy(from, target, overwrite = TRUE)
  })
  expect_true(sct_publish_files(from, to))
  expect_false(any(dir.exists(vapply(to, sct_transaction_marker, character(1)))))
})

test_that("incomplete or corrupt transaction metadata prevents cached reuse", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "image.nii.gz"))
  output <- touch(file.path(d, "image_seg.nii.gz"))
  marker <- sct_transaction_marker(output)
  dir.create(marker)
  expect_warning(result <- sct_segment_sc(input, verbose = FALSE), "marker")
  expect_true(is.na(result))
  jsonlite::write_json(list(backup = d), file.path(marker, "transaction.json"), auto_unbox = TRUE)
  jsonlite::write_json(list(schema = 1L), file.path(d, "transaction.json"), auto_unbox = TRUE)
  expect_warning(result <- sct_segment_sc(input, verbose = FALSE), "Invalid.*transaction")
  expect_true(is.na(result))
})

test_that("requested QC is generated for validated cached masks", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "image.nii.gz"))
  touch(file.path(d, c("image_seg.nii.gz", "image_lesion_seg.nii.gz", "image_sc_seg.nii.gz")))
  rec <- local_fake_sct()
  cord_qc <- file.path(d, "qc-cord")
  lesion_qc <- file.path(d, "qc-lesion")
  expect_true(file.exists(sct_segment_sc(input, qc_dir = cord_qc, verbose = FALSE)))
  expect_true(file.exists(sct_segment_lesion(input, qc_dir = lesion_qc, verbose = FALSE)))
  expect_true(sct_qc_valid(cord_qc))
  expect_true(sct_qc_valid(lesion_qc))
  expect_equal(vapply(rec$calls, `[[`, character(1), "cmd"), rep("sct_qc", 2))
})

test_that("empty-lesion spreadsheets remain valid negative results", {
  d <- withr::local_tempdir()
  sc <- touch(file.path(d, "cord.nii.gz"))
  lesion <- file.path(d, "lesion.nii.gz")
  write_sct_nifti(array(0, c(5, 6, 7)), lesion)
  local_mocked_bindings(sct_run = function(cmd, args, ...) {
    path <- file.path(arg_value(args, "-ofolder"), "lesion_analysis.xlsx")
    writexl::write_xlsx(list(measures = data.frame(
      `volume [mm3]` = numeric(),
      check.names = FALSE
    )), path)
    list(exit_code = 0L)
  })
  expect_true(file.exists(sct_analyze_lesion(lesion, sc, verbose = FALSE)))
})

test_that("SCI completion requires both masks and retains their sidecars", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  local_mocked_bindings(sct_run = function(cmd, args, ...) {
    touch(sct_outputs(cmd, args)[[1]])
    list(exit_code = 0L)
  })
  expect_warning(res <- sct_segment_lesion(input, verbose = FALSE), "did not write")
  expect_true(is.na(res))
  expect_false(file.exists(file.path(d, "input_lesion_seg.nii.gz")))
  local_fake_sct()
  res <- sct_segment_lesion(input, verbose = FALSE)
  expect_true(all(file.exists(file.path(
    d,
    c("input_lesion_seg.json", "input_sc_seg.json")
  ))))
})

test_that("deepseg receives byte-preserving gzip staging for uncompressed inputs", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii"))
  bytes <- readBin(input, "raw", n = file.info(input)$size)
  before <- tools::md5sum(input)
  seen <- character()
  local_mocked_bindings(
    sct_major_version = function() 7L,
    sct_run = function(cmd, args, ...) {
      staged <- arg_value(args, "-i")
      seen <<- c(seen, staged)
      expect_true(grepl("\\.nii\\.gz$", staged))
      expect_false(identical(staged, input))
      con <- gzfile(staged, "rb")
      expect_equal(readBin(con, "raw", n = length(bytes) + 1L), bytes)
      close(con)
      touch(sct_outputs(cmd, args))
      list(exit_code = 0L)
    }
  )
  expect_equal(basename(sct_segment_sc(input, verbose = FALSE)), "input_seg.nii.gz")
  expect_equal(
    basename(sct_segment_lesion(input, verbose = FALSE)),
    "input_lesion_seg.nii.gz"
  )
  expect_equal(tools::md5sum(input), before)
  expect_false(any(file.exists(seen)))
})

test_that("read-only lesion inputs are staged writable without changing sources", {
  skip_on_os("windows")
  d <- withr::local_tempdir()
  paths <- touch(file.path(d, c("lesion.nii.gz", "cord.nii.gz")))
  Sys.chmod(paths, "0444")
  original <- unname(tools::md5sum(paths))
  local_mocked_bindings(sct_run = function(cmd, args, ...) {
    staged <- c(arg_value(args, "-m"), arg_value(args, "-s"))
    expect_true(all(file.access(staged, mode = 2L) == 0L))
    expect_false(any(staged %in% paths))
    expect_equal(unname(tools::md5sum(staged)), original)
    touch(sct_outputs(cmd, args))
    list(exit_code = 0L)
  })
  expect_true(file.exists(sct_analyze_lesion(paths[[1]], paths[[2]], verbose = FALSE)))
  expect_equal(unname(tools::md5sum(paths)), original)
  expect_true(all(file.access(paths, mode = 2L) != 0L))
})

test_that("lesion spreadsheets require SCT measures and finite volumes", {
  d <- withr::local_tempdir()
  path <- file.path(d, "analysis.xlsx")
  write_measures <- function(volume, sheet = "measures") {
    data <- data.frame(`volume [mm3]` = volume, check.names = FALSE)
    writexl::write_xlsx(stats::setNames(list(data), sheet), path)
  }
  write_measures(c(0, 1))
  expect_true(sct_valid_lesion_table(path))
  write_measures(numeric())
  expect_false(sct_valid_lesion_table(path))
  expect_true(sct_valid_lesion_table(path, allow_empty = TRUE))
  write_measures(-1)
  expect_false(sct_valid_lesion_table(path))
  write_measures("unknown")
  expect_false(sct_valid_lesion_table(path))
  write_measures(1, "unrelated")
  expect_false(sct_valid_lesion_table(path))
})

test_that("new masks cannot retain obsolete or malformed model sidecars", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  output <- touch(file.path(d, "input_seg.nii.gz"))
  sidecar <- file.path(d, "input_seg.json")
  writeLines('{"obsolete":true}', sidecar)
  local_mocked_bindings(sct_run = function(cmd, args, ...) {
    touch(arg_value(args, "-o"))
    list(exit_code = 0L)
  })
  expect_true(file.exists(sct_segment_sc(input, overwrite = TRUE, verbose = FALSE)))
  expect_false(file.exists(sidecar))
  local_mocked_bindings(sct_run = function(cmd, args, ...) {
    staged <- arg_value(args, "-o")
    touch(staged)
    writeLines("broken json", paste0(nii_stem(staged), ".json"))
    list(exit_code = 0L)
  })
  previous <- tools::md5sum(output)
  expect_warning(
    result <- sct_segment_sc(input, overwrite = TRUE, verbose = FALSE),
    "sidecar"
  )
  expect_true(is.na(result))
  expect_equal(tools::md5sum(output), previous)
})

test_that("morphometry validates vertebral requests and supports whole-cord mode", {
  d <- withr::local_tempdir()
  sc <- touch(file.path(d, "cord.nii.gz"))
  rec <- local_fake_sct()
  expect_true(file.exists(sct_process_segmentation(sc, verbose = FALSE)))
  expect_false("-vertfile" %in% rec$calls[[1]]$args)
  for (bad in list(0, -1, Inf, "", "2; rm", "7:2", "2,,3", "2:1000")) {
    expect_error(format_vert_levels(bad), class = "scimagR_error_input")
  }
  expect_error(sct_process_segmentation(sc, vert = 2:3), "labels")
})

test_that("labelling exposes validated manual initialization controls", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  sc <- touch(file.path(d, "cord.nii.gz"))
  discs <- touch(file.path(d, "discs.nii.gz"))
  rec <- local_fake_sct()
  expect_true(file.exists(sct_label_vertebrae(input, sc,
    discfile = discs,
    verbose = FALSE
  )))
  expect_equal(arg_value(rec$calls[[1]]$args, "-discfile"), discs)
  expect_error(sct_label_vertebrae(input, sc, contrast = "ct"), "contrast")
  expect_error(
    sct_label_vertebrae(input, sc, initcenter = 3, discfile = discs),
    "one|exclusive"
  )
})

test_that("QC exit zero requires a newly generated report", {
  d <- withr::local_tempdir()
  input <- touch(file.path(d, "input.nii.gz"))
  sc <- touch(file.path(d, "cord.nii.gz"))
  qc <- file.path(d, "qc")
  fake_sct_qc(qc)
  original <- tools::md5sum(file.path(qc, "index.html"))
  local_fake_sct(write = FALSE)
  expect_warning(
    code <- sct_generate_qc(input, sc, qc, verbose = FALSE),
    "report|write"
  )
  expect_true(code != 0L)
  expect_equal(tools::md5sum(file.path(qc, "index.html")), original)
})

test_that("command receipts preserve raw argv and measured outcomes", {
  d <- withr::local_tempdir()
  log <- file.path(d, "commands.jsonl")
  withr::local_options(scimagR.command_log = log)
  withr::local_envvar(R_TESTS = "")
  local_mocked_bindings(sct_find_executable = function(cmd) real_rscript())
  args <- c("-e", "cat(commandArgs(TRUE))", "a space ' quote")
  sct_run("sct_version", args, verbose = FALSE)
  expect_true(file.exists(log))
  if (file.exists(log)) {
    receipt <- jsonlite::fromJSON(readLines(log))
    expect_equal(receipt$args, args)
    expect_identical(receipt$exit_code, 0L)
    expect_true(receipt$duration_seconds >= 0)
    expect_equal(receipt$stdout, "a space ' quote")
  }
})

test_that("command failures report stdout diagnostics when stderr is empty", {
  withr::local_envvar(R_TESTS = "")
  local_mocked_bindings(sct_find_executable = function(cmd) real_rscript())
  expect_warning(sct_run("sct_fake", c("-e", "cat('No lesion found'); quit(status=1)"),
    verbose = FALSE
  ), "No lesion found")
})
