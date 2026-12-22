# Getting started: from registry to a reproducible figure

The Zenodo DOI `10.5281/zenodo.21889958` is reserved for `scimagR` and
will resolve after publication.

The supplied synthetic registry is used to derive an eligibility table,
spinal cord measurements, a longitudinal figure and a saved quality
control record. Every example runs offline using R alone. The eight
sessions belong to three fictional participants; the measurements below
are invented for teaching and describe no clinical cohort.

## Start with a validated registry

``` r

library(scimagR)
library(dplyr)
library(ggplot2)

registry <- validate_registry(
  system.file("extdata", "example_registry.csv", package = "scimagR")
)
knitr::kable(registry)
```

| pat_id | session | study_date | modality | series_description | field_strength | trauma_date | days_post_trauma | phase | artifact_grade | notes |
|:---|:---|:---|:---|:---|---:|:---|---:|:---|---:|:---|
| SCI001 | ses-01 | 2024-01-20 | MRT | T2w_sag | 3.0 | 2024-01-15 | 5 | acute | 1 | NA |
| SCI001 | ses-02 | 2024-03-15 | MRT | T2w_sag | 3.0 | 2024-01-15 | 60 | subacute | 0 | NA |
| SCI001 | ses-03 | 2024-07-20 | MRT | T2w_sag | 3.0 | 2024-01-15 | 187 | intermediate | 1 | NA |
| SCI002 | ses-01 | 2024-02-25 | CT+MRT | T2w_sag | 1.5 | 2024-02-20 | 5 | acute | 2 | Implant artifact |
| SCI002 | ses-02 | 2024-05-20 | MRT | T2w_sag | 3.0 | 2024-02-20 | 90 | subacute | 0 | NA |
| SCI003 | ses-01 | 2024-03-05 | CT | CT_cervical | NA | 2024-03-01 | 4 | acute | 0 | CT only |
| SCI003 | ses-02 | 2024-06-01 | MRT | T2w_sag | 3.0 | 2024-03-01 | 92 | intermediate | 1 | NA |
| SCI003 | ses-03 | 2025-04-01 | MRT | T2w_sag | 3.0 | 2024-03-01 | 396 | chronic | 0 | NA |

A registry has one row per participant and session. Validation checks
the required identifiers, dates and artefact grades before those rows
are used in joins or summaries. Keep identifiers as text, particularly
when leading zeroes matter. `days_post_trauma` describes elapsed days
from the injury date, not time since the preceding scan.

``` r

knitr::kable(coverage_matrix(registry))
```

| pat_id | ses-01 | ses-02 | ses-03 |
|:-------|:-------|:-------|:-------|
| SCI001 | MRT    | MRT    | MRT    |
| SCI002 | CT+MRT | MRT    | NA     |
| SCI003 | CT     | MRT    | MRT    |

The coverage plot makes an absent session visible alongside the modality
and image artefact grade. Artefact grades describe the acquisition; they
are separate from a reviewer’s judgement of a segmentation.

``` r

coverage_plot <- plot_coverage(registry) +
  labs(
    title = "See the available imaging before selecting a cohort",
    subtitle = "8 synthetic sessions · 3 fictional participants"
  ) +
  theme(legend.position = "bottom", panel.grid = element_blank())
coverage_plot
```

![Coverage of eight synthetic sessions in three fictional participants.
Tiles show CT, MRI or combined acquisitions; numbers show artefact
grade. SCI002 has no third
session.](getting-started_files/figure-html/coverage-figure-1.png)

Synthetic acquisition coverage: eight sessions from three fictional
participants. Tile colour identifies modality; the printed number is the
recorded artefact grade on the registry’s 0–4 scale. Blank positions
have no recorded acquisition.

## Make the eligibility rule explicit

For this example, retain sessions containing MRI with artefact grade at
most 2. A missing grade is excluded rather than silently treated as good
quality. Record the rule and its denominator with the result.

``` r

eligible <- filter_evaluable(
  registry,
  max_artifact = 2,
  modalities = c("MRT", "CT+MRT"),
  missing_artifact = "exclude",
  verbose = FALSE
)
exclusions <- log_exclusion(
  step = "MRI eligibility",
  n_before = nrow(registry),
  n_after = nrow(eligible),
  reason = "MRI present; artefact grade <= 2; missing grades excluded"
)
knitr::kable(exclusions)
```

