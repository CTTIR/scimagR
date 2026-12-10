# Reconstruct a segmentation surface in physical coordinates

Reconstruct a segmentation surface in physical coordinates

## Usage

``` r
sci_reconstruct_surface(
  path,
  level = 0.5,
  max_voxels = 5e+07,
  max_triangles = 1e+06
)
```

## Arguments

- path:

  Path to a three-dimensional binary or soft NIfTI mask in millimetres.
  A coded sform is preferred, with a coded qform as fallback.

- level:

  Single contour value strictly between zero and one.

- max_voxels:

  Positive integer limit for both the declared input voxel count and the
  padded region used for contouring.

- max_triangles:

  Positive integer limit for surface complexity. Before meshing, each
  crossing cell counts as up to 12 triangles, the maximum in the misc3d
  marching-cubes lookup tables. This conservative estimate can exceed
  the final number of triangles.

## Value

A `scimagR_surface` list with `vertices` (rows of RAS coordinates in
mm), `faces` (rows of three one-based vertex indices), source
`dimensions`, `affine` (zero-based voxel centres to RAS mm), and
`level`. A mask with no value above the contour level yields a surface
with zero faces.

## Details

Uses marching cubes from the optional misc3d package, with a one-voxel
zero border outside the image. No smoothing, component filtering or
decimation is applied. These surfaces are intended for visualisation.
