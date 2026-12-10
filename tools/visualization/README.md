# Reproduce the documentation figures

All five figures use ggplot2, scimagR's `theme_sci()` and the CTTIR/themakR
colour and typography conventions. The exact functions are installed as
[`examples/showcase-figures.R`](../../inst/examples/showcase-figures.R).
The [figure-code guide](../../vignettes/figure-code.Rmd) displays the two imaging
examples and their full source. PNG and SVG exports share the same R plots.

Install scimagR, ggplot2, patchwork, ragg and svglite, and run from the repository
root. The checked-in crops, tables and meshes are sufficient; rendering needs
neither Python, a network connection nor SCT.

```sh
Rscript tools/visualization/render_showcase.R
# Optional separate output directory:
Rscript tools/visualization/render_showcase.R /path/to/figures
```

The website exports use the installed Inter font. On a machine without Inter,
set `SCIMAGR_FIGURE_FONT=sans` for the platform's standard sans-serif font.
Only typography changes. The main script saves 10.5-inch-wide figures at 180 dpi,
with a `#FAFAFA` background in both website colour modes.

## Recreate the bundled MRI crops from the original sources

The source T2 images are the released `MAVT2N4.nii` files from public SCI folders
15, 16 and 25. Obtain the paired cord and lesion outputs from SCT 7.4 SCIsegV2
release r20240729. Set the patient identifier to `mavric_15_SCI_ProcData`,
`mavric_16_SCI_ProcData` or `mavric_25_SCI_ProcData`, session to `t2`, contrast to
`t2`, and call `sci_process_images()` with the `segment_lesion` task. Use its lesion
output and the paired `_sc_seg` from the same attempt.
[Dataset download](https://doi.org/10.17632/sjpx7md7cf.1) ·
[Model release](https://github.com/ivadomed/model_seg_sci/releases/tag/r20240729)

Provide a CSV with paths relative to its own directory (absolute paths also work):

```csv
subject,input,cord,lesion
15,15/MAVT2N4.nii,15/MAVT2N4_sc_seg.nii.gz,15/MAVT2N4_lesion_seg.nii.gz
16,16/MAVT2N4.nii,16/MAVT2N4_sc_seg.nii.gz,16/MAVT2N4_lesion_seg.nii.gz
25,25/MAVT2N4.nii,25/MAVT2N4_sc_seg.nii.gz,25/MAVT2N4_lesion_seg.nii.gz
```

```sh
Rscript tools/visualization/prepare_mri_slices.R mri-manifest.csv
Rscript tools/visualization/render_showcase.R
```

The preparation script verifies all nine SHA-256 hashes against `mri-sources.csv`,
requires matching millimetre geometry, reorients losslessly to RAS, and rejects
oblique grids for this fixed example. It selects the axial slice with the most
lesion voxels and the sagittal slice through the nearest lesion voxel to its
centroid. It stores just six native-resolution crops, coordinates, masks,
1st/99th-percentile intensity windows and provenance. The render uses raster
pixels, shaded lesion voxels, 0.5 contours, `coord_equal()` and 10 mm scale bars.

## Reconstruct the public 3D example

With scimagR, misc3d and the exact subject 15 paired masks available:

```sh
Rscript tools/visualization/reconstruct_showcase.R cord.nii.gz lesion.nii.gz
Rscript tools/visualization/render_showcase.R
```

The reconstruction script checks the mask hashes, then writes RDS and JSON
versions of the same RAS-mm meshes. The ggplot renderer uses the RDS: it rotates
coordinates with an orthonormal camera basis, depth-sorts complete triangles and
draws them with `geom_polygon()`. Directional shading shows shape; no smoothing,
decimation or component filtering is applied. The lesion is drawn over the
translucent cord for location review. Equal axis scales and explicit 50/5 mm
scale bars distinguish the overview from the enlarged details. This is an
orthographic projection of a 3D mesh, not a new volume measurement. The rotatable
Plotly widget still uses the original mesh through `plot_spinal_3d()`.

## Quantitative tables

For a new evaluation, `python3 tools/visualization/extract_showcase.py EVALUATION`
reads `per-case.json` and `postoperative-lesion-components.csv` and exports the
three small tables without absolute paths. The expected cohort/component counts
are fixed for the documented example. This extraction is separate from figure
rendering. [Data and licences](../../inst/extdata/showcase/README.md) ·
[Credits and alt text](../../vignettes/figures/showcase/README.md)
