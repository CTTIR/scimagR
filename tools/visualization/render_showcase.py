"""Render scimagR documentation figures. Numeric charts use the installed example CSVs."""

import argparse
import csv
import hashlib
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.patches import FancyBboxPatch, Rectangle
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
PAPER, INK, SLATE, LINE = "#F8FAF8", "#102F36", "#405D63", "#C8D6D2"
TEAL, BLUE, RUST = "#006D68", "#31598A", "#A74C21"
DARK, LIGHT, MUTED = "#0C222A", "#F2F6F1", "#BED3D2"
CORD, LESION = "#47EEE2", "#FFC464"

plt.rcParams.update(
    {
        "font.family": ["Lato", "DejaVu Sans"],
        "font.size": 11,
        "axes.unicode_minus": False,
        "svg.fonttype": "none",
        "svg.hashsalt": "scimagR-showcase",
        "figure.dpi": 120,
        "savefig.dpi": 160,
    }
)


def table(path):
    with path.open(newline="", encoding="utf-8") as handle:
        return list(csv.DictReader(handle))


def canvas(height, dark=False):
    return plt.figure(figsize=(10.5, height), facecolor=DARK if dark else PAPER)


def txt(fig, x, y, string, size=11, color=INK, bold=False, **kwargs):
    return fig.text(
        x,
        y,
        string,
        fontsize=size,
        color=color,
        weight="bold" if bold else "normal",
        va="center",
        **kwargs,
    )


def header(fig, title, subtitle, dark=False):
    h = fig.get_figheight()
    txt(fig, 0.045, 1 - 0.40 / h, title, 23, LIGHT if dark else INK, True)
    txt(fig, 0.046, 1 - 0.76 / h, subtitle, 11.6, MUTED if dark else SLATE)


def save(fig, path, vector=True):
    fig.savefig(
        path.with_suffix(".png"), facecolor=fig.get_facecolor(), metadata={"Software": "matplotlib"}
    )
    if vector:
        fig.savefig(
            path.with_suffix(".svg"), facecolor=fig.get_facecolor(), metadata={"Date": None}
        )
    plt.close(fig)


def agreement(rows, target):
    fig = canvas(5.35)
    header(
        fig,
        "Cord overlap across reference types",
        "Each mark represents one scan. Full-volume Dice uses a threshold above 0.5 for both masks.",
    )
    groups = [
        ("manual_primary", "Manual · primary grid", "9 of 12 structural scans", TEAL, "o"),
        ("manual_secondary", "Manual · resampled grid", "3 of 12 structural scans", BLUE, "s"),
        (
            "postoperative_derived",
            "Postoperative · derived",
            "6 of 6 scans · 3 subjects",
            RUST,
            "D",
        ),
    ]
    ax = fig.add_axes([0.36, 0.245, 0.45, 0.47], facecolor=PAPER)
    ax.set(xlim=(0.6, 1.005), ylim=(-0.52, 2.52), yticks=[], xticks=np.arange(0.6, 1.001, 0.1))
    ax.set_axisbelow(True)
    ax.grid(axis="x", color=LINE, linewidth=0.8)
    ax.spines[:].set_visible(False)
    ax.tick_params(axis="x", length=0, colors=SLATE, labelsize=10, pad=5)
    ax.set_xlabel("Full-volume Dice", color=SLATE, fontsize=11, labelpad=5)
    txt(fig, 0.90, 0.77, "Median", 11, SLATE, True, ha="center")
    for idx, (key, label, subtitle, color, marker) in enumerate(groups):
        y = 2 - idx
        values = sorted(float(r["dice_full"]) for r in rows if r["stratum"] == key)
        # Stack neighbouring points in separate lanes so small within-group differences remain visible.
        lanes = [0, 0.13, -0.13, 0.26, -0.26, 0.39, -0.39, 0.46, -0.46]
        used = []
        for v in values:
            lane = next(
                candidate
                for candidate in lanes
                if all(
                    candidate != previous_lane or v - previous_value > 0.012
                    for previous_value, previous_lane in used
                )
            )
            used.append((v, lane))
        ax.hlines(y, 0.6, 1.0, color=LINE, linewidth=0.8)
        ax.scatter(
            values,
            [y + lane for _, lane in used],
            s=45,
            c=color,
            marker=marker,
            edgecolor=PAPER,
            linewidth=0.65,
            zorder=4,
        )
        pos = 0.245 + 0.47 * (y + 0.52) / 3.04
        txt(fig, 0.045, pos + 0.023, label, 13.2, INK, True)
        txt(fig, 0.045, pos - 0.030, subtitle, 10.3, SLATE)
        txt(fig, 0.90, pos, f"{np.median(values):.3f}", 19, color, True, ha="center")
    txt(
        fig,
        0.045,
        0.115,
        "Primary comparisons preserve the voxel grid. The three secondary comparisons use nearest-neighbour resampling.",
        10.1,
        SLATE,
    )
    txt(
        fig,
        0.045,
        0.060,
        "The postoperative reference combines automated segmentations across contrasts. Training overlap limits generalisation.",
        10.1,
        SLATE,
    )
    save(fig, target / "cord-agreement")


