# Real-data validation

These scripts run explicit, preselected image manifests and compare aligned
NIfTI masks. They do not download data or infer a dataset's licence.

1. Install scimagR and an isolated SCT release. Select openly licensed images
   and retain source URLs, versions, annotation provenance and SHA-256 hashes.
2. Create a CSV with `pat_id`, `session`, `input`, `contrast`. Keep reference
   columns separate from the masks passed into the inference workflow.
3. Run `Rscript tools/validation/run_public_mri.R manifest.csv derived/`.
   A third argument can select a source checkout via `pkgload` during development.
   Exit status 2 means at least one task failed or was blocked; its record remains.
4. Compare a prediction and reference using the SCT Python environment (or Python
   with nibabel and numpy):

   ```sh
   python tools/validation/compare_masks.py \
     --prediction derived/cord.nii.gz --reference manual/cord.nii.gz \
     --output comparison.json --threshold 0.5
   ```

The comparison requires millimetre spatial units, rejects mismatched geometry
and does not resample. For a legacy reference with unspecified units, verify its
physical grid against the source before explicitly using `--assume-unknown-mm`.
The resulting JSON records that assumption; known non-millimetre units remain
rejected. Output paths must not alias either input. It reports
full-volume Dice/Jaccard, physical volumes and volume errors. A separate
superior-inferior reference-span Dice makes limited annotation coverage visible;
it must be reported alongside the full-volume score. Both-empty Dice is one,
while relative volume error with an empty reference is undefined. Unit tests use
hand-calculated overlaps and anisotropic voxels:

```sh
cd tools/validation
python -B -m unittest -v test_compare_masks
```

For quantitative studies, distinguish manual references, model-generated masks
and synthetic lesions. Do not label agreement with the same model's output as
independent accuracy. Retain all preselected cases, including failures; inspect
QC and anatomical levels before interpreting morphometry. Public postoperative
SCI scans can exercise difficult anatomy without providing manual lesion truth.

Record actual commands, installed package/tool/model hashes, source hashes before
and after processing, and the per-case terminal statuses. Repeat unchanged work
to verify cached results; test corrupt/missing products in a disposable copy.
