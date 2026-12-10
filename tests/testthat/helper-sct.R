# Helpers for the SCT wrapper tests. SCT itself is never called: `sct_run()`
# is replaced by a stub that records its arguments and creates the files the
# real SCT command would write (see the SCT sources of versions 6.4 and 7.3).

# Value following a flag in an argument vector.
real_rscript <- function() {
  exe <- if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript"
  normalizePath(file.path(R.home("bin"), exe), winslash = "/", mustWork = FALSE)
}

arg_value <- function(args, flag) {
  i <- match(flag, args)
  if (is.na(i)) NA_character_ else args[[i + 1L]]
}

# Files written by the SCT commands the package wraps, for the given args.
sct_outputs <- function(cmd, args) {
  stem <- function(x) sub("\\.nii(\\.gz)?$", "", x)
  ext <- function(x) regmatches(x, regexpr("\\.nii(\\.gz)?$", x))
  switch(cmd,
    sct_deepseg = {
      o <- arg_value(args, "-o")
      if (any(args %in% c("lesion_sci_t2", "seg_sc_lesion_t2w_sci"))) {
        paste0(stem(o), c("_lesion_seg", "_sc_seg"), ext(o))
      } else {
        o
      }
    },
    sct_label_vertebrae = {
      s <- arg_value(args, "-s")
      file.path(
        arg_value(args, "-ofolder"),
        paste0(stem(basename(s)), c("_labeled", "_labeled_discs"), ext(s))
      )
    },
    sct_analyze_lesion = {
      m <- arg_value(args, "-m")
      file.path(
        arg_value(args, "-ofolder"),
        paste0(stem(basename(m)), "_analysis.xlsx")
      )
    },
    sct_process_segmentation = arg_value(args, "-o"),
    character()
  )
}

# Replace sct_run() (and the SCT version lookup) for the calling test.
# Returns an environment whose `calls` holds list(cmd, args) per call.
local_fake_sct <- function(exit_code = 0L, write = TRUE, major = 7L,
                           env = parent.frame()) {
  rec <- new.env()
  rec$calls <- list()
  testthat::local_mocked_bindings(
    sct_run = function(cmd, args = character(), ...) {
      rec$calls[[length(rec$calls) + 1L]] <- list(cmd = cmd, args = args)
      if (exit_code == 0L && write) {
        for (f in sct_outputs(cmd, args)) {
          touch(f)
          if (grepl("\\.nii(\\.gz)?$", f)) {
            writeLines(
              '{"GeneratedBy":[{"Name":"spinalcordtoolbox"}]}',
              paste0(sub("\\.nii(\\.gz)?$", "", f), ".json")
            )
          }
        }
        qc <- arg_value(args, "-qc")
        if (!is.na(qc)) {
          fake_sct_qc(qc)
        }
      }
      list(
        exit_code = exit_code, stdout = character(), stderr = character(),
        cmd = cmd
      )
    },
    sct_major_version = function() major,
    .env = env
  )
  rec
}

# Create readable synthetic artifacts and return their paths.
write_sct_nifti <- function(image, path, units = "mm") {
  image <- RNifti::asNifti(image)
  RNifti::pixunits(image) <- units
  RNifti::writeNifti(image, path)
}

touch <- function(...) {
  paths <- c(...)
  for (p in paths) {
    dir.create(dirname(p), recursive = TRUE, showWarnings = FALSE)
    if (grepl("\\.nii(\\.gz)?$", p)) {
      write_sct_nifti(array(1, c(5, 6, 7)), p)
    } else if (grepl("\\.xlsx$", p)) {
      writexl::write_xlsx(list(measures = data.frame(
        `volume [mm3]` = 1,
        check.names = FALSE
      )), p)
    } else if (grepl("\\.xls$", p)) {
      file.copy(readxl::readxl_example("datasets.xls"), p)
    } else if (grepl("\\.csv$", p)) {
      utils::write.csv(data.frame(`MEAN(area)` = 1, check.names = FALSE),
        p,
        row.names = FALSE
      )
    } else {
      file.create(p)
    }
  }
  invisible(paths)
}

fake_sct_qc <- function(path) {
  dir.create(file.path(path, "_json"), recursive = TRUE, showWarnings = FALSE)
  writeLines(
    "<!DOCTYPE html><html><body>QC</body></html>",
    file.path(path, "index.html")
  )
  writeLines(
    '{"backgroundImage":"background.png","overlayImage":"overlay.png"}',
    tempfile("qc_", tmpdir = file.path(path, "_json"), fileext = ".json")
  )
  writeBin(
    as.raw(c(137, 80, 78, 71, 13, 10, 26, 10)),
    file.path(path, "background.png")
  )
  file.copy(file.path(path, "background.png"), file.path(path, "overlay.png"),
    overwrite = TRUE
  )
  invisible(path)
}
