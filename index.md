# scimagR ![scimagR logo](reference/figures/logo-with-name.png)

Zenodo DOI reserved for the release: `10.5281/zenodo.21889958` (not yet
published).

scimagR connects **imaging registries, quantitative measurements and
reviewable SCT workflows** for spinal cord injury research. Start with a
complete R example, then use the same tools to process MRI, inspect
segmentations and retain the provenance behind every result. DICOM
metadata, conversion and targeted header pseudonymisation helpers
support image preparation.

![Three openly licensed postoperative T2 MRI examples, showing sagittal
and axial views with spinal-cord and predicted lesion contours. The
predictions have no independent manual lesion
reference.](articles/figures/showcase/postoperative-mri.png)

Three openly licensed postoperative T2 MRI examples, showing sagittal
and axial views with spinal-cord and predicted lesion contours. The
predictions have no independent manual lesion reference.

*Real images, explicit limits.* These three postoperative scans were
processed with SCIsegV2 through scimagR. Overlays show model
predictions, not clinically approved annotations. Images: Sharafi and
Koch, [Instrumented Spinal Cord MRI,
v1](https://doi.org/10.17632/sjpx7md7cf.1), [CC BY
4.0](https://creativecommons.org/licenses/by/4.0/); modified into
annotated slices. [Reproduce this figure with
ggplot2](https://cttir.github.io/scimagR/articles/figure-code.html#mri-annotations).

| Start here | Go deeper |
|----|----|
| [**Getting started**](https://cttir.github.io/scimagR/articles/getting-started.html): import the bundled synthetic registry, check quality and make your first figures. No SCT installation needed. | [**Deep dive**](https://cttir.github.io/scimagR/articles/deep-dive.html): real MRI results, explicit image execution, reproducible checkpoints and anatomical failure analysis. |

## Install and make your first plot

R 4.1 or later is required. Install the development package from GitHub:

``` r

# install.packages("pak")
pak::pak("CTTIR/scimagR")
```

This example runs entirely in R using the bundled **synthetic**
registry:

``` r

library(scimagR)

registry <- validate_registry(
  system.file("extdata", "example_registry.csv", package = "scimagR")
)
plot_coverage(registry)

# Keep MRI sessions meeting the stated artefact criterion.
evaluable <- filter_evaluable(registry, max_artifact = 1)
integrity_summary(registry)

# An illustrative diameter measurement; this is not a patient result.
compute_mscc(di = 5.2, da = 8.1, db = 8.5)
```

The getting-started vignette develops this into a full example with
coverage, longitudinal plots, quality decisions and export:

``` r

vignette("getting-started", package = "scimagR")
vignette("deep-dive", package = "scimagR")
```

To install the local HTML vignettes as well, use
`remotes::install_github("CTTIR/scimagR", build_vignettes = TRUE)`. The
linked website has the rendered guides without a local vignette build.

## Execute and resume an MRI analysis

Image processing uses separately installed external tools. The registry,
metrics, QC and plotting functions work without them.

| Tool | Interface | Used for |
|----|----|----|
| [Spinal Cord Toolbox](https://spinalcordtoolbox.com) | SCT 6.4 or later; real-data campaign verified with 7.4 | Cord/lesion segmentation, vertebral labelling, morphometry and QC |
| [dcm2niix](https://github.com/rordenlab/dcm2niix) | Executable on `PATH` | DICOM to NIfTI conversion |
| [pydicom](https://pydicom.github.io) | Python selected by `PYTHON_BIN` | Metadata and the documented targeted identifier policy |

``` r

check_sct()
check_dcm2niix()
check_pydicom()
```

Select the intended anatomical image explicitly. Run this next example
only after replacing the path with your T2-weighted NIfTI and installing
SCT:

``` r

images <- data.frame(
  pat_id = "sub-001", session = "ses-01",
  input = "raw/sub-001_T2w.nii.gz", contrast = "t2"
)
status <- sci_process_images(images, output_dir = "derived")
status[, c("pat_id", "session", "task", "status", "message")]

# Reuse only checkpoints whose identities and artifact contents still match.
again <- sci_process_images(images, output_dir = "derived")
table(again$status)
```

The default workflow runs cord segmentation, vertebral labelling,
morphometry and QC. Lesion segmentation and analysis are explicit
optional tasks. Raw images remain separate; each attempt retains outputs
and diagnostics. Inspect the QC images and anatomical levels before
interpreting measurements.

![Workflow from selected images through SCT analysis to recorded
outputs. Matching receipts permit reuse; changed inputs or damaged
outputs require new attempts; dependent tasks remain blocked after
failure.](articles/figures/showcase/workflow-recovery.png)

Workflow from selected images through SCT analysis to recorded outputs.
Matching receipts permit reuse; changed inputs or damaged outputs
require new attempts; dependent tasks remain blocked after failure.

Use [Execute and resume an MRI
workflow](https://cttir.github.io/scimagR/articles/executable-workflow.html)
for supplied masks, spatial-unit policy and recovery details. For study
setup,
[`sci_create_project()`](https://cttir.github.io/scimagR/reference/sci_create_project.md)
creates a project and
[`sci_run_pipeline()`](https://cttir.github.io/scimagR/reference/sci_run_pipeline.md)
returns a processing **plan**; the image executor is
[`sci_process_images()`](https://cttir.github.io/scimagR/reference/sci_process_images.md).

## Explore anatomy in 3D

[![Physical-coordinate reconstruction of subject 15’s predicted cord and
two predicted lesion components, with a whole-cord view and two rotated
lesion views. These are model-derived surfaces without manual lesion
truth.](articles/figures/showcase/spinal-surfaces.png)](https://cttir.github.io/scimagR/articles/deep-dive.html#reconstruct-and-explore-in-three-dimensions)

[**Open the rotatable 3D
view**](https://cttir.github.io/scimagR/articles/deep-dive.html#reconstruct-and-explore-in-three-dimensions)
to inspect the two predicted layers, hover over physical coordinates and
change the camera. The [getting-started
guide](https://cttir.github.io/scimagR/articles/getting-started.html#explore-the-same-figure-interactively)
also includes an interactive longitudinal plot. Static figures and data
tables remain available alongside both widgets.

[**Reproduce the static 3D figure with
ggplot2**](https://cttir.github.io/scimagR/articles/figure-code.html#three-dimensional-reconstruction),
including the complete R source and offline example data.

The bundled mesh example runs without SCT or an MRI download. Install
the optional `plotly` package, then:

``` r

# install.packages("plotly")
surfaces <- readRDS(system.file(
  "extdata", "showcase", "spinal-surfaces.rds", package = "scimagR"
))
plot_spinal_3d(surfaces$cord, surfaces$lesion)
```

For your own segmentation masks,
[`sci_reconstruct_surface()`](https://cttir.github.io/scimagR/reference/sci_reconstruct_surface.md)
uses optional `misc3d` to extract unsmoothed surfaces in physical RAS
millimetres. Paired meshes must share their source grid. The viewer
preserves physical proportions; a closed field-of-view boundary is not a
verified anatomical endpoint. Meshes support visual inspection, while
voxel/SCT analysis supplies reported volumes. The real example is
adapted from the same attributed CC BY 4.0 dataset above.

## What the public-data campaign demonstrated

![Per-scan cord overlap from the fixed public MRI panel. Historical
manual reference comparisons, secondary resampled comparisons and
agreement with automated postoperative references are
separated.](articles/figures/showcase/cord-agreement.png)

Per-scan cord overlap from the fixed public MRI panel. Historical manual
reference comparisons, secondary resampled comparisons and agreement
with automated postoperative references are separated.

Nine structural scans satisfying the primary physical-grid criterion had
median full-volume Dice **0.961** (range 0.946–0.976) against historical
manual cord masks. Three resampled comparisons remain a separate
secondary analysis. The postoperative comparisons use **automated
references** and measure agreement, not independent segmentation
accuracy. Repeated positions and contrasts do not count as independent
people, and training overlap is possible or known.

The 10 December 2026 campaign also verified:

| Evidence | Observed result |
|----|----|
| Recorded cord/level/morphometry/QC campaign | 18 MRI scans, 72 completed tasks and 72 fresh-process cache hits |
| Reproducible image products | All 54 final cord, level and disc images byte-identical to their evaluated earlier outputs |
| Real postoperative SCI workflow | Three T2 scans, nine completed tasks; no manual lesion truth available |
| Real DICOM conversion | 140 CT slices; all 36,700,160 stored/rescaled pixel values and spatial positions matched |
| Package checks | 811 R assertions and 19 Python checks passed; `R CMD check --as-cran`: zero errors and zero warnings; notes are documented in the validation report |
| R test coverage | 92.90% with tools and 92.84% with optional tools disabled |

**Anatomical review changed the interpretation.** One Philips T2 scan’s
automatic vertebral labels were displaced by up to 64.71 mm. A single
manual initialization improved correspondence but left errors at several
levels. A separate derivation using all eight manual disc landmarks
produced reference-informed measurements; it has no held-out labels. The
failed automatic result remains in the evidence. The [deep
dive](https://cttir.github.io/scimagR/articles/deep-dive.html) explains
these distinctions and shows the SCI results without turning operational
success into a clinical accuracy claim.

## Explore the package

| Area | Main functions |
|----|----|
| SCT | [`sct_segment_sc()`](https://cttir.github.io/scimagR/reference/sct_segment_sc.md), [`sct_segment_lesion()`](https://cttir.github.io/scimagR/reference/sct_segment_lesion.md), [`sct_label_vertebrae()`](https://cttir.github.io/scimagR/reference/sct_label_vertebrae.md), [`sct_analyze_lesion()`](https://cttir.github.io/scimagR/reference/sct_analyze_lesion.md) |
| DICOM preparation | [`extract_dicom_metadata()`](https://cttir.github.io/scimagR/reference/extract_dicom_metadata.md), [`anonymize_dicom()`](https://cttir.github.io/scimagR/reference/anonymize_dicom.md), [`convert_dcm2niix()`](https://cttir.github.io/scimagR/reference/convert_dcm2niix.md) |
| Quantitative measures | [`compute_mscc()`](https://cttir.github.io/scimagR/reference/compute_mscc.md), [`compute_compression_ratio()`](https://cttir.github.io/scimagR/reference/compute_compression_ratio.md), [`compute_csa_ratio()`](https://cttir.github.io/scimagR/reference/compute_csa_ratio.md), [`classify_phase()`](https://cttir.github.io/scimagR/reference/classify_phase.md) |
| Registry and QC | [`validate_registry()`](https://cttir.github.io/scimagR/reference/validate_registry.md), [`plot_coverage()`](https://cttir.github.io/scimagR/reference/plot_coverage.md), [`filter_evaluable()`](https://cttir.github.io/scimagR/reference/filter_evaluable.md), [`integrity_summary()`](https://cttir.github.io/scimagR/reference/integrity_summary.md) |
| 3D reconstruction and interaction | [`sci_reconstruct_surface()`](https://cttir.github.io/scimagR/reference/sci_reconstruct_surface.md), [`plot_spinal_3d()`](https://cttir.github.io/scimagR/reference/plot_spinal_3d.md) |
| Figures and export | [`plot_spaghetti()`](https://cttir.github.io/scimagR/reference/plot_spaghetti.md), [`plot_violin_box()`](https://cttir.github.io/scimagR/reference/plot_violin_box.md), [`plot_forest()`](https://cttir.github.io/scimagR/reference/plot_forest.md), [`theme_sci()`](https://cttir.github.io/scimagR/reference/theme_sci.md), [`save_fig()`](https://cttir.github.io/scimagR/reference/save_fig.md) |
| Project and execution | [`sci_create_project()`](https://cttir.github.io/scimagR/reference/sci_create_project.md), [`sci_run_pipeline()`](https://cttir.github.io/scimagR/reference/sci_run_pipeline.md), [`sci_process_images()`](https://cttir.github.io/scimagR/reference/sci_process_images.md) |

DICOM pseudonymisation follows a documented limited tag policy; it is
not full PS3.15 de-identification. Generated QC needs human review. See
the [function
reference](https://cttir.github.io/scimagR/reference/index.html) for
arguments, return values and validation rules.

## Citation

For the public-data protocol, quantitative observations, anatomical
failures and validation limits, see the [SCT integration validation
report](https://github.com/CTTIR/scimagR/blob/main/docs/validation/2026-12-10.md).

If you use scimagR in your research, please cite:

    R. Heller (2026). scimagR: Spinal Cord Injury Imaging Pipeline for MRI and
    CT Analysis. R package version 0.3.0.
    https://github.com/CTTIR/scimagR

## Licence

The software is MIT-licensed. The postoperative MRI montage and derived
3D images and meshes are separately licensed under CC BY 4.0; see their
[source credits and modification
notices](https://github.com/CTTIR/scimagR/blob/main/vignettes/figures/showcase/README.md).
The bundled scalar example tables retain their [dataset
provenance](https://github.com/CTTIR/scimagR/blob/main/inst/extdata/showcase/README.md).

## Use of LLM tools

Where applicable, LLM tools were used for narrowly defined,
non-authorial tasks: copyediting, prose refinement, Markdown/LaTeX
formatting, boilerplate scaffolding (such as CI configurations and build
scripts), and code refactoring. Tools included [Chat
AI](https://kisski.gwdg.de/leistungen/2-02-llm-service/), the KISSKI
(GWDG) service, and self-hosted **Mistral Small (24B, Apache-2.0)**
served through a local **vLLM architecture** on an Ubuntu Linux
workstation with Intel processors and NVIDIA GPUs. Self-hosted use also
includes models that were further trained (fine-tuned) or weight-edited
in-house for specific tasks. All self-hosted models ran locally, with no
data sent to third parties.

All scientific claims, methodological choices, analyses, interpretations
and conclusions remain the authors’ own. Where applicable, LLM-generated
material must be reviewed and revised before inclusion, and references
must be verified against their DOI, arXiv ID or ISBN.

Local software setup: vLLM with Python/PyTorch, plus R and RStudio.

## Branding

Editable R artwork and regeneration instructions are in
[tools/branding](https://github.com/CTTIR/scimagR/blob/main/tools/branding/README.md).
