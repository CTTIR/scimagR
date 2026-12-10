# Convert DICOM to NIfTI

Converts a single session's DICOM files to NIfTI format using dcm2niix.

## Usage

``` r
convert_dcm2niix(
  dicom_dir,
  output_dir,
  compress = TRUE,
  verbose = TRUE,
  overwrite = FALSE
)
```

## Arguments

- dicom_dir:

  Character. Path to session DICOM directory.

- output_dir:

  Character. Path for NIfTI output.

- compress:

  Logical. Gzip output. Default `TRUE`.

- verbose:

  Logical. Print progress. Default `TRUE`.

- overwrite:

  Replace conflicting output filenames after a complete, validated
  conversion. Default `FALSE`.

## Value

Character vector of the NIfTI paths produced by this conversion. An
error is raised on converter failure or no valid generated image.

## Details

Conversion runs in an isolated staging directory. Only newly generated
images and sidecars are published, with rollback on move failure. A
recovery journal restores an interrupted publication before the next
conversion or export to the same directory. Locks release when a process
terminates. Legacy directory locks have no owner record and require
inspection before manual removal. Abandoned conversion staging
directories are retained after abrupt termination and are never reused
as outputs.

## Examples

``` r
# \donttest{
# Needs the external 'dcm2niix' converter. Converts one session of the
# bundled synthetic DICOM files.
if (check_dcm2niix(verbose = FALSE)$available) {
  session <- system.file("extdata", "dicom", "SCI001", "ses-01",
    package = "scimagR"
  )
  convert_dcm2niix(session, file.path(tempdir(), "nifti", "ses-01"))
}
# }
```
