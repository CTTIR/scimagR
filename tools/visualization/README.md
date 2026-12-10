# Reproduce the documentation figures

Run the renderer from the repository root with Python 3.11 or later, NumPy and matplotlib. It locates the checked-in example tables relative to the script and recreates the two quantitative charts and workflow diagram as PNG and SVG.

```sh
python tools/visualization/render_showcase.py
```

To recreate the MRI montage, also install nibabel, obtain the three source T2 images and the paired cord and lesion outputs from SCT 7.4 SCIsegV2 release r20240729, and supply their paths in a CSV. The input NIfTIs are the released `MAVT2N4.nii` files from public SCI folders 15, 16 and 25. Set the patient identifier to `mavric_15_SCI_ProcData`, `mavric_16_SCI_ProcData` or `mavric_25_SCI_ProcData`, session to `t2`, contrast to `t2`, and call `sci_process_images()` with the `segment_lesion` task. Use its lesion output and the paired `_sc_seg` from the same attempt. Each manifest path is resolved relative to the manifest’s own directory. The renderer verifies file hashes against the published example inputs before drawing. The bundled montage can be viewed without a model installation. [Dataset download](https://doi.org/10.17632/sjpx7md7cf.1) · [Model release](https://github.com/ivadomed/model_seg_sci/releases/tag/r20240729)

```csv
subject,input,cord,lesion
15,15/MAVT2N4.nii,15/MAVT2N4_sc_seg.nii.gz,15/MAVT2N4_lesion_seg.nii.gz
16,16/MAVT2N4.nii,16/MAVT2N4_sc_seg.nii.gz,16/MAVT2N4_lesion_seg.nii.gz
25,25/MAVT2N4.nii,25/MAVT2N4_sc_seg.nii.gz,25/MAVT2N4_lesion_seg.nii.gz
```

```sh
python tools/visualization/render_showcase.py --mri-manifest mri-manifest.csv
```

For a new evaluation, `extract_showcase.py EVALUATION` reads `per-case.json` and `postoperative-lesion-components.csv` and exports the three small tables without absolute paths. The expected cohort and component counts are fixed for the documented example. The renderer also accepts `--evaluation EVALUATION` to resolve MRI paths directly from that evaluation. Use `--output DIRECTORY` to direct generated assets to a separate directory. [Data sources and grid definitions](../../inst/extdata/showcase/README.md) · [MRI credit and alt text](../../vignettes/figures/showcase/README.md)

## Reconstruct the public 3D example

With scimagR, misc3d and the exact subject 15 paired masks installed/available,
run from the repository root:

```sh
Rscript tools/visualization/reconstruct_showcase.R cord.nii.gz lesion.nii.gz
python tools/visualization/render_surface.py
```

The R script checks the two mask hashes against `mri-sources.csv`, then writes
RDS and JSON versions of the same physical-coordinate meshes. The Python script
renders the static fallback from JSON. The deep-dive vignette constructs its
interactive widget from the RDS example using `plot_spinal_3d()`; no MRI download
or SCT inference is needed to build that page. Mesh source attribution and
representation limits are recorded alongside the example tables.
