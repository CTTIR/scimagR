# Reproduce the MRI and 3D figures with ggplot2

The Zenodo DOI `10.5281/zenodo.21889958` is reserved for `scimagR` and
will resolve after publication.

The annotated MRI montage and the static three-dimensional
reconstruction are both prepared with **ggplot2** and assembled with
**patchwork**. The six displayed MRI crops, paired masks and
physical-coordinate meshes are bundled with scimagR, so these examples
run offline without downloading MRI volumes or installing SCT.

The figures use
[`theme_sci()`](https://cttir.github.io/scimagR/reference/theme_sci.md)
with the [themakR](https://cttir.github.io/themakR/) page colour
(`#FAFAFA`), text (`#212121`), blue (`#1565C0`) and the CTTIR clinical
orange (`#D55E00`). Inter matches the website; a standard sans-serif
font keeps the example portable on computers without Inter. Plot
backgrounds remain light in both website colour modes, preserving the
image intensities and overlay colours.

## Load the exact rendering functions

Install the optional `patchwork` package first if needed. The complete
script is installed with scimagR and available as [R source on
GitHub](https://github.com/CTTIR/scimagR/blob/main/inst/examples/showcase-figures.R).

``` r

library(scimagR)
library(ggplot2)
# install.packages("patchwork")
source(system.file("examples", "showcase-figures.R", package = "scimagR"))

example_dir <- system.file("extdata", "showcase", package = "scimagR")
font <- "sans"
# Use font <- "Inter" to match the website exports when Inter is installed.
```

## MRI annotations

``` r

slices <- readRDS(file.path(example_dir, "mri-slices.rds"))
mri_figure <- plot_mri_showcase(slices, font = font)
mri_figure
```

![Sagittal and axial MRI crops for subjects 15, 16 and 25. Solid blue
contours mark predicted cord; dashed orange contours and shading mark
predicted lesion.](figure-code_files/figure-html/mri-figure-1.png)

[`geom_raster()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
draws the original pixels,
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
shades predicted lesion voxels, and
[`geom_contour()`](https://ggplot2.tidyverse.org/reference/geom_contour.html)
draws masks at 0.5.
[`coord_equal()`](https://ggplot2.tidyverse.org/reference/coord_fixed.html)
preserves physical proportions using millimetre coordinates. The axial
slice contains the most predicted lesion voxels; the sagittal slice
passes through the lesion voxel nearest its axial centroid. Each crop is
windowed to its own 1st–99th intensity percentiles. No interpolation,
smoothing or additional inference is performed at this stage.

These are SCIsegV2 predictions, with no independent manual lesion
reference. The source is Azadeh Sharafi and Kevin Koch (2024), *Dataset
of Instrumented Spinal Cord T1/T2-weighted MRI Scans*, [Mendeley Data
V1](https://doi.org/10.17632/sjpx7md7cf.1), [CC BY
4.0](https://creativecommons.org/licenses/by/4.0/). The crops retain
source hashes, selected indices and coordinates. To recreate them from
the original volumes, use the [preparation script and manifest
instructions](https://github.com/CTTIR/scimagR/blob/main/tools/visualization/README.md).

## Three-dimensional reconstruction

``` r

surfaces <- readRDS(file.path(example_dir, "spinal-surfaces.rds"))
surface_figure <- plot_surface_showcase(surfaces, font = font)
surface_figure
```

![Blue cord surface with orange lesion overlay, followed by two rotated
orange lesion detail views. Separate scale bars show 50 mm for the
overview and 5 mm for the
details.](figure-code_files/figure-html/surface-figure-1.png)

The mesh was reconstructed with
[`sci_reconstruct_surface()`](https://cttir.github.io/scimagR/reference/sci_reconstruct_surface.md)
at level 0.5 in physical RAS millimetres. `project_surface()` rotates
those coordinates with an orthonormal camera basis and orders triangles
by depth.
[`geom_polygon()`](https://ggplot2.tidyverse.org/reference/geom_polygon.html)
draws them with directional shading;
[`coord_equal()`](https://ggplot2.tidyverse.org/reference/coord_fixed.html)
retains a common physical scale along the projected axes. All triangles
are retained. The cord is translucent, with the lesion explicitly drawn
over it for visibility. This overlay is for location review, rather than
a volumetric transparency calculation.

The overview and details have different magnifications, shown by their
scale bars. Mesh extents are distances, not voxel volumes. Boundary caps
describe the image field of view, not anatomical endpoints. The same CC
BY 4.0 source and model-prediction limits apply to these derived
surfaces.

The [interactive
version](https://cttir.github.io/scimagR/articles/deep-dive.html#reconstruct-and-explore-in-three-dimensions)
uses
[`plot_spinal_3d()`](https://cttir.github.io/scimagR/reference/plot_spinal_3d.md)
and Plotly to rotate the actual mesh. The static figure above is
rendered entirely with ggplot2.

## Save the figures

``` r

ggsave("postoperative-mri.png", mri_figure,
       width = 10.5, height = 8.4, dpi = 180, bg = "#FAFAFA")
ggsave("spinal-surfaces.png", surface_figure,
       width = 10.5, height = 6.8, dpi = 180, bg = "#FAFAFA")
# Use a .svg filename for a vector export (requires svglite).
```

From a repository checkout, the same functions recreate all five
documentation figures as PNG and SVG:

``` sh
Rscript tools/visualization/render_showcase.R
```

## Complete ggplot source

Show the full rendering code, including projection and theme

``` r

# Reproducible ggplot2 figures for scimagR's public-data example.
# Source images and derived masks/meshes: Sharafi and Koch (2024),
# doi:10.17632/sjpx7md7cf.1, CC BY 4.0. Software: MIT.
# Source this file, then call the functions below; no download or SCT is needed.
library(ggplot2)

showcase_colours <- c(cord = "#1565C0", lesion = "#D55E00")
showcase_credit <- "MRI: Sharafi & Koch (2024) · doi:10.17632/sjpx7md7cf.1 · Adapted under CC BY 4.0"

showcase_theme <- function(font = "sans", base_size = 12) {
  scimagR::theme_sci(base_size = base_size, base_family = font) +
    theme(
      text = element_text(colour = "#212121"),
      plot.background = element_rect(fill = "#FAFAFA", colour = NA),
      panel.background = element_rect(fill = "#FAFAFA", colour = NA),
      panel.border = element_blank(),
      panel.grid.major = element_line(colour = "#DEDEDE", linewidth = 0.3),
      plot.title.position = "plot", plot.caption.position = "plot",
      plot.title = element_text(size = base_size + 4, face = "bold"),
      plot.subtitle = element_text(colour = "#555555", margin = margin(b = 12)),
      plot.caption = element_text(colour = "#555555", hjust = 0, size = base_size - 2,
                                  margin = margin(t = 12)),
      strip.background = element_rect(fill = "#E9E9E9", colour = NA),
      legend.background = element_rect(fill = "#FAFAFA", colour = NA),
      legend.key = element_rect(fill = "#FAFAFA", colour = NA),
      plot.margin = margin(12, 12, 12, 12)
    )
}

# Native image samples with millimetre axes, contours at 0.5 and equal x/y scale.
plot_mri_panel <- function(panel, font = "sans") {
  pixels <- expand.grid(x = panel$x, y = panel$y)
  intensity <- (as.vector(panel$image) - panel$window[[1]]) / diff(panel$window)
  pixels$grey <- grDevices::gray(pmax(0, pmin(1, intensity)))
  pixels$cord <- as.vector(panel$cord)
  pixels$lesion <- as.vector(panel$lesion)
  contour_data <- rbind(
    transform(pixels, mask = as.numeric(cord), layer = "Predicted cord"),
    transform(pixels, mask = as.numeric(lesion), layer = "Predicted lesion")
  )
  ggplot(pixels, aes(x, y)) +
    geom_raster(aes(fill = grey), interpolate = FALSE) +
    scale_fill_identity() +
    geom_tile(data = pixels[pixels$lesion, ], fill = showcase_colours[["lesion"]],
              alpha = 0.25, width = diff(panel$x)[1], height = diff(panel$y)[1]) +
    geom_contour(data = contour_data, aes(z = mask, colour = layer, linetype = layer),
                 breaks = 0.5, linewidth = 0.55) +
    scale_colour_manual(values = setNames(showcase_colours, c("Predicted cord", "Predicted lesion"))) +
    scale_linetype_manual(values = c("Predicted cord" = "solid", "Predicted lesion" = "dashed")) +
    annotate("segment", x = min(panel$x) + 2, xend = min(panel$x) + 12,
             y = min(panel$y) + 2, yend = min(panel$y) + 2, colour = "white", linewidth = 0.6) +
    annotate("text", x = min(panel$x) + 7, y = min(panel$y) + 3,
             label = "10 mm", colour = "white", family = font, size = 2.8, vjust = 0) +
    coord_equal(expand = FALSE) +
    labs(title = paste("Subject", panel$subject), subtitle = panel$view,
         x = NULL, y = NULL, colour = NULL, linetype = NULL) +
    showcase_theme(font) +
    theme(axis.text = element_blank(), axis.ticks = element_blank(),
          panel.grid.major = element_blank(), plot.title = element_text(size = 13, face = "bold"),
          plot.subtitle = element_text(size = 11, margin = margin(b = 5)))
}

plot_mri_showcase <- function(slices, font = "sans") {
  stopifnot(identical(slices$coordinate_system, "RAS"), identical(slices$units, "mm"))
  # Arrange three subjects in columns, with sagittal and axial views in rows.
  panels <- slices$panels[c(1, 3, 5, 2, 4, 6)]
  plots <- lapply(panels, plot_mri_panel, font = font)
  (patchwork::wrap_plots(plots, ncol = 3, heights = c(77, 30), guides = "collect") +
    patchwork::plot_annotation(
      title = "Postoperative spinal cord MRI",
      subtitle = "SCIsegV2 predictions · three public T2 scans · native-resolution image crops",
      caption = paste("Most-lesion axial slice per scan. Two, two and five predicted components; no manual lesion reference.",
                      showcase_credit, sep = "\n"),
      theme = showcase_theme(font)
    )) & theme(legend.position = "bottom")
}

# Rotate physical RAS coordinates with an orthonormal camera basis. Depth-sort
# whole triangles for an orthographic static projection; retain every vertex.
project_surface <- function(mesh, azimuth = 18, elevation = 7, colour = showcase_colours[["lesion"]]) {
  a <- azimuth * pi / 180
  e <- elevation * pi / 180
  camera <- cbind(c(-sin(a), cos(a), 0),
                  c(-sin(e) * cos(a), -sin(e) * sin(a), cos(e)),
                  c(cos(e) * cos(a), cos(e) * sin(a), sin(e)))
  vertices <- mesh$vertices %*% camera
  faces <- mesh$faces
  u <- vertices[faces[, 2], , drop = FALSE] - vertices[faces[, 1], , drop = FALSE]
  v <- vertices[faces[, 3], , drop = FALSE] - vertices[faces[, 1], , drop = FALSE]
  normal <- cbind(u[, 2] * v[, 3] - u[, 3] * v[, 2],
                  u[, 3] * v[, 1] - u[, 1] * v[, 3],
                  u[, 1] * v[, 2] - u[, 2] * v[, 1])
  normal <- normal / pmax(sqrt(rowSums(normal^2)), .Machine$double.eps)
  light <- c(-0.4, 0.4, 1) / sqrt(1.32)
  shade <- 0.6 + 0.4 * abs(as.vector(normal %*% light))
  rgb <- outer(shade, as.numeric(grDevices::col2rgb(colour)) / 255)
  fill <- grDevices::rgb(rgb[, 1], rgb[, 2], rgb[, 3])
  depth <- rowMeans(matrix(vertices[as.vector(faces), 3], ncol = 3))
  order <- order(depth)
  indices <- as.vector(t(faces[order, , drop = FALSE]))
  data.frame(x = vertices[indices, 1], y = vertices[indices, 2],
             triangle = rep(seq_len(nrow(faces)), each = 3L),
             fill = rep(fill[order], each = 3L))
}

plot_surface_panel <- function(cord, lesion, azimuth, detail = FALSE, font = "sans") {
  focus <- if (detail) lesion else cord
  polygons <- project_surface(focus, azimuth,
                              colour = showcase_colours[[if (detail) "lesion" else "cord"]])
  extent <- diff(range(focus$vertices[, 3]))
  p <- ggplot() +
    geom_polygon(data = polygons, aes(x, y, group = triangle, fill = fill),
                 colour = NA, alpha = if (detail) 1 else 0.3) + scale_fill_identity()
  if (!detail) {
    # Explicit overlay keeps the lesion location visible through the cord.
    p <- p + geom_polygon(data = project_surface(lesion, azimuth),
                           aes(x, y, group = triangle, fill = fill), colour = NA)
  }
  # A projected millimetre has the same length along either axis.
  bar <- if (detail) 5 else 50
  xr <- range(polygons$x)
  yr <- range(polygons$y)
  bar_y <- yr[[1]] - diff(yr) * 0.10
  p + annotate("segment", x = xr[[1]], xend = xr[[1]] + bar,
               y = bar_y, yend = bar_y, linewidth = 0.7) +
    annotate("text", x = xr[[1]] + bar / 2, y = bar_y,
             label = paste(bar, "mm"), vjust = 1.8, size = 3.2, family = font) +
    coord_equal(clip = "off") +
    labs(title = if (detail) "Lesion detail" else "Whole cord + lesion",
         subtitle = paste0("Azimuth ", azimuth, "° · elevation 7°"),
         caption = sprintf("Superior–inferior extent\n%.1f mm", extent), x = NULL, y = NULL) +
    showcase_theme(font) +
    theme(axis.text = element_blank(), axis.ticks = element_blank(),
          panel.grid.major = element_blank(), plot.title = element_text(size = 13, face = "bold"),
          plot.subtitle = element_text(size = 11))
}

plot_surface_showcase <- function(surfaces, font = "sans") {
  stopifnot(identical(surfaces$coordinate_system, "RAS"), identical(surfaces$units, "mm"))
  plots <- list(
    plot_surface_panel(surfaces$cord, surfaces$lesion, 18, font = font),
    plot_surface_panel(surfaces$cord, surfaces$lesion, 18, detail = TRUE, font = font),
    plot_surface_panel(surfaces$cord, surfaces$lesion, 108, detail = TRUE, font = font)
  )
  # Independent viewports retain equal physical scales without forcing the
  # narrow cord's panel aspect ratio onto its titles or the other views.
  plots <- lapply(plots, function(p) {
    patchwork::wrap_elements(full = p) +
      theme(plot.background = element_rect(fill = "#FAFAFA", colour = NA))
  })
  patchwork::wrap_plots(plots, nrow = 1, widths = c(1, 1, 1)) + patchwork::plot_annotation(
    title = "Three-dimensional cord and lesion surfaces",
    subtitle = "Public subject 15 · blue: predicted cord · orange: predicted lesion",
    caption = paste("Orthographic views with equal physical axis scales; overview and detail have different magnifications.",
                    "Unsmoothed model surfaces for visual review. Field-of-view caps are not anatomical endpoints.",
                    showcase_credit, sep = "\n"),
    theme = showcase_theme(font)
  )
}

plot_agreement_showcase <- function(data, font = "sans") {
  groups <- c("manual_primary", "manual_secondary", "postoperative_derived")
  labels <- c("Manual · primary grid\n9 structural scans", "Manual · resampled grid\n3 structural scans",
              "Postoperative · derived\n6 scans / 3 subjects")
  data$reference <- factor(data$stratum, levels = rev(groups), labels = rev(labels))
  medians <- aggregate(dice_full ~ reference, data, median)
  ggplot(data, aes(dice_full, reference, colour = reference, shape = reference)) +
    geom_point(position = position_jitter(width = 0, height = 0.17, seed = 41), size = 2.8) +
    geom_text(data = medians, aes(x = 1.04, label = sprintf("%.3f", dice_full)),
              inherit.aes = TRUE, hjust = 0, show.legend = FALSE, family = font) +
    scale_colour_manual(values = c("#D55E00", "#6A51A3", "#1565C0")) +
    scale_shape_manual(values = c(17, 15, 16)) +
    scale_x_continuous(breaks = seq(0.6, 1, 0.1), limits = c(0.59, 1.11)) +
    labs(title = "Cord overlap across reference types", subtitle = "One point per scan · full-volume Dice · medians at right",
         x = "Full-volume Dice", y = NULL,
         caption = "Primary: matching physical grids. Secondary: nearest-neighbour resampling.\nPostoperative references are automated; training overlap limits generalisation.") +
    showcase_theme(font) + theme(legend.position = "none", panel.grid.major.y = element_blank())
}

plot_components_showcase <- function(data, font = "sans") {
  data$subject <- factor(data$subject, levels = c(25, 16, 15), labels = paste("Subject", c(25, 16, 15)))
  data$component <- factor(ave(seq_len(nrow(data)), data$subject, FUN = seq_along))
  totals <- aggregate(volume_mm3 ~ subject, data, sum)
  ggplot(data, aes(volume_mm3, subject, fill = component)) +
    geom_col(width = 0.55, colour = "#FAFAFA", position = position_stack(reverse = TRUE)) +
    geom_text(data = totals, inherit.aes = FALSE, mapping = aes(x = volume_mm3 + 10, y = subject,
                                                label = paste0(format(volume_mm3, trim = TRUE), " mm³")),
              hjust = 0, family = font, size = 3.5) +
    scale_fill_viridis_d(option = "D", end = 0.85) +
    scale_x_continuous(limits = c(0, 570), breaks = seq(0, 400, 100)) +
    labs(title = "Predicted lesion volume by component", subtitle = "SCIsegV2 · three postoperative T2 scans · nine predicted components",
         x = "Predicted lesion volume (mm³)", y = NULL, fill = "Component within scan",
         caption = "Voxel-based SCT measurements; colours identify components within each scan.\nNo manual lesion reference was available; these are model predictions.") +
    showcase_theme(font) + theme(panel.grid.major.y = element_blank())
}

plot_workflow_showcase <- function(font = "sans") {
  boxes <- data.frame(
    x = c(1, 4, 4, 7, 7), y = c(2, 3, 1, 2.5, 0.2),
    title = c("Check the receipt", "Reuse the outputs", "Run a new attempt", "Publish a receipt", "Keep the prior result"),
    detail = c("Inputs, settings, software\nand output hashes", "Return cached artifacts", "Write files and logs in\na new attempt directory",
               "Validated outputs become\nthe current checkpoint", "Record the failed attempt"),
    colour = c("#555555", "#1565C0", "#1565C0", "#1565C0", "#D55E00")
  )
  arrows <- data.frame(x = c(2.1, 2.1, 5.1, 5.1), y = c(2.2, 1.8, 1.2, 0.8),
                       xend = c(2.9, 2.9, 5.9, 5.9), yend = c(3, 1, 2.5, 0.2))
  ggplot() +
    geom_segment(data = arrows, aes(x, y, xend = xend, yend = yend), colour = "#555555",
                  arrow = grid::arrow(length = grid::unit(2, "mm"))) +
    geom_rect(data = boxes, aes(xmin = x - 1.1, xmax = x + 1.1, ymin = y - 0.5, ymax = y + 0.5, colour = colour),
               fill = "#E9E9E9", linewidth = 0.6) +
    geom_text(data = boxes, aes(x, y = y + 0.22, label = title), family = font, fontface = "bold", size = 3.7) +
    geom_text(data = boxes, aes(x, y = y - 0.15, label = detail), family = font, size = 3.2) +
    annotate("text", x = c(4, 4, 7, 7), y = c(3.65, 1.65, 3.15, 0.85),
             label = c("MATCH", "MISSING OR CHANGED", "VALID OUTPUTS", "FAILED VALIDATION"),
             colour = c("#1565C0", "#1565C0", "#1565C0", "#D55E00"), size = 3, family = font) +
    scale_colour_identity() + coord_cartesian(xlim = c(-0.2, 8.2), ylim = c(-0.5, 4), expand = FALSE) +
    labs(title = "How a workflow run resumes", subtitle = "Each image and task retains its attempts, artifact checks and completion receipt.",
         caption = "A generated QC report records an artifact. Anatomical review is a separate decision.", x = NULL, y = NULL) +
    showcase_theme(font) + theme(axis.text = element_blank(), axis.ticks = element_blank(), panel.grid.major = element_blank())
}
```