| step | n_before | n_after | n_excluded | reason |
|:---|---:|---:|---:|:---|
| MRI eligibility | 8 | 7 | 1 | MRI present; artefact grade \<= 2; missing grades excluded |

This leaves **7 sessions from 3 participants**. A session count is not a
count of independent people. Repeated scans should retain their
participant identifier throughout the analysis.

## Compute measurements with their units

Maximum spinal cord compression (MSCC) compares the anteroposterior
diameter at the injury with the mean diameter above and below it:

\mathrm{MSCC}=100\left(1-\frac{d_i}{(d_a+d_b)/2}\right).

Use the same length unit for all three diameters. The result is a
percentage. The AP/transverse compression ratio and injury/reference
cross-sectional area (CSA) ratio are unitless. Enter measurements from a
documented anatomical protocol; scimagR does not infer a measurement
site from these numbers.

The following values are deliberately constructed examples, in
millimetres and square millimetres. They are attached to the seven
eligible rows only to demonstrate the API.

``` r

measurements <- eligible |>
  mutate(
    injury_ap_mm = c(4.5, 5.4, 6.1, 4.0, 5.2, 5.6, 6.4),
    above_ap_mm = c(8, 8, 8, 7.6, 7.6, 8.2, 8.2),
    below_ap_mm = c(8.2, 8.2, 8.2, 7.8, 7.8, 8, 8),
    transverse_mm = c(12.4, 12.4, 12.4, 12, 12, 12.6, 12.6),
    injury_csa_mm2 = c(45, 52, 60, 40, 52, 54, 64),
    above_csa_mm2 = c(72, 72, 72, 70, 70, 76, 76),
    below_csa_mm2 = c(74, 74, 74, 72, 72, 74, 74),
    mscc_pct = compute_mscc(injury_ap_mm, above_ap_mm, below_ap_mm),
    ap_transverse_ratio = compute_compression_ratio(
      injury_ap_mm, transverse_mm
    ),
    csa_ratio = compute_csa_ratio(
      injury_csa_mm2, above_csa_mm2, below_csa_mm2
    )
  )

knitr::kable(
  select(measurements, pat_id, session, days_post_trauma,
         mscc_pct, ap_transverse_ratio, csa_ratio),
  digits = 3
)
```

| pat_id | session | days_post_trauma | mscc_pct | ap_transverse_ratio | csa_ratio |
|:-------|:--------|-----------------:|---------:|--------------------:|----------:|
| SCI001 | ses-01  |                5 |   44.444 |               0.363 |     0.616 |
| SCI001 | ses-02  |               60 |   33.333 |               0.435 |     0.712 |
| SCI001 | ses-03  |              187 |   24.691 |               0.492 |     0.822 |
| SCI002 | ses-01  |                5 |   48.052 |               0.333 |     0.563 |
| SCI002 | ses-02  |               90 |   32.468 |               0.433 |     0.732 |
| SCI003 | ses-02  |               92 |   30.864 |               0.444 |     0.720 |
| SCI003 | ses-03  |              396 |   20.988 |               0.508 |     0.853 |

Missing measurements propagate to missing metrics. A zero reference
denominator returns `NA`; negative or nonfinite observed dimensions are
rejected. A negative MSCC can be mathematically valid when the injury
diameter exceeds the chosen reference. Investigate it rather than
clipping it to zero without a stated rule.

## Plot participant trajectories

``` r

trajectory <- plot_spaghetti(
  measurements,
  x = "days_post_trauma", y = "mscc_pct",
  group = "pat_id", colour = "pat_id", smoother = FALSE,
  title = "Follow each participant across visits"
) +
  scale_colour_manual(values = c("#086F76", "#A56000", "#7551A1")) +
  scale_x_continuous(breaks = c(0, 90, 180, 270, 365)) +
  labs(
    subtitle = "Illustrative measurements, not clinical observations",
    x = "Days after injury", y = "MSCC (%)", colour = "Participant"
  ) +
  theme(legend.position = "bottom")
trajectory
```

![Three participant trajectories connecting seven invented MSCC
measurements. Each participant's constructed compression percentage
decreases over time; the lines are illustrative and carry no clinical
inference.](getting-started_files/figure-html/trajectory-figure-1.png)

Seven invented MSCC values in three fictional participants, after MRI
eligibility filtering. The horizontal axis is elapsed days after injury
and the vertical axis is compression in percent. Lines connect
observations within a participant; no fitted population trend or
uncertainty interval is shown.

## Explore the same figure interactively

