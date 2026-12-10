# Run from the repository root: Rscript tools/visualization/render_showcase.R [output-directory]
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) <= 1L)
output <- if (length(args)) args[[1]] else "vignettes/figures/showcase"
dir.create(output, recursive = TRUE, showWarnings = FALSE)
source("inst/examples/showcase-figures.R")
data_dir <- "inst/extdata/showcase"
# Inter matches themakR. A portable sans-serif fallback is available explicitly.
font <- Sys.getenv("SCIMAGR_FIGURE_FONT", "Inter")
figures <- list(
  "postoperative-mri" = list(plot_mri_showcase(readRDS(file.path(data_dir, "mri-slices.rds")), font), 10.5, 8.4),
  "spinal-surfaces" = list(plot_surface_showcase(readRDS(file.path(data_dir, "spinal-surfaces.rds")), font), 10.5, 6.8),
  "cord-agreement" = list(plot_agreement_showcase(read.csv(file.path(data_dir, "cord-agreement.csv")), font), 10.5, 5),
  "lesion-components" = list(plot_components_showcase(read.csv(file.path(data_dir, "lesion-components.csv")), font), 10.5, 5),
  "workflow-recovery" = list(plot_workflow_showcase(font), 10.5, 5.3)
)
for (name in names(figures)) {
  figure <- figures[[name]]
  for (extension in c("png", "svg")) {
    ggplot2::ggsave(file.path(output, paste0(name, ".", extension)), figure[[1]],
                    width = figure[[2]], height = figure[[3]], dpi = 180, bg = "#FAFAFA")
  }
  cat("Rendered", name, "with ggplot2\n")
}
