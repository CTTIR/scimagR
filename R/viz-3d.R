#' Reconstruct a segmentation surface in physical coordinates
#'
#' @param path Path to a three-dimensional binary or soft NIfTI mask in
#'   millimetres. A coded sform is preferred, with a coded qform as fallback.
#' @param level Single contour value strictly between zero and one.
#' @param max_voxels Positive integer limit for both the declared input voxel
#'   count and the padded region used for contouring.
#' @param max_triangles Positive integer limit for surface complexity. Before
#'   meshing, each crossing cell counts as up to 12 triangles, the maximum
#'   in the misc3d marching-cubes lookup tables. This conservative estimate
#'   can exceed the final number of triangles.
#' @return A `scimagR_surface` list with `vertices` (rows of RAS coordinates in
#'   mm), `faces` (rows of three one-based vertex indices), source `dimensions`,
#'   `affine` (zero-based voxel centres to RAS mm), and `level`. A mask with no
#'   value above the contour level yields a surface with zero faces.
#' @details Uses marching cubes from the optional misc3d package, with a
#'   one-voxel zero border outside the image. No smoothing, component filtering
#'   or decimation is applied. These surfaces are intended for visualisation.
#' @export
sci_reconstruct_surface <- function(path, level = 0.5, max_voxels = 5e7, max_triangles = 1e6) {
  surface_check_level(level)
  surface_check_limit(max_voxels, "max_voxels")
  surface_check_limit(max_triangles, "max_triangles")
  if (!is.character(path) || length(path) != 1L || is.na(path) ||
    !sct_nonempty_file(path)) {
    stop("Expected a valid three-dimensional NIfTI mask in millimetres.")
  }
  # A path passed to niftiHeader reads only the on-disk header.
  header <- tryCatch(RNifti::niftiHeader(path), error = function(e) NULL)
  if (is.null(header) || header$dim[1] != 3 || any(header$dim[2:4] < 1)) {
    stop("Expected a valid three-dimensional NIfTI mask.")
  }
  if (prod(as.double(header$dim[2:4])) > max_voxels) {
    stop("The input mask exceeds max_voxels.")
  }
  if (!sct_validate_image(path, mask = TRUE, allow_empty = TRUE, warn = FALSE)) {
    stop("Expected a valid three-dimensional NIfTI mask in millimetres.")
  }
  if (bitwAnd(as.integer(header$xyzt_units), 7L) != 2L) {
    stop("The mask must declare millimetre spatial units.")
  }
  image <- RNifti::readNifti(path)
  affine <- RNifti::xform(image, useQuaternionFirst = FALSE)
  if (!isTRUE(attr(affine, "code") > 0) || !all(is.finite(affine)) ||
    !surface_valid_determinant(affine)) {
    stop("The mask must have a valid coded sform or qform.")
  }
  affine <- matrix(as.numeric(affine), 4, 4)
  dimensions <- as.integer(dim(image))
  mesh <- structure(
    list(
      vertices = matrix(numeric(), 0, 3),
      faces = matrix(integer(), 0, 3),
      affine = affine, dimensions = dimensions, level = level
    ),
    class = "scimagR_surface"
  )
  # Scan individual planes to avoid a whole-volume foreground coordinate list.
  lo <- dimensions + 1
  hi <- numeric(3)
  for (k in seq_len(dimensions[3])) {
    plane <- matrix(image[, , k] > level, dimensions[1], dimensions[2])
    if (!any(plane)) next
    rows <- which(rowSums(plane) > 0)
    cols <- which(colSums(plane) > 0)
    lo <- pmin(lo, c(rows[1], cols[1], k))
    hi <- pmax(hi, c(rows[length(rows)], cols[length(cols)], k))
  }
  if (!hi[3]) {
    return(mesh)
  }
  if (!length(find.package("misc3d", quiet = TRUE))) {
    rlang::check_installed("misc3d", reason = "to reconstruct a segmentation surface")
  }
  # misc3d imports tcltk. Its optional Tk display is unused by marching cubes.
  contour <- withCallingHandlers(
    misc3d::computeContour3d,
    warning = function(w) {
      if (!nzchar(Sys.getenv("DISPLAY")) &&
        conditionMessage(w) %in% c(
          "no DISPLAY variable so Tk is not available",
          "no display name and no $DISPLAY environment variable"
        )) {
        invokeRestart("muffleWarning")
      }
    }
  )

  # Retain neighbours on both sides for interpolation, including any nonzero
  # below-level values. Exterior padding closes objects at the image boundary.
  lo <- lo - 1L
  hi <- hi + 1L
  if (prod(hi - lo + 1) > max_voxels) stop("The padded mask exceeds max_voxels.")
  grid <- Map(seq.int, lo, hi)
  src <- Map(function(g, n) g[g >= 1L & g <= n], grid, dimensions)
  dst <- Map(match, src, grid)
  volume <- array(0, hi - lo + 1L)
  volume[dst[[1]], dst[[2]], dst[[3]]] <- image[src[[1]], src[[2]], src[[3]], drop = FALSE]
  surface_check_crossings(volume, level, max_triangles)
  points <- contour(volume,
    level = level, x = grid[[1]] - 1,
    y = grid[[2]] - 1, z = grid[[3]] - 1
  )
  if (nrow(points) / 3 > max_triangles) stop("Contour exceeds max_triangles.")
  # Each successive group of three rows is a triangle. Index identical
  # vertices before applying the spatial transform to retain shared edges.
  grouped <- dplyr::group_by(as.data.frame(points), dplyr::across(dplyr::everything()))
  vertices <- as.matrix(dplyr::group_keys(grouped))
  faces <- matrix(dplyr::group_indices(grouped), ncol = 3, byrow = TRUE)
  keep <- surface_has_area(vertices, faces)
  # Reflections reverse the orientation of the marching-cubes triangles.
  if (det(affine[1:3, 1:3]) < 0) faces <- faces[, c(1L, 3L, 2L), drop = FALSE]
  mesh$faces <- faces[keep, , drop = FALSE]
  mesh$vertices <- unname((cbind(vertices, 1) %*% t(affine))[, 1:3, drop = FALSE])
  mesh
}

