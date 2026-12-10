# Run a preselected public MRI manifest and retain every terminal status.
# Usage: Rscript run_public_mri.R manifest.csv output-directory [source-directory]
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2L || length(args) > 3L) {
  stop("Usage: run_public_mri.R manifest.csv output-directory [source-directory]")
}
if (length(args) == 3L) {
  pkgload::load_all(args[[3L]], quiet = TRUE)
} else {
  library(scimagR)
}
manifest <- readr::read_csv(args[[1L]],
  col_types = readr::cols(.default = "c"),
  show_col_types = FALSE
)
result <- sci_process_images(manifest, args[[2L]], stop_on_error = FALSE)
print(result, n = Inf, width = Inf)
cat("\nTerminal status counts:\n")
print(table(result$status, useNA = "ifany"))
if (any(result$status %in% c("failed", "blocked"))) quit(status = 2L)
