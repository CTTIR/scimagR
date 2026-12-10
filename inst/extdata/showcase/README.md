# Sources and interpretation

These CSVs contain quantitative results from scimagR 0.3.0 with Spinal Cord Toolbox 7.4. The MRI source hashes identify files used to render the postoperative showcase. Each source retains its own licence.

| File | One row represents | Contents |
| --- | --- | --- |
| `cord-agreement.csv` | One structural or postoperative MRI acquisition | The dataset, public subject and session identifiers, reference type, grid method, full-volume Dice, Dice within the superior–inferior extent of the reference mask, and the explicit reference-unit assumption. |
| `lesion-components.csv` | One predicted lesion component on a postoperative T2 scan | The dataset’s public subject identifier, SCT component ID within that scan, and volume in mm³ from SCT’s measures spreadsheet. |
| `mri-sources.csv` | One postoperative T2 scan in the illustration | SHA-256 values for the N4-corrected T2 source, SCIsegV2 paired cord mask and lesion mask, in that order. |

`mri-slices.rds` contains the six displayed native-resolution MRI crops and
paired binary predictions (sagittal/axial for public subjects 15, 16 and 25),
physical RAS millimetre coordinates, selected source indices, intensity windows,
source hashes and attribution. These are CC BY 4.0 adaptations of the Sharafi
and Koch dataset credited below, supplied for offline reproduction of the
ggplot2 montage. No full MRI volume is included. The installed
`examples/showcase-figures.R` renders the crops and the meshes; the repository's
`tools/visualization/prepare_mri_slices.R` recreates the crops from verified inputs.

## Cord agreement

The structural sample comprises 12 scans from five people. Six head-position scans of two people have historical manual cord annotations. Six further scans come from three Spine Generic participants, each scanned with two contrasts. Nine comparisons use equal physical voxel grids after lossless reorientation. Four of those nine historical masks have unspecified spatial units and were treated as millimetres after their source MRI’s grid was verified. The three secondary comparisons use nearest-neighbour reference resampling into the MRI grid. The postoperative sample comprises six scans of three further people, each with a T1 and T2 scan. Its reference cords are released cross-contrast, radial basis function fusion derivatives from SCT segmentations. SCIsegV2 lesion measurements use the three T2 scans from that same postoperative sample.

Both masks use values strictly greater than 0.5 for Dice. The full-volume score includes every slice. The slab score restricts both masks to the superior–inferior span of the positive reference voxels. Repeated acquisitions from one person are correlated. Training or development overlap is known or unresolved for these sources. The postoperative dataset provides no manual voxelwise lesion references.

## Dataset credits and licences

- S. Bédard and J. Cohen-Adad. *Spinal Cord Head Positions*, OpenNeuro ds004507 v1.1.2. The dataset metadata specifies CC0. [Data and attribution](https://doi.org/10.18112/openneuro.ds004507.v1.1.2) · [CC0](https://creativecommons.org/publicdomain/zero/1.0/)
- J. Cohen-Adad and the Spine Generic collaborators. *Spinal Cord MRI Public Database (Multi-subjects)*, release r20230223. The pinned release contains a CC BY 4.0 licence file and a CC0 field in the dataset description. Only computed scalar agreement measures from this collection appear here. [Release, contributors and licence](https://github.com/spine-generic/data-multi-subject/tree/113b258695074b77d40ba987474eddc14f9d9698) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- Azadeh Sharafi and Kevin Koch (2024). *Dataset of Instrumented Spinal Cord T1/T2-weighted MRI Scans*, Mendeley Data, V1. Public SCI IDs 15, 16 and 25 supplied the T2 images. The figures adapt their images by reorientation, cropping, intensity windowing and overlaying model predictions. The MRI montage is licensed under CC BY 4.0. [Dataset](https://doi.org/10.17632/sjpx7md7cf.1) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

Cord agreement uses SCT’s contrast-agnostic spinal cord model. The illustrated postoperative cord and lesion masks use the SCIsegV2 task `lesion_sci_t2`, model release r20240729. Component volumes come from `sct_analyze_lesion`. The two model applications have separate denominators. [Spinal Cord Toolbox 7.4](https://github.com/spinalcordtoolbox/spinalcordtoolbox/releases/tag/7.4) · [SCIsegV2 weights](https://github.com/ivadomed/model_seg_sci/releases/tag/r20240729)

## Three-dimensional surfaces

`spinal-surfaces.rds` and `spinal-surfaces.json` contain the same public subject
15 paired cord/lesion prediction, reconstructed with `sci_reconstruct_surface()`
and misc3d 0.9.2 at level 0.5. Vertices are physical RAS millimetres; faces use
one-based indices. A one-voxel zero exterior closes image boundaries. No smoothing,
decimation or component filtering was applied. A boundary cap is a field-of-view
limit, not an anatomically verified cord endpoint. The structure records source
mask hashes and the source DOI without local paths. The source remains Sharafi
and Koch's Mendeley V1 dataset under CC BY 4.0; these are derived model surfaces,
not manually validated anatomy. Isosurface triangle volumes need not equal
voxel-count volumes. Use the original measurement tables for reported volumes.
