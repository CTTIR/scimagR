# Figure credits and accessible descriptions

## Postoperative MRI

**Image licence: CC BY 4.0.** Source images by Azadeh Sharafi and Kevin Koch (2024), *Dataset of Instrumented Spinal Cord T1/T2-weighted MRI Scans*, Mendeley Data, V1. Three public T2-weighted MAVRIC acquisitions were reoriented to canonical axes, cropped and intensity-windowed. SCIsegV2 cord and lesion predictions were overlaid. The anatomy and model predictions are shown at the native voxel resolution. The MRI montage carries this Creative Commons licence separately from the package software. [Original dataset](https://doi.org/10.17632/sjpx7md7cf.1) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

**Alt text.** Sagittal and axial T2 MRI crops for postoperative subjects 15, 16 and 25. Solid blue outlines show the predicted cord. Dashed orange outlines and shading show the predicted lesion. The three scans have two, two and five predicted components respectively. Manual lesion masks were unavailable.

## Cord agreement

**Alt text.** Each point is one scan’s full-volume Dice score. Nine historical manual masks matched the primary grid, with median 0.961. Three resampled manual comparisons had median 0.954. Six comparisons with postoperative algorithm-derived cord masks had median 0.777.

## Lesion components

**Alt text.** Each horizontal bar sums one subject’s predicted component volumes. Subjects 15, 16 and 25 had two, two and five components, totalling 138.75, 429.375 and 418.125 mm³ respectively.

## Workflow recovery

**Alt text.** A verified receipt can return cached artifacts. Missing or changed work creates a new attempt. Validated output publishes a new receipt. A failed attempt leaves the prior complete result available.

## Spinal surfaces

**Image and derived mesh licence: CC BY 4.0.** The subject 15 SCIsegV2 cord and lesion predictions derive from the same Sharafi and Koch (2024) acquisition credited above. Marching cubes at level 0.5 reconstructs unsmoothed surfaces in physical RAS millimetres. The whole-cord view and two lesion detail views use separate, labelled scales. Field-of-view caps do not establish anatomical endpoints, and these predictions have no manual lesion reference.

**Alt text.** A translucent blue spinal cord surrounds two orange predicted lesion components. Two additional rotated detail views show the lesion shapes. The full cord spans 242.5 mm superior to inferior; the lesion detail spans 23.8 mm. The accompanying interactive view permits rotation, zoom and separate cord and lesion visibility.

All five figures are rendered with ggplot2 and available as both PNGs and SVGs. The installed `examples/showcase-figures.R` contains their complete source; the figure-code article demonstrates the two imaging figures offline. Read their underlying measures and data credits alongside the package examples. [Showcase data](../../../inst/extdata/showcase/README.md) · [Rendering instructions](../../../tools/visualization/README.md)