surface_check_level <- function(level) {
  if (!is.numeric(level) || length(level) != 1L || !is.finite(level) ||
    level <= 0 || level >= 1) {
    stop("level must be a single finite number strictly between zero and one.")
  }
}

surface_check_limit <- function(value, name) {
  if (!is.numeric(value) || length(value) != 1L || !is.finite(value) ||
    value < 1 || value != floor(value)) {
    stop(name, " must be a positive finite integer.")
  }
}

surface_valid_determinant <- function(affine) {
  determinant <- det(affine[1:3, 1:3])
  is.finite(determinant) && abs(determinant) >= 1e-12
}

surface_check_crossings <- function(volume, level, limit) {
  # Count foreground corners on two adjoining planes. A contour crosses a
  # cell exactly when between one and seven of its eight corners are above
  # level. Twelve is the largest ambiguous-case triangulation in misc3d.
  d <- dim(volume)
  corners <- function(k) {
    p <- volume[, , k] > level
    p[-1L, -1L] + p[-d[1], -1L] + p[-1L, -d[2]] + p[-d[1], -d[2]]
  }
  previous <- corners(1L)
  count <- 0
  for (k in seq.int(2L, d[3])) {
    current <- corners(k)
    total <- previous + current
    count <- count + sum(total > 0 & total < 8)
    if (12 * count > limit) stop("Contour estimate exceeds max_triangles.")
    previous <- current
  }
}

surface_has_area <- function(v, f) {
  a <- v[f[, 2], , drop = FALSE] - v[f[, 1], , drop = FALSE]
  b <- v[f[, 3], , drop = FALSE] - v[f[, 1], , drop = FALSE]
  cross <- a[, c(2, 3, 1), drop = FALSE] * b[, c(3, 1, 2), drop = FALSE] -
    a[, c(3, 1, 2), drop = FALSE] * b[, c(2, 3, 1), drop = FALSE]
  rowSums(cross^2) > (.Machine$double.eps * 16)^2 * rowSums(a^2) * rowSums(b^2)
}

surface_for_plot <- function(x, level, max_voxels, max_triangles) {
  if (is.character(x)) {
    return(sci_reconstruct_surface(x, level, max_voxels, max_triangles))
  }
  if (!inherits(x, "scimagR_surface")) stop("Expected a NIfTI path or scimagR_surface.")
  if (is.matrix(x$faces) && nrow(x$faces) > max_triangles ||
    is.matrix(x$vertices) && nrow(x$vertices) > 3 * max_triangles) {
    stop("The supplied surface exceeds max_triangles.")
  }
  valid_matrix <- function(m, cols) {
    is.matrix(m) && is.numeric(m) && ncol(m) == cols && all(is.finite(m))
  }
  if (!valid_matrix(x$vertices, 3L) || !valid_matrix(x$faces, 3L) ||
    any(x$faces != floor(x$faces)) || any(x$faces < 1 | x$faces > nrow(x$vertices)) ||
    any(x$faces[, 1] == x$faces[, 2] | x$faces[, 2] == x$faces[, 3] |
      x$faces[, 1] == x$faces[, 3])) {
    stop("Invalid surface vertices or face indices.")
  }
  if (!valid_matrix(x$affine, 4L) || nrow(x$affine) != 4L ||
    any(x$affine[4, ] != c(0, 0, 0, 1)) || !surface_valid_determinant(x$affine) ||
    !is.numeric(x$dimensions) || length(x$dimensions) != 3L ||
    any(!is.finite(x$dimensions)) || any(x$dimensions < 1 | x$dimensions != floor(x$dimensions))) {
    stop("Invalid surface source grid.")
  }
  if (nrow(x$vertices)) {
    # Bounds are in zero-based voxel coordinates, with the reconstruction halo.
    centered <- sweep(x$vertices, 2, x$affine[1:3, 4], "-")
    voxels <- t(solve(x$affine[1:3, 1:3], t(centered)))
    if (any(!is.finite(voxels)) || any(voxels < -1 - 1e-5) ||
      any(sweep(voxels, 2, x$dimensions, "-") > 1e-5)) {
      stop("Surface vertices lie outside their declared source grid and halo.")
    }
    if (!all(surface_has_area(voxels, x$faces))) stop("Surface contains a zero-area face.")
  }
  surface_check_level(x$level)
  x
}

