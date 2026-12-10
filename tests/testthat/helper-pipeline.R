write_pipeline_qc <- function(qc_dir) {
  dir.create(file.path(qc_dir, "_json"), recursive = TRUE, showWarnings = FALSE)
  writeLines("<!doctype html><html><body>QC fixture</body></html>", file.path(qc_dir, "index.html"))
  png_path <- file.path(qc_dir, "background.png")
  grDevices::png(png_path, width = 16, height = 16)
  graphics::par(mar = c(0, 0, 0, 0))
  graphics::plot.new()
  graphics::rect(0, 0, 1, 1, col = "black")
  grDevices::dev.off()
  file.copy(png_path, file.path(qc_dir, "overlay.png"))
  jsonlite::write_json(list(backgroundImage = "background.png", overlayImage = "overlay.png"),
    file.path(qc_dir, "_json", "entry.json"),
    auto_unbox = TRUE
  )
  invisible(qc_dir)
}
