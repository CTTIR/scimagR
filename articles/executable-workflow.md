# Execute and resume an MRI workflow

The Zenodo DOI `10.5281/zenodo.21889958` is reserved for `scimagR` and
will resolve after publication.

[`sci_process_images()`](https://cttir.github.io/scimagR/reference/sci_process_images.md)
executes SCT on an explicit table of NIfTI images. It complements
[`sci_run_pipeline()`](https://cttir.github.io/scimagR/reference/sci_run_pipeline.md),
which remains a project planner for compatibility. External commands are
deliberately excluded from execution during the vignette build.

## Prepare inputs and tools

Install SCT in its own versioned environment using its official
installer. Set `SCT_DIR` to that installation and put its `bin/`
directory on `PATH`. Keep the SCT Python environment separate from other
Python installations.
[`check_sct()`](https://cttir.github.io/scimagR/reference/check_sct.md)
checks that the selected executable actually runs. DICOM helpers
separately use dcm2niix and `PYTHON_BIN` for pydicom.

``` r

check_sct(verbose = FALSE)$available
#> [1] FALSE
```

Convert DICOM series first, then explicitly select the intended
anatomical image. Do not select an arbitrary first NIfTI from a
directory containing localisers or multiple series. Raw images and
derived files should be in separate directories.

``` r

manifest <- data.frame(
  pat_id = c("sub-001", "sub-002"),
  session = c("ses-01", "ses-01"),
  input = c("raw/sub-001_T2w.nii.gz", "raw/sub-002_T2w.nii.gz"),
  contrast = c("t2", "t2")
)
manifest
#>    pat_id session                  input contrast
#> 1 sub-001  ses-01 raw/sub-001_T2w.nii.gz       t2
#> 2 sub-002  ses-01 raw/sub-002_T2w.nii.gz       t2
```

Patient and session IDs are text. A CSV manifest is read as text so that
leading zeroes survive. Each patient/session pair must identify one
image; use distinct session identifiers to distinguish contrasts or
acquisitions. Paths may contain spaces. Images must be readable, finite,
three-dimensional NIfTI volumes. Supplied masks must match their image
geometry. Spatial units must be declared as millimetres. Images declared
in metres or microns must be converted correctly before processing. For
a legacy image whose units are unspecified, first verify its physical
grid against the acquisition metadata, then explicitly set
`options(scimagR.unknown_spatial_units = "assume_mm")` for that run. The
default rejects unspecified units; the workflow records this policy in
its receipt and cache identity. Never copy a header merely to make
incompatible images match.

## Run and inspect

``` r

status <- sci_process_images(manifest, "derived")
status[, c("pat_id", "session", "task", "status", "message")]
```

The default tasks are cord segmentation, vertebral labelling,
morphometry and QC. Tasks run in dependency order. A failure blocks
tasks requiring its output, while independent tasks and other images can
continue. Set `stop_on_error = TRUE` to stop after recording the first
failure.

The returned status table is also written to `pipeline-status.csv`.
Every attempt has its own output directory and diagnostics. Successful
steps have an RDS checkpoint and readable JSON companion. Inspect
`output` and `receipt` in the status table to locate them.

A generated QC report still needs inspection. It does not record a human
decision about image quality, anatomy, segmentation or suitability for
an analysis. Automatic vertebral labelling may fail on unusual anatomy
or a limited field of view. The standalone
[`sct_label_vertebrae()`](https://cttir.github.io/scimagR/reference/sct_label_vertebrae.md)
wrapper provides explicit controls for manual initialization. Document
this assistance in the analysis record.

## Resume safely

``` r

again <- sci_process_images(manifest, "derived")
table(again$status)
```

An unchanged, validated step is `cached`. Its input contents,
parameters, installed tool/model files, package code and output contents
must match the checkpoint. Missing, modified or corrupt outputs do not
qualify. Every cache lookup fingerprints the current tools. A change to
existing code or model weights during execution prevents checkpoint
publication. First-time model downloads may add files, and their final
hashes are recorded. `overwrite = TRUE` starts new attempts and
preserves prior successful artifacts. A failed rerun never replaces the
last successful checkpoint. An output directory lock prevents concurrent
runs writing the same tree. Standalone multi-output wrappers also retain
a recovery journal while replacing files. After an interrupted
publication, the next call restores the previous complete group or
reports unresolved recovery state before reusing outputs.

[`sci_pipeline_status()`](https://cttir.github.io/scimagR/reference/sci_pipeline_status.md)
is a lightweight inventory for the older project layout. It detects
readable artifacts but does not establish their provenance; use the
executable workflow’s receipts for verified reuse.

## Explicit lesion analysis and supplied masks

SCI lesion segmentation is opt-in and requires T2-weighted images. It
must not be applied to CT or treated as a general lesion detector for
unrelated pathology.

``` r

lesion_status <- sci_process_images(manifest, "derived-sci", tasks = c(
  "segment_sc", "segment_lesion", "analyze_lesion", "qc"
))
```

Lesion analysis uses SCIsegV2’s paired cord mask when it is produced. An
empty lesion mask is a valid negative result: the analysis step is
`skipped`, because SCT requires an explicitly supplied injury level to
calculate surrogate tissue bridges in that situation. The workflow does
not invent an injury level.

The `sc_seg`, `lesion_seg` and `vert_labels` manifest columns can supply
existing, validated masks when their generation tasks are omitted.

``` r

manual <- manifest[1, ]
manual$sc_seg <- "manual/sub-001_cord.nii.gz"
manual$vert_labels <- "manual/sub-001_levels.nii.gz"
area_status <- sci_process_images(manual, "derived-manual", tasks = "morphometry")
```

Keep manual references separate from inferred masks during validation.
Record dataset licence/version, annotation method, model training
overlap, thresholds and failed cases. Synthetic lesions test software
behavior; they do not establish clinical performance. The models used
are identified in the SCT model sidecars and the workflow receipts. This
includes models downloaded automatically, which can change independently
of the SCT version.