#' Explore spinal cord and lesion surfaces in three dimensions
#'
#' @param cord A cord mask path or a surface from [sci_reconstruct_surface()].
#' @param lesion Optional lesion mask path or surface. Empty lesions are
#'   omitted. Paired surfaces must share dimensions and voxel-to-RAS affine
#'   (absolute tolerance 0.0001). The caller must pair the same acquisition.
#' @param level Contour level for path inputs. Existing surfaces retain their
#'   reconstruction level.
#' @inheritParams sci_reconstruct_surface
#' @details The viewer enforces `max_triangles` across displayed meshes and
#'   sets the initial camera distance from their combined physical extents.
#' @return A rotatable plotly htmlwidget with physical aspect ratio and
#'   right/anterior/superior axes in millimetres.
#' @export
plot_spinal_3d <- function(cord, lesion = NULL, level = 0.5, max_voxels = 5e7, max_triangles = 1e6) {
  surface_check_limit(max_voxels, "max_voxels")
  surface_check_limit(max_triangles, "max_triangles")
  surface_check_level(level)
  rlang::check_installed("plotly", reason = "to display segmentation surfaces")
  cord <- surface_for_plot(cord, level, max_voxels, max_triangles)
  if (!nrow(cord$faces)) stop("The cord surface is empty at this contour level.")
  if (!is.null(lesion)) {
    lesion <- surface_for_plot(lesion, level, max_voxels, max_triangles)
    if (nrow(cord$faces) + nrow(lesion$faces) > max_triangles) {
      stop("Displayed surfaces exceed max_triangles in total.")
    }
    if (any(cord$dimensions != lesion$dimensions) ||
      any(abs(cord$affine - lesion$affine) > 1e-4)) {
      stop("Cord and lesion surfaces must use the same source grid.")
    }
  }
  add_surface <- function(p, mesh, name, opacity) {
    v <- mesh$vertices
    f <- mesh$faces - 1L
    plotly::add_trace(p,
      type = "mesh3d", x = v[, 1], y = v[, 2], z = v[, 3],
      i = f[, 1], j = f[, 2], k = f[, 3], name = name,
      opacity = opacity, showlegend = TRUE, showscale = FALSE,
      hovertemplate = paste0(
        "R %{x:.2f} mm<br>A %{y:.2f} mm<br>",
        "S %{z:.2f} mm<extra>", name, "</extra>"
      ),
      inherit = FALSE
    )
  }
  has_lesion <- !is.null(lesion) && nrow(lesion$faces) > 0L
  p <- add_surface(plotly::plot_ly(), cord, "Cord", if (has_lesion) 0.30 else 0.85)
  if (has_lesion) p <- add_surface(p, lesion, "Lesion", 1)
  # Apply the mesh3d trace attribute after Plotly processes colour mappings.
  p <- plotly::style(p, color = "#1565C0", traces = 1L)
  if (has_lesion) p <- plotly::style(p, color = "#D55E00", traces = 2L)
  bounds <- apply(cord$vertices, 2, range)
  if (has_lesion) {
    lesion_bounds <- apply(lesion$vertices, 2, range)
    bounds[1, ] <- pmin(bounds[1, ], lesion_bounds[1, ])
    bounds[2, ] <- pmax(bounds[2, ], lesion_bounds[2, ])
  }
  spans <- bounds[2, ] - bounds[1, ]
  # Plotly scales data-aspect axes by their geometric mean. Move the camera
  # back for elongated subjects while retaining the same physical proportions.
  positive <- spans[spans > 0]
  distance <- max(1, 0.9 * max(positive) / exp(mean(log(positive))))
  eye <- list(x = 1.25 * distance, y = 1.25 * distance, z = 0.8 * distance)
  p <- plotly::layout(p, showlegend = TRUE,
    font = list(family = "Inter, sans-serif", color = "#212121"),
    paper_bgcolor = "#FAFAFA", scene = list(bgcolor = "#FAFAFA",
    aspectmode = "data", dragmode = "orbit", camera = list(eye = eye), xaxis = list(title = "R (mm)", nticks = 3L),
    yaxis = list(title = "A (mm)", nticks = 3L), zaxis = list(title = "S (mm)", nticks = 5L)
  ))
  p <- plotly::config(p, displayModeBar = TRUE, scrollZoom = FALSE,
    modeBarButtonsToRemove = list("resetCameraDefault3d")
  )
  # The 3D canvas consumes wheel events even when scrollZoom is disabled.
  # Stop them before its listener while retaining the browser's native scroll.
  htmlwidgets::onRender(p, "function(el) {
    if (!el.scimagRPageScroll) {
      el.addEventListener('wheel', function(event) {
        event.stopPropagation();
      }, {capture: true, passive: true});
      el.scimagRPageScroll = true;
    }
  }")
}
