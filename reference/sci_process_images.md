# Execute and Resume a Manifest of Spinal Cord Images

Runs the installed Spinal Cord Toolbox on explicitly selected NIfTI
images. Unlike
[`sci_run_pipeline()`](https://cttir.github.io/scimagR/reference/sci_run_pipeline.md),
this function executes external tools. A manifest identifies each image
and any supplied cord, lesion or vertebral masks. Source images are
never modified. Each attempt writes into its own directory; successful
checkpoints record SHA-256 fingerprints of inputs, outputs, tools, model
files and package code. A matching, complete checkpoint can be reused.

## Usage

``` r
sci_process_images(
  manifest,
  output_dir,
  tasks = c("segment_sc", "label_vertebrae", "morphometry", "qc"),
  resume = TRUE,
  overwrite = FALSE,
  stop_on_error = FALSE,
  verbose = TRUE
)
```

## Arguments

- manifest:

  Data frame or CSV path. Required character columns are `pat_id`,
  `session`, `input`. Patient/session pairs must be unique; identifiers
  contain letters, digits, dots, underscores or hyphens and start with a
  letter or digit. Optional columns: `contrast` (`"t2"`, default, or
  `"t1"`), `sc_seg`, `lesion_seg`, `vert_labels`. Paths refer to
  existing NIfTI files; supplied masks must share the image geometry.
  CSV columns are read as text.

- output_dir:

  Directory for derived images, logs and checkpoints.

- tasks:

  Character vector from `"segment_sc"`, `"segment_lesion"`,
  `"label_vertebrae"`, `"morphometry"`, `"analyze_lesion"`, `"qc"`.
  Defaults to cord segmentation, labelling, morphometry and QC.

- resume:

  Logical. Reuse matching, validated checkpoints. Default `TRUE`.

- overwrite:

  Logical. Force new attempts even if a checkpoint matches. Prior
  complete artifacts are preserved. Default `FALSE`.

- stop_on_error:

  Logical. Stop on the first failed or blocked task after saving its
  status. Default `FALSE`.

- verbose:

  Logical. Print progress. Default `TRUE`.

## Value

Tibble with `pat_id`, `session`, `task`, `status`, `output`, `receipt`,
`message` and `duration_seconds`. Status is `"complete"`, `"cached"`,
`"failed"`, `"blocked"` or `"skipped"`. The same table is saved as
`pipeline-status.csv`.

## Details

Tasks run in dependency order. A failed or absent dependency blocks
downstream tasks; independent tasks and other subjects continue unless
`stop_on_error` is true. Failed attempts retain their logs and do not
replace the last successful checkpoint. QC reports still require a human
review: a generated report is not an approval of the segmentation.

Lesion inference is opt-in and intended for T2-weighted SCI images. The
default workflow does not assume that a healthy image has a lesion.
Supplied masks can support isolated morphometry or lesion analysis
without running segmentation. An empty lesion mask is a valid negative
result: lesion analysis is marked `"skipped"`; no surrogate injury level
or tissue-bridge measurement is invented. When SCIsegV2 generates a
cord/lesion pair, lesion analysis uses that paired cord, even if a
separate contrast-agnostic cord mask also exists.

## Examples

``` r
# A manifest is explicit; merely constructing it does not process any image.
manifest <- data.frame(
  pat_id = "sub-001", session = "ses-01",
  input = "sub-001_T2w.nii.gz"
)
# \donttest{
if (interactive() && check_sct(FALSE)$available && file.exists(manifest$input)) {
  result <- sci_process_images(manifest, file.path(tempdir(), "sci-derived"))
}
# }
```
