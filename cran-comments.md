## Submission

This is a new submission of `scimagR` (version 0.3.0).

## Test environments

* Local: Linux (x86_64-pc-linux-gnu), R 4.6.1, 10 December 2026:
  full `R CMD check --as-cran` on the built source tarball, including
  PDF manual compilation with TeX Live 2026 and HTML manual validation.
  Optional external imaging tools were disabled for this check.
* GitHub Actions provides a separate platform matrix. Its run for the
  published commit is the evidence for those platforms; the local check
  does not establish their results.

## R CMD check results

0 errors | 0 warnings | 1 note

* checking CRAN incoming feasibility ... NOTE
  New submission
* The pre-publication check also identified seven URLs for new guides and
  source files that become available when this update is published.
  Their availability is checked separately after publication.

## Notes for CRAN

* The image-processing wrappers call external software that is declared in
  SystemRequirements and is optional: the Spinal Cord Toolbox, 'dcm2niix'
  and Python 3 with 'pydicom'. None of these is called during examples,
  tests or vignettes on CRAN: tests replace the external calls with mocks
  (tests that run 'pydicom' or 'dcm2niix' are skipped on CRAN), the
  vignette code that needs them is not evaluated, and the examples that
  call them are in `\donttest{}` and only run when `check_sct()`,
  `check_dcm2niix()` or `check_pydicom()` reports the tool as available
  (the slow deep-learning examples also need an interactive session).
  The wrappers also have examples that run without the tools.
  `check_pydicom()` starts a Python interpreter if one is installed, so its
  example is in `\donttest{}`.
* All other functions (metrics, registry, quality control, plotting,
  export and project scaffolding) have runnable examples that use the
  bundled synthetic registry (`inst/extdata/example_registry.csv`) or
  inline synthetic data, and write only to `tempdir()`. The DICOM examples
  use two synthetic 8 x 8 pixel DICOM slices (`inst/extdata/dicom/`,
  made by `data-raw/make_example_dicom.py`).
* The two learning guides use bundled data and static figures. Optional
  interactive plots use JavaScript shipped with the installed 'plotly'
  package; vignette rendering does not download a partial bundle. External
  image processing and model downloads are not evaluated in the guides.
* Public MRI-derived figures and meshes retain their source attribution
  and CC BY 4.0 licence separately from the package's MIT software licence.