def components(rows, target):
    fig = canvas(5.2)
    header(
        fig,
        "Predicted lesion volume by component",
        "SCIsegV2 on postoperative T2 MRI · three subjects · nine predicted components",
    )
    ax = fig.add_axes([0.20, 0.27, 0.54, 0.43], facecolor=PAPER)
    ax.set(xlim=(0, 450), ylim=(-0.65, 2.65), xticks=[0, 100, 200, 300, 400], yticks=[])
    ax.set_axisbelow(True)
    ax.grid(axis="x", color=LINE, linewidth=0.8)
    ax.spines[:].set_visible(False)
    ax.tick_params(axis="x", colors=SLATE, length=0, labelsize=10)
    ax.set_xlabel("Predicted lesion volume (mm³)", color=SLATE, fontsize=11, labelpad=6)
    colors = ["#075E66", "#40A49A", "#426F98", "#A65326", "#D39338"]
    txt(fig, 0.88, 0.755, "Total volume", 11, SLATE, True, ha="center")
    for y, subject in zip((2, 1, 0), ("15", "16", "25")):
        values = [float(r["volume_mm3"]) for r in rows if r["subject"] == subject]
        start = 0
        for color, v in zip(colors, values):
            ax.barh(y, v, height=0.48, left=start, color=color, edgecolor=PAPER, linewidth=1.2)
            start += v
        p = 0.27 + 0.43 * (y + 0.65) / 3.3
        txt(fig, 0.045, p + 0.019, "Subject " + subject, 13, INK, True)
        txt(fig, 0.045, p - 0.028, f"{len(values)} components", 10, SLATE)
        txt(
            fig,
            0.88,
            p,
            f"{start:,.3f}".rstrip("0").rstrip(".") + " mm³",
            15,
            TEAL,
            True,
            ha="center",
        )
    txt(
        fig,
        0.045,
        0.112,
        "Segments within a bar follow SCT’s component IDs. Bar length sums their measured volumes.",
        10.5,
        SLATE,
    )
    txt(
        fig,
        0.045,
        0.055,
        "These scans have no manual voxelwise lesion references. The volumes describe model outputs.",
        10.5,
        SLATE,
    )
    save(fig, target / "lesion-components")


