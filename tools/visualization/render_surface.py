"""Render subject 15's bundled physical-space surfaces without smoothing or decimation."""

import argparse
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.colors import to_rgb
from mpl_toolkits.mplot3d.art3d import Poly3DCollection
import numpy as np

from render_showcase import CORD, DARK, LESION, LIGHT, MUTED, ROOT, canvas, header, txt


def triangles(mesh):
    vertices = np.asarray(mesh["vertices"], dtype=float)
    faces = np.asarray(mesh["faces"], dtype=int)
    if faces.min() < 1 or faces.max() > len(vertices):
        raise ValueError("Surface face indices must be one-based.")
    return vertices[faces - 1]


def add_mesh(ax, facets, color, alpha):
    normals = np.cross(facets[:, 1] - facets[:, 0], facets[:, 2] - facets[:, 0])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    azimuth = np.deg2rad(ax.azim - 35)
    light = np.array([0.82 * np.cos(azimuth), 0.82 * np.sin(azimuth), 0.57])
    shade = 0.60 + 0.40 * np.maximum(0, normals @ light)
    colors = np.column_stack((shade[:, None] * to_rgb(color), np.full(len(facets), alpha)))
    ax.add_collection3d(Poly3DCollection(facets, facecolors=colors, edgecolors="none",
                                        linewidths=0, antialiased=False))


def panel(fig, rect, facets, azimuth):
    ax = fig.add_axes(rect, projection="3d", facecolor=DARK, computed_zorder=False)
    points = facets.reshape(-1, 3)
    lower, upper = points.min(axis=0), points.max(axis=0)
    span = upper - lower
    for setter, lo, hi, extent in zip(
        (ax.set_xlim, ax.set_ylim, ax.set_zlim), lower, upper, span
    ):
        setter(lo - extent * 0.04, hi + extent * 0.04)
    ax.set_box_aspect(span, zoom=1.04)
    ax.set_proj_type("ortho")
    ax.view_init(elev=7, azim=azimuth)
    ax.set_axis_off()
    return ax


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=ROOT / "inst/extdata/showcase/spinal-surfaces.json")
    parser.add_argument("--output", type=Path, default=ROOT / "vignettes/figures/showcase/spinal-surfaces.png")
    args = parser.parse_args()
    pair = json.loads(args.input.read_text(encoding="utf-8"))
    if (str(pair["subject"]), pair["coordinate_system"], pair["units"]) != ("15", "RAS", "mm"):
        raise ValueError("This illustrated example expects the RAS-mm mesh pair for subject 15.")
    cord, lesion = (triangles(pair[key]) for key in ("cord", "lesion"))
    fig = canvas(6.65, dark=True)
    header(fig, "Three-dimensional cord and lesion surfaces",
           "Postoperative T2 MRI  ·  Public subject 15  ·  SCIsegV2 predictions", dark=True)
    panels = [
        (0.03, "Whole cord", "Cord and lesion overlay", cord, 18),
        (0.355, "Lesion detail", "Same viewing direction", lesion, 18),
        (0.68, "Lesion detail", "Quarter-turn view", lesion, 108),
    ]
    for left, title, caption, focus, angle in panels:
        txt(fig, left + 0.025, 0.793, title, 15, LIGHT, True)
        txt(fig, left + 0.025, 0.752, caption, 10.5, MUTED)
        ax = panel(fig, [left, 0.252, 0.29, 0.46], focus, angle)
        if focus is cord:
            add_mesh(ax, cord, CORD, 0.80)
        # Draw the lesion overlay last to make the predicted location visible
        # through the surrounding cord surface in the overview.
        add_mesh(ax, lesion, LESION, 1)
        extent = np.ptp(focus[:, :, 2])
        txt(fig, left + 0.025, 0.237, f"Superior–inferior extent   {extent:.1f} mm",
            10.5, CORD if focus is cord else LESION, True)
    fig.add_artist(plt.Line2D([0.045, 0.955], [0.193, 0.193], transform=fig.transFigure,
                              color="#39565D", lw=0.8))
    txt(fig, 0.045, 0.153, "Model-derived surfaces for visual review. Anatomical validity requires independent review.",
        10.8, LIGHT)
    txt(fig, 0.045, 0.113, "Equal physical axis scales within each view. Mesh extents describe distance; voxel volumes are measured separately.",
        10.0, MUTED)
    txt(fig, 0.045, 0.055, "Source MRI: Sharafi & Koch (2024), Mendeley Data V1  ·  DOI 10.17632/sjpx7md7cf.1  ·  Adapted under CC BY 4.0",
        9.5, MUTED)
    fig.savefig(args.output, facecolor=DARK, metadata={"Software": "matplotlib"})
    plt.close(fig)


if __name__ == "__main__":
    main()
