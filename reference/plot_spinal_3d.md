# Explore spinal cord and lesion surfaces in three dimensions

Explore spinal cord and lesion surfaces in three dimensions

## Usage

``` r
plot_spinal_3d(
  cord,
  lesion = NULL,
  level = 0.5,
  max_voxels = 5e+07,
  max_triangles = 1e+06
)
```

## Arguments

- cord:

  A cord mask path or a surface from
  [`sci_reconstruct_surface()`](https://cttir.github.io/scimagR/reference/sci_reconstruct_surface.md).

- lesion:

  Optional lesion mask path or surface. Empty lesions are omitted.
  Paired surfaces must share dimensions and voxel-to-RAS affine
  (absolute tolerance 0.0001). The caller must pair the same
  acquisition.

- level:

  Contour level for path inputs. Existing surfaces retain their
  reconstruction level.

- max_voxels:

  Positive integer limit for both the declared input voxel count and the
  padded region used for contouring.

- max_triangles:

  Positive integer limit for surface complexity. Before meshing, each
  crossing cell counts as up to 12 triangles, the maximum in the misc3d
  marching-cubes lookup tables. This conservative estimate can exceed
  the final number of triangles.

## Value

A rotatable plotly htmlwidget with physical aspect ratio and
right/anterior/superior axes in millimetres.

## Details

The viewer enforces `max_triangles` across displayed meshes and sets the
initial camera distance from their combined physical extents.