def workflow(target):
    fig = canvas(5.45)
    header(
        fig,
        "How a workflow run resumes",
        "Each image and task has its own attempts, artifact checks and completion receipt.",
    )
    ax = fig.add_axes([0.035, 0.10, 0.93, 0.69])
    ax.set(xlim=(0, 1), ylim=(0, 1))
    ax.axis("off")

    def box(x, y, w, h, title, body, fill, edge=LINE):
        ax.add_patch(
            FancyBboxPatch(
                (x, y),
                w,
                h,
                boxstyle="round,pad=0.008,rounding_size=0.018",
                facecolor=fill,
                edgecolor=edge,
                linewidth=1.2,
            )
        )
        ax.text(
            x + 0.016,
            y + h * 0.68,
            title,
            ha="left",
            va="center",
            fontsize=12.8,
            fontweight="bold",
            color=INK,
        )
        ax.text(
            x + 0.016,
            y + h * 0.30,
            body,
            ha="left",
            va="center",
            fontsize=10,
            color=SLATE,
            linespacing=1.24,
        )

    def arrow(points, color):
        for (x1, y1), (x2, y2) in zip(points[:-2], points[1:-1]):
            ax.plot([x1, x2], [y1, y2], color=color, lw=1.4)
        ax.annotate(
            "",
            xy=points[-1],
            xytext=points[-2],
            arrowprops=dict(arrowstyle="-|>", lw=1.4, color=color, shrinkA=0, shrinkB=1),
        )

    box(
        0.015,
        0.39,
        0.245,
        0.31,
        "Check the receipt",
        "Compare inputs, settings,\nsoftware and output hashes.",
        "#EDF2F0",
    )
    box(0.37, 0.70, 0.245, 0.24, "Reuse the outputs", "Return cached artifacts.", "#DBEEE8", TEAL)
    box(
        0.37,
        0.19,
        0.245,
        0.27,
        "Run a new attempt",
        "Write derived files and logs\nin a new attempt directory.",
        "#E8EFF5",
        BLUE,
    )
    box(
        0.72,
        0.40,
        0.245,
        0.27,
        "Publish a receipt",
        "Validated artifacts become\nthe current checkpoint.",
        "#DBEEE8",
        TEAL,
    )
    box(
        0.72,
        0.015,
        0.245,
        0.24,
        "Keep the prior result",
        "Record the failed attempt.",
        "#F5E9DF",
        RUST,
    )
    arrow([(0.267, 0.60), (0.303, 0.60), (0.303, 0.82), (0.36, 0.82)], TEAL)
    arrow([(0.267, 0.47), (0.303, 0.47), (0.303, 0.325), (0.36, 0.325)], BLUE)
    arrow([(0.623, 0.36), (0.663, 0.36), (0.663, 0.54), (0.71, 0.54)], TEAL)
    arrow([(0.623, 0.25), (0.663, 0.25), (0.663, 0.135), (0.71, 0.135)], RUST)
    ax.text(0.37, 0.965, "MATCH", fontsize=9.7, color=TEAL, fontweight="bold")
    ax.text(0.37, 0.495, "MISSING OR CHANGED", fontsize=9.7, color=BLUE, fontweight="bold")
    ax.text(0.72, 0.705, "VALID OUTPUTS", fontsize=9.7, color=TEAL, fontweight="bold")
    ax.text(0.72, 0.295, "FAILED VALIDATION", fontsize=9.7, color=RUST, fontweight="bold")
    txt(
        fig,
        0.045,
        0.055,
        "A generated QC report records an artifact. Anatomical review is a separate decision.",
        10.5,
        SLATE,
    )
    save(fig, target / "workflow-recovery")


