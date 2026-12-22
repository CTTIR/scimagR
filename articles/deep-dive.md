# Deep dive: image workflows, recovery and scientific interpretation

The Zenodo DOI `10.5281/zenodo.21889958` is reserved for `scimagR` and
will resolve after publication.

In scimagR, the study registry is linked to the explicitly defined
Spinal Cord Toolbox (SCT) processing steps, review records and results
of the analysis. This article follows that path through a real audit and
explains what its results establish. All ordinary chunks run offline
from bundled tables and figures. Code that needs your images or SCT is
marked `eval = FALSE`: it runs only when you choose to execute it.

The examples refer to scimagR 0.3.0 and SCT 7.4. The [validation
report](https://github.com/CTTIR/scimagR/blob/main/docs/validation/2026-12-10.md)
records the tested versions, source data, denominators, failures and
limits.

## Begin with an image, not a success flag

![Sagittal and axial postoperative T2 MRI panels for public subjects 15,
16 and 25. Solid blue outlines show predicted cord and dashed orange
outlines with shading show predicted lesions. The scans contain two, two
and five predicted components respectively. No manual lesion ground
truth is available.](figures/showcase/postoperative-mri.png)

Three postoperative T2 scans, one per public participant (15, 16 and
25), with paired SCIsegV2 cord and lesion predictions. Blue outlines
indicate cord; orange indicates predicted lesion. MRI adapted from
Azadeh Sharafi and Kevin Koch (2024), Dataset of Instrumented Spinal
Cord T1/T2-weighted MRI Scans, Mendeley Data V1
(<doi:10.17632/sjpx7md7cf.1>), CC BY 4.0. Images cropped, windowed and
overlaid with predictions; these are not manual lesion annotations.

[**Show the ggplot2 code for this MRI
figure**](https://cttir.github.io/scimagR/articles/figure-code.html#mri-annotations).
The bundled crops let you run it offline.

The source MRI is shared by [Azadeh Sharafi and Kevin
Koch](https://doi.org/10.17632/sjpx7md7cf.1) under [CC BY
4.0](https://creativecommons.org/licenses/by/4.0/). The montage uses
SCIsegV2’s paired cord and lesion model. The cord agreement experiment
uses SCT’s contrast-agnostic cord model. Its results must not be
attributed to the illustrated model.

A completed command establishes that processing produced validated
files. It does not establish that the mask follows the anatomy, that
vertebral levels are correct, or that a lesion is clinically meaningful.
Inspect the images and document those judgements separately.

## Build a manifest with explicit inputs

The manifest has one row per participant and session, with a unique
`pat_id`/`session` pair, an existing image path and a supported
contrast. Assign a separate session identifier to each acquisition
selected for processing. This example expects a T2 image in a study
directory in your home folder; replace that path with an actual image
before running the chunk.

``` r

library(scimagR)

study <- path.expand("~/sci-study")
manifest <- data.frame(
  pat_id = "sub001",
  session = "ses01",
  input = normalizePath(
    file.path(study, "raw", "nifti", "sub001", "ses01", "t2.nii.gz"),
    mustWork = TRUE
  ),
  contrast = "t2",
  stringsAsFactors = FALSE
)
stopifnot(check_sct(verbose = FALSE)$available)

output_dir <- file.path(study, "derived", "automatic")
status <- sci_process_images(
  manifest,
  output_dir = output_dir,
  tasks = c("segment_sc", "label_vertebrae", "morphometry", "qc"),
  resume = TRUE
)
status[, c("pat_id", "session", "task", "status", "output", "receipt")]
```

The executor validates images as finite three-dimensional NIfTI data
with usable physical geometry and millimetre spatial units. Optional
supplied `sc_seg`, `lesion_seg` and `vert_labels` images must match the
input geometry. Known non-millimetre units are rejected. Historical
images with unspecified units require an explicit, justified policy:
`options(scimagR.unknown_spatial_units = "assume_mm")`. That assumption
is recorded in receipts; it cannot substitute for checking physical
geometry.

The returned status distinguishes `complete`, `cached`, `failed`,
`blocked` and `skipped`. A downstream task can be blocked by an upstream
failure. Preserve the messages and review each row, including skipped
work.

## Resume using evidence of the completed work

An existing output file is insufficient for a cache hit. The executor
checks the receipt against the input, requested task, relevant tools and
models, implementation identity, and output contents. Changes can
therefore trigger fresh processing even when the output filename stays
the same.

``` r

segment_row <- subset(
  status, pat_id == "sub001" & session == "ses01" & task == "segment_sc"
)
stopifnot(
  nrow(segment_row) == 1L,
  segment_row$status %in% c("complete", "cached")
)
receipt <- readRDS(segment_row$receipt)
receipt[c("schema", "task", "status", "completed_at")]
receipt$inputs
receipt$artifacts

# An unchanged rerun can reuse matching validated outputs.
resumed <- sci_process_images(
  manifest,
  output_dir = output_dir,
  tasks = c("segment_sc", "label_vertebrae", "morphometry", "qc"),
  resume = TRUE
)
table(resumed$status)
```

Each successful task has an RDS receipt and a readable JSON companion at
`paste0(segment_row$receipt, ".json")`. Keep these records with the
derived outputs. Following a change to the runtime or a development
installation, a conservative cache miss is expected. This finding alone
does not indicate a change in the raw image.

![Workflow diagram: an input and requested task enter receipt checks. A
matching receipt reuses validated outputs. Missing or changed evidence
triggers a fresh attempt. Successful validation publishes outputs and a
receipt; failed work preserves the previous complete
result.](figures/showcase/workflow-recovery.png)

Receipt-based recovery separates reuse, a fresh processing attempt and
publication of validated outputs. The diagram describes execution and
file integrity, not anatomical approval. A valid previous result is
preserved when a replacement attempt fails.

A real recovery exercise used a disposable copy of one MRI with cord
segmentation and QC tasks. An unchanged rerun cached both tasks.
Removing a QC asset reran QC while reusing segmentation. Corrupting the
mask, malforming its receipt, or changing the input triggered fresh
segmentation and QC. The original source scan remained unchanged. This
tests those specific recovery paths; it is not evidence that every
possible interruption or storage failure is recoverable.

In the broader run, **18 MRI acquisitions from eight people** produced
**72 completed task rows**; a fresh-process rerun reused all 72. These
are operational results. The anatomical failure described below occurred
within this technically completed run.

## Separate the reference types before comparing masks

The bundled agreement table contains one row per MRI acquisition. Both
masks were thresholded strictly above 0.5. Full-volume Dice is unitless
and includes every slice; the reference-slab score restricts both masks
to the superior–inferior extent of positive reference voxels.

``` r

agreement <- read.csv(
  system.file("extdata", "showcase", "cord-agreement.csv", package = "scimagR"),
  stringsAsFactors = FALSE
)
stratum_names <- c(
  manual_primary = "Manual reference: matching physical grid",
  manual_secondary = "Manual reference: nearest-neighbour resampling",
  postoperative_derived = "Postoperative: automatic comparator"
)
agreement_summary <- agreement |>
  group_by(stratum) |>
  summarise(
    acquisitions = n(),
    median_full_dice = median(dice_full),
    median_reference_slab_dice = median(dice_reference_slab),
    .groups = "drop"
  ) |>
  mutate(comparison = unname(stratum_names[stratum])) |>
  select(comparison, acquisitions, median_full_dice, median_reference_slab_dice)
knitr::kable(agreement_summary, digits = 3)
```

| comparison | acquisitions | median_full_dice | median_reference_slab_dice |
|:---|---:|---:|---:|
| Manual reference: matching physical grid | 9 | 0.961 | 0.962 |
| Manual reference: nearest-neighbour resampling | 3 | 0.954 | 0.959 |
| Postoperative: automatic comparator | 6 | 0.777 | 0.799 |

![Three separate cord agreement strata: nine manual-reference
comparisons on matching physical grids have median full-volume Dice
0.961; three secondary resampled manual comparisons have median 0.954;
six postoperative automatic-comparator comparisons have median
0.777.](figures/showcase/cord-agreement.png)

Cord-mask agreement for 18 acquisitions. Primary manual-reference
results use nine of 12 structural scans; three resampled comparisons
remain secondary. Six postoperative scans use automatic comparator
masks. Dice is unitless. Repeated acquisitions from the same person are
correlated, and the three strata are not pooled.

The **structural sample has 12 scans from five people**. Nine
manual-reference comparisons use matching physical grids after lossless
reorientation. Their full-volume Dice ranges from approximately 0.946 to
0.976, with median 0.961. Four of these historical reference masks have
unspecified spatial units; millimetres were explicitly assumed after
checking the source image grid. The other three comparisons required
nearest-neighbour reference resampling and are reported separately.

Those references come from [Spinal Cord Head Positions, OpenNeuro
ds004507 v1.1.2](https://doi.org/10.18112/openneuro.ds004507.v1.1.2) and
the [Spine Generic r20230223
release](https://github.com/spine-generic/data-multi-subject/tree/113b258695074b77d40ba987474eddc14f9d9698).
The pinned Spine Generic source has differing licence declarations; the
bundled data contain computed scalar scores, not its images. Source
credits and licence details accompany the bundled CSVs.

The **postoperative sample has six scans from three further people**.
Its released comparator cords are cross-contrast, radial basis function
fusion derivatives of SCT segmentations. Median full-volume Dice is
0.777, with median full-volume bias about +40.5%. These values measure
agreement between algorithms, not agreement with independent manual
anatomy. Slab scores answer a different question by excluding regions
outside the reference’s longitudinal extent.

Training or development overlap is known or unresolved for these
sources. These small samples demonstrate application and expose failure
modes; they do not establish independent generalisation or clinical
accuracy.

## Investigate anatomy when the command succeeds

Automatic disc labelling on one Philips T2 scan had a maximum landmark
error of **64.71 mm** despite successful execution. A single reviewed
C2–C3 seed improved the result, but held-out landmarks still had errors
of roughly 16–20 mm. The intended labels were propagated when all eight
reviewed disc landmarks were supplied. As no landmarks were held out,
there is no denominator for an assessment of held-out landmark accuracy.

Use separate output locations for automatic and manually assisted
results. These are alternative interventions, not settings to combine in
one call.

``` r

t2 <- manifest$input[[1]]
cord <- normalizePath(
  file.path(study, "reviewed", "sub001", "ses01", "cord.nii.gz"),
  mustWork = TRUE
)
single_seed <- normalizePath(
  file.path(study, "reviewed", "sub001", "ses01", "c2c3_seed.nii.gz"),
  mustWork = TRUE
)
assisted <- sct_label_vertebrae(
  t2, cord, contrast = "t2",
  initlabel = single_seed,
  output_dir = file.path(study, "derived", "single-seed")
)

all_discs <- normalizePath(
  file.path(study, "reviewed", "sub001", "ses01", "disc_landmarks.nii.gz"),
  mustWork = TRUE
)
reviewed <- sct_label_vertebrae(
  t2, cord, contrast = "t2",
  discfile = all_discs,
  output_dir = file.path(study, "derived", "reviewed-labels")
)
```

Inspect the labelled output and log its review. To compute morphometry
from approved labels, supply the reviewed label image in the manifest
and request only the analysis task; retain the manual intervention in
your study record.

``` r

reviewed_manifest <- manifest
reviewed_manifest$sc_seg <- cord
reviewed_manifest$vert_labels <- normalizePath(
  file.path(study, "reviewed", "sub001", "ses01", "vertebral_labels.nii.gz"),
  mustWork = TRUE
)
reviewed_metrics <- sci_process_images(
  reviewed_manifest,
  output_dir = file.path(study, "derived", "reviewed-morphometry"),
  tasks = "morphometry"
)
```

## Treat lesion components as predictions

For suitable T2 SCI images, request the paired SCIsegV2 cord/lesion
workflow. The executor retains its paired cord for lesion analysis; it
does not substitute a separately generated cord from another model.

``` r

lesion_status <- sci_process_images(
  manifest,
  output_dir = file.path(study, "derived", "sci-lesions"),
  tasks = c("segment_lesion", "analyze_lesion", "qc"),
  resume = TRUE
)
lesion_status[, c("pat_id", "session", "task", "status", "output")]
```

The audit processed three postoperative T2 scans, one per person,
through these three tasks. All nine task rows completed. The model
predicted nine connected lesion components: two, two and five in
subjects 15, 16 and 25.

``` r

components <- read.csv(
  system.file("extdata", "showcase", "lesion-components.csv", package = "scimagR"),
  colClasses = c(subject = "character", component_id = "integer",
                 volume_mm3 = "numeric")
)
lesion_summary <- components |>
  group_by(subject) |>
  summarise(
    predicted_components = n(),
    total_predicted_volume_mm3 = sum(volume_mm3),
    .groups = "drop"
  )
knitr::kable(lesion_summary, digits = 3)
```

| subject | predicted_components | total_predicted_volume_mm3 |
|:--------|---------------------:|---------------------------:|
| 15      |                    2 |                    138.750 |
| 16      |                    2 |                    429.375 |
| 25      |                    5 |                    418.125 |

![Predicted lesion component volumes in three postoperative T2 scans.
Subject 15 has two components totalling 138.75 cubic millimetres,
subject 16 has two totalling 429.375, and subject 25 has five totalling
418.125.](figures/showcase/lesion-components.png)

Nine SCIsegV2 predicted components in three T2 scans, one per public
participant. Total volumes are 138.750, 429.375 and 418.125 mm³ for
subjects 15, 16 and 25. Component colours distinguish predictions within
each scan; they do not imply matching lesions across people. No manual
voxelwise lesion references are available.

These are model-derived volumes, not a measurement of lesion sensitivity
or clinical severity. Empty lesion masks are valid segmentation outputs;
lesion analysis is skipped when there is no lesion to analyse. Relative
measures that require an injury level need an explicitly justified
level.

A separate **synthetic SCT fixture** produced cord Dice 1.000 and lesion
Dice 0.9368 with the default multifocal result. Matching the upstream
single-component convention produced 1.000 for both. This explains a
fixture convention; it is not a reason to discard predicted components
to improve a clinical score, and synthetic agreement is not clinical
accuracy.

## Reconstruct and explore in three dimensions

[`sci_reconstruct_surface()`](https://cttir.github.io/scimagR/reference/sci_reconstruct_surface.md)
turns a binary or soft segmentation into an indexed triangular surface.
It applies the NIfTI affine to voxel coordinates and returns
right/anterior/superior (**RAS**) coordinates in **millimetres**. It
prefers a coded sform, with a coded qform as fallback. No smoothing,
decimation or removal of disconnected components is applied. A zero
border closes a segmentation at the image boundary; such a cap marks the
field-of-view limit, not a proven anatomical endpoint.

This bundled pair comes from the same public subject 15 SCIsegV2
prediction shown above. It contains derived mesh coordinates, not the
original MRI volume. The example retains the source hashes,
reconstruction level and attribution.

``` r

surfaces <- readRDS(system.file(
  "extdata", "showcase", "spinal-surfaces.rds", package = "scimagR"
))
mesh_summary <- data.frame(
  structure = c("Predicted cord", "Predicted lesion"),
  vertices = c(nrow(surfaces$cord$vertices), nrow(surfaces$lesion$vertices)),
  triangles = c(nrow(surfaces$cord$faces), nrow(surfaces$lesion$faces)),
  coordinate_system = "RAS millimetres", contour_level = 0.5
)
knitr::kable(mesh_summary)
```

| structure        | vertices | triangles | coordinate_system | contour_level |
|:-----------------|---------:|----------:|:------------------|--------------:|
| Predicted cord   |     6730 |     13456 | RAS millimetres   |           0.5 |
| Predicted lesion |      188 |       368 | RAS millimetres   |           0.5 |

![Three-dimensional surfaces reconstructed from subject 15's predicted
cord and two predicted lesion components. The whole-cord and labelled
close-up views preserve physical proportions. They are model outputs
without manual lesion truth.](figures/showcase/spinal-surfaces.png)

Static reconstruction of public subject 15’s paired SCIsegV2 masks at
contour level 0.5, in physical RAS millimetres. Whole-cord and close-up
views are separately labelled. Source: Sharafi and Koch (2024), Mendeley
Data V1, <doi:10.17632/sjpx7md7cf.1>, CC BY 4.0; adapted into
model-derived surfaces.

[**Show the ggplot2 code for this static
reconstruction**](https://cttir.github.io/scimagR/articles/figure-code.html#three-dimensional-reconstruction).
The guide explains the projection, shading and physical scale bars.

The interactive view uses the same unsmoothed meshes and physical aspect
ratio. Drag to rotate, use the visible toolbar to zoom or reset the
camera, and click the **Cord** or **Lesion** legend entry to hide or
restore a layer. Hover reports RAS coordinates. The scroll wheel moves
the page so both ends of the figure remain reachable. Figures fit the
space below the navigation, including on shorter screens. The static
view and table remain available when JavaScript, WebGL or the optional
`plotly` dependency is unavailable.

``` r

plot_spinal_3d(surfaces$cord, surfaces$lesion) |>
  plotly::config(displaylogo = FALSE)
```

The viewer preserves the long, thin cord’s proportions with a
physical-data aspect ratio. Rotating a surface can reveal the spatial
relationship of two predictions; it cannot establish a lesion diagnosis
or certify a tissue bridge. Isosurface interpolation changes the
representation of the voxel boundary. Continue to obtain reported
volumes from the documented voxel/SCT analysis, not from the displayed
triangle mesh.

For your own reviewed, geometrically paired masks, install the optional
`misc3d` and `plotly` packages.

`misc3d` imports R’s Tcl/Tk support, although surface reconstruction
opens no GUI window. With CRAN’s macOS R build, install [XQuartz as
described in the R installation
guide](https://cran.r-project.org/bin/macosx/) to supply those
libraries. Viewing the bundled meshes does not require `misc3d`.

Reconstruct your reviewed masks with:

``` r

cord_surface <- sci_reconstruct_surface("reviewed/cord.nii.gz", level = 0.5)
lesion_surface <- sci_reconstruct_surface("reviewed/lesion.nii.gz", level = 0.5)
plot_spinal_3d(cord_surface, lesion_surface)

# Paths can also be supplied directly.
plot_spinal_3d("reviewed/cord.nii.gz", "reviewed/lesion.nii.gz")
```

Masks must declare millimetre units and a valid coded spatial transform.
Paired meshes must have the same source dimensions and affine. Empty
lesion surfaces are omitted; an empty cord cannot supply a useful
anatomical view. Meshes are ordinary R objects and can be saved with
[`save_rds()`](https://cttir.github.io/scimagR/reference/save_rds.md)
for later inspection.

The default resource limits allow 50 million input voxels and one
million triangles. The input size is checked from its header before
loading the mask. Before contouring, crossing cells are conservatively
budgeted at up to 12 triangles each; this can reject a mask whose final
surface would be smaller. Increase `max_voxels` or `max_triangles` only
within your available memory.

## Check DICOM conversion in physical coordinates

A public thoracic CT round trip checked 140 DICOM slices against two
converted volumes containing 97 and 43 slices. Every one of the
36,700,160 source pixels mapped once. Stored values, scaled values and
voxel-centre coordinates agreed exactly in that case, with zero observed
value error or physical displacement. The source acquisition groups
explained the two outputs despite sharing a series identifier.

That test supports the tested conversion’s value and geometry
preservation. It does not establish scanner calibration or spinal cord
segmentation accuracy. The dataset’s radiotherapy SpinalCord contours
follow a different anatomical convention from MRI cord parenchyma and
were not repurposed as voxelwise MRI ground truth. The [validation
report](https://github.com/CTTIR/scimagR/blob/main/docs/validation/2026-12-10.md)
identifies the CT source and exact checks.

``` r

dicom_dir <- normalizePath(
  file.path(study, "raw", "dicom", "sub001", "ses01"),
  mustWork = TRUE
)
converted <- convert_dcm2niix(
  dicom_dir,
  output_dir = file.path(study, "derived", "nifti", "sub001", "ses01")
)
converted
```

Conventional README and licence files may coexist with DICOM data.
Unreadable DICOM candidates and directory traversal failures still stop
processing. DICOM pseudonymisation is a limited transformation: free
text, burned-in pixel annotations and study-specific privacy
requirements need separate review before data sharing.

## Carry the evidence into the study

Keep acquisition eligibility, image review, manual interventions and
processing receipts alongside each result. Report participants and
acquisitions separately, retain excluded and failed cases in the
denominator, and name the reference type and spatial comparison method.

The [executable
workflow](https://cttir.github.io/scimagR/articles/executable-workflow.md)
gives the task and manifest reference. The [SCT
interface](https://cttir.github.io/scimagR/articles/sct-interface.md)
describes individual wrappers, and the [validation
report](https://github.com/CTTIR/scimagR/blob/main/docs/validation/2026-12-10.md)
documents the actual audit evidence and its remaining limits.