The static plot above remains the printable reference. With the optional
`plotly` package installed, the same observations can be inspected with
hover, zoom and legend controls. The widget runs locally in the browser
using the synthetic table created previously. No data are uploaded.

``` r

plotly::ggplotly(trajectory, tooltip = c("x", "y", "colour")) |>
  plotly::style(hovertemplate = paste0(
    "Days after injury: %{x:.0f}<br>MSCC: %{y:.1f}%",
    "<extra>%{fullData.name}</extra>"
  )) |>
  plotly::config(displaylogo = FALSE)
```

Hover over a point to inspect its elapsed day and MSCC value. Click a
participant in the legend to hide or restore that trace; double-click
the plot to reset the zoom. Install `plotly` to render this optional
chunk locally. The table and static figure convey the same observations
if JavaScript or the dependency is unavailable. The [deep
dive](https://cttir.github.io/scimagR/articles/deep-dive.html#reconstruct-and-explore-in-three-dimensions)
extends interaction to physical-coordinate cord and lesion surfaces.

## Save the table, figure and review record

Create a temporary project for this walkthrough. For a real study,
replace [`tempfile()`](https://rdrr.io/r/base/tempfile.html) with a new
permanent directory such as `"~/projects/my-sci-study"`. The scaffold
supplies directories and analysis templates compatible with workflowr;
it does not publish a site.

``` r

project <- tempfile("scimagr-walkthrough-")
sci_create_project(
  project, title = "Synthetic SCI walkthrough",
  author = "Study team", open = FALSE
)
results_dir <- file.path(project, "results", "walkthrough")
saved <- c(
  save_rds(measurements, "measurements.rds", results_dir),
  save_table(measurements, "measurements.xlsx", results_dir),
  save_fig(trajectory, "mscc-trajectories.png", results_dir,
           width = 7, height = 4.2, dpi = 150)
)
all(file.exists(saved))
#> [1] TRUE
```

A QC log captures an actual review decision with its author and date.
The **fictional training entry** below does not document an actual image
review. For real data, assign a quality value only after inspection; do
not use `acceptable` as a placeholder for pending review.

``` r

qc <- create_qc_log()
entry <- tibble::tibble(
  pat_id = "SCI001", session = "ses-01", rater = "Demo reviewer",
  date = as.Date("2026-01-15"), seg_type = "sc", quality = "acceptable",
  notes = "Fictional training entry; no real image was reviewed."
)
qc_path <- file.path(results_dir, "segmentation-qc.csv")
qc <- update_qc_log(qc, entry, output_csv = qc_path)
knitr::kable(qc)
```

| pat_id | session | rater | date | seg_type | quality | notes |
|:---|:---|:---|:---|:---|:---|:---|
| SCI001 | ses-01 | Demo reviewer | 2026-01-15 | sc | acceptable | Fictional training entry; no real image was reviewed. |

When resuming a review session, load the current file with
`create_qc_log(qc_path)` before appending. A stale in-memory log cannot
overwrite newer entries that another reviewer has saved.

## Move from tables to images

[`sci_run_pipeline()`](https://cttir.github.io/scimagR/reference/sci_run_pipeline.md)
lists the project workflow; it is a planner and does not execute imaging
tools or certify completed work.

``` r

plan <- sci_run_pipeline(project, verbose = FALSE)
knitr::kable(plan)
```

| step | name | status | message |
|---:|:---|:---|:---|
| 1 | DICOM metadata extraction | pending | run extract_dicom_metadata() |
| 2 | Anonymisation | skipped | anonymize = FALSE |
| 3 | DICOM to NIfTI conversion | pending | run convert_batch() |
| 4 | Spinal cord segmentation | pending | run sct_segment_sc() |
| 5 | Lesion segmentation (SCIsegV2) | pending | run sct_segment_lesion() |
| 6 | Vertebral labelling | pending | run sct_label_vertebrae() |
| 7 | Parameter extraction | pending | run sct_analyze_lesion() and sct_process_segmentation() |
| 8 | Merge & export | pending | run save_table() and save_rds() |

The [deep dive](https://cttir.github.io/scimagR/articles/deep-dive.md)
shows an explicit image manifest, Spinal Cord Toolbox processing,
receipt-based recovery and the interpretation of real validation
results. The [SCT
interface](https://cttir.github.io/scimagR/articles/sct-interface.md)
describes the individual wrappers. Those imaging examples need external
tools and user-supplied scans; the registry, metrics, QC and figures
above do not.