def digest(path):
    with open(path, "rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def mri(paths, sources, components_data, target):
    import nibabel as nib

    fig = canvas(7.85, True)
    header(
        fig,
        "Postoperative spinal cord MRI",
        "SCIsegV2 predictions on T2-weighted MAVRIC scans from three subjects",
        True,
    )
    fig.add_artist(
        Line2D([0.048, 0.079], [0.846, 0.846], transform=fig.transFigure, color=CORD, lw=2)
    )
    txt(fig, 0.086, 0.846, "Predicted cord", 11, LIGHT)
    fig.add_artist(
        Rectangle(
            (0.25, 0.84), 0.026, 0.012, transform=fig.transFigure, facecolor=LESION, alpha=0.72
        )
    )
    txt(fig, 0.285, 0.846, "Predicted lesion", 11, LIGHT)
    for idx, source in enumerate(sources):
        s = source["subject"]
        left = 0.045 + idx * 0.317
        width = 0.294
        images = []
        for role in ("input", "cord", "lesion"):
            path = paths[s][role]
            if digest(path) != source[role + "_sha256"]:
                raise ValueError(f"Unexpected {role} source for subject {s}")
            images.append(nib.as_closest_canonical(nib.load(path)))
        base, cord, lesion = images
        if not all(
            im.shape == base.shape
            and np.allclose(im.affine, base.affine, rtol=0, atol=1e-4)
            and im.header.get_xyzt_units()[0] == "mm"
            for im in images
        ):
            raise ValueError("MRI and masks must have matching millimetre geometry")
        img = base.get_fdata(dtype=np.float32)
        cord_mask = cord.get_fdata(dtype=np.float32) > 0.5
        lesion_mask = lesion.get_fdata(dtype=np.float32) > 0.5
        z = int(np.argmax(lesion_mask.sum(axis=(0, 1))))
        xy = np.column_stack(np.where(lesion_mask[:, :, z]))
        x, y = xy[np.argmin(np.sum((xy - xy.mean(axis=0)) ** 2, axis=1))]
        zoom = base.header.get_zooms()[:3]
        txt(fig, left, 0.794, "Subject " + s, 14, LIGHT, True)
        for dim, ind, xd, yd, center, extent, position, caption in (
            (0, x, 1, 2, (y, z), (72, 77), [left, 0.427, width, 0.332], "Sagittal"),
            (2, z, 0, 1, (x, y), (53, 30), [left, 0.157, width, 0.224], "Axial"),
        ):
            ax = fig.add_axes(position, facecolor=DARK)
            bounds = []
            for cen, length, spacing, N in zip(
                center, extent, [zoom[xd], zoom[yd]], [base.shape[xd], base.shape[yd]]
            ):
                count = round(length / spacing)
                low = min(max(0, cen - count // 2), N - count)
                bounds.append(slice(max(0, low), min(N, low + count)))

            def plane(array):
                return np.take(array, ind, axis=dim)[bounds[0], bounds[1]].T

            plane_img = plane(img)
            lo, hi = np.percentile(plane_img[np.isfinite(plane_img)], (1, 99))
            ax.imshow(
                plane_img,
                origin="lower",
                cmap="gray",
                vmin=lo,
                vmax=hi,
                interpolation="nearest",
                aspect=zoom[yd] / zoom[xd],
            )
            lesion_plane = plane(lesion_mask)
            ax.contour(plane(cord_mask), levels=[0.5], colors=[CORD], linewidths=1.05)
            if lesion_plane.any():
                ax.contourf(
                    lesion_plane.astype(float), levels=[0.5, 1.5], colors=[LESION], alpha=0.29
                )
                ax.contour(
                    lesion_plane, levels=[0.5], colors=[LESION], linewidths=1.05, linestyles="--"
                )
            ax.set_xticks([])
            ax.set_yticks([])
            for sp in ax.spines.values():
                sp.set_color("#537078")
                sp.set_linewidth(0.5)
            ax.text(
                0.035,
                0.035,
                caption,
                transform=ax.transAxes,
                color="white",
                fontsize=8,
                bbox=dict(facecolor=DARK, edgecolor="none", alpha=0.85, pad=2),
            )
        n = sum(r["subject"] == s for r in components_data)
        txt(fig, left, 0.125, f"{n} predicted components", 10.5, MUTED)
    txt(
        fig,
        0.045,
        0.073,
        "Axial views show the slice with the most predicted lesion voxels. Lesion reference masks were unavailable.",
        10,
        MUTED,
    )
    txt(
        fig,
        0.045,
        0.030,
        "MRI adapted from Sharafi & Koch (2024), Mendeley Data V1 · doi:10.17632/sjpx7md7cf.1 · CC BY 4.0",
        9.6,
        MUTED,
    )
    save(fig, target / "postoperative-mri", vector=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=ROOT / "inst/extdata/showcase")
    parser.add_argument("--output", type=Path, default=ROOT / "vignettes/figures/showcase")
    inputs = parser.add_mutually_exclusive_group()
    inputs.add_argument(
        "--evaluation", type=Path, help="Directory with the verified cohort per-case.json"
    )
    inputs.add_argument(
        "--mri-manifest",
        type=Path,
        help="CSV with subject,input,cord,lesion paths relative to its own directory",
    )
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    component_rows = table(args.data / "lesion-components.csv")
    agreement(table(args.data / "cord-agreement.csv"), args.output)
    components(component_rows, args.output)
    workflow(args.output)
    if args.evaluation or args.mri_manifest:
        if args.evaluation:
            cases = json.loads((args.evaluation / "per-case.json").read_text())
            paths = {
                r["pat_id"].split("_")[1]: dict(
                    input=r["input"], cord=r["prediction"], lesion=r["lesion_prediction"]
                )
                for r in cases
                if r["cohort"] == "sci"
            }
        else:
            paths = {
                r["subject"]: {
                    role: args.mri_manifest.parent / r[role] for role in ("input", "cord", "lesion")
                }
                for r in table(args.mri_manifest)
            }
        mri(paths, table(args.data / "mri-sources.csv"), component_rows, args.output)


if __name__ == "__main__":
    main()
