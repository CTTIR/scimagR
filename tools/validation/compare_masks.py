#!/usr/bin/env python3
"""Compare aligned NIfTI masks; thresholds and empty-mask policy are explicit."""

import argparse
import json
import os
from pathlib import Path
import tempfile

import nibabel as nib
import numpy as np


def compare_masks(prediction, reference, threshold=0.5, assume_unknown_mm=False):
    if not np.isfinite(threshold) or not 0 <= threshold <= 1:
        raise ValueError("threshold must lie in [0, 1]")
    pred = nib.load(str(prediction))
    ref = nib.load(str(reference))
    units = [image.header.get_xyzt_units()[0] for image in (pred, ref)]
    if any(unit != "mm" and not (unit == "unknown" and assume_unknown_mm) for unit in units):
        raise ValueError("Spatial units must be millimetres; unknown units require explicit assume_unknown_mm")
    if len(pred.shape) != 3 or pred.shape != ref.shape:
        raise ValueError("Masks must have identical three-dimensional shapes")
    if not np.allclose(pred.affine, ref.affine, rtol=0, atol=1e-4):
        raise ValueError("Mask affine geometry differs; no automatic resampling is performed")
    p = pred.get_fdata()
    r = ref.get_fdata()
    for array in (p, r):
        if not np.all(np.isfinite(array)) or np.any(array < -1e-6) or np.any(array > 1 + 1e-6):
            raise ValueError("Masks must contain finite values in [0, 1]")
    p = p > threshold
    r = r > threshold
    n_pred, n_ref = int(p.sum()), int(r.sum())
    intersection = int((p & r).sum())
    union = int((p | r).sum())
    voxel_mm3 = float(abs(np.linalg.det(ref.affine[:3, :3])))
    if not np.isfinite(voxel_mm3) or voxel_mm3 <= 0:
        raise ValueError("Invalid voxel volume")
    # Secondary overlap over the reference's superior-inferior extent. This is
    # reported alongside full-volume overlap, never substituted for it.
    canonical_ref = nib.as_closest_canonical(ref).get_fdata() > threshold
    canonical_pred = nib.as_closest_canonical(pred).get_fdata() > threshold
    slices = np.flatnonzero(canonical_ref.any(axis=(0, 1)))
    slab_dice = None
    slab_count = 0
    if len(slices):
        lo, hi = int(slices[0]), int(slices[-1]) + 1
        slab_count = hi - lo
        p_slab, r_slab = canonical_pred[:, :, lo:hi], canonical_ref[:, :, lo:hi]
        slab_dice = float(2 * (p_slab & r_slab).sum() / (p_slab.sum() + r_slab.sum()))
    return {
        "prediction": str(Path(prediction).resolve()),
        "reference": str(Path(reference).resolve()),
        "threshold": threshold,
        "threshold_rule": "strictly_greater",
        "both_empty_policy": "Dice and Jaccard equal 1; relative volume error undefined",
        "prediction_voxels": n_pred,
        "reference_voxels": n_ref,
        "intersection_voxels": intersection,
        "dice": 2 * intersection / (n_pred + n_ref) if n_pred + n_ref else 1.0,
        "jaccard": intersection / union if union else 1.0,
        "voxel_mm3": voxel_mm3,
        "prediction_mm3": n_pred * voxel_mm3,
        "reference_mm3": n_ref * voxel_mm3,
        "absolute_volume_error_mm3": abs(n_pred - n_ref) * voxel_mm3,
        "relative_volume_error": (n_pred - n_ref) / n_ref if n_ref else None,
        "geometry_match": True,
        "source_spatial_units": {"prediction": units[0], "reference": units[1]},
        "unknown_units_assumed_mm": "unknown" in units,
        "dice_reference_slab": slab_dice,
        "reference_slab_slices": slab_count,
        "reference_slab_axis": "superior-inferior after canonical reorientation",
    }


def write_result(result, output, sources):
    output = Path(output)
    sources = [Path(source) for source in sources]

    def validate_destination():
        if output.is_symlink():
            raise ValueError("Output must not be a symbolic link")
        for source in sources:
            if output.resolve() == source.resolve() or (
                output.exists() and source.exists() and output.samefile(source)
            ):
                raise ValueError("Output must not alias a source image")

    validate_destination()
    output.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".mask-metrics-", dir=output.parent)
    try:
        with os.fdopen(fd, "w") as stream:
            json.dump(result, stream, indent=2, allow_nan=False)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        validate_destination()
        os.replace(temporary, output)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prediction", required=True)
    parser.add_argument("--reference", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--threshold", type=float, default=0.5)
    parser.add_argument("--assume-unknown-mm", action="store_true",
                        help="Explicitly treat unspecified spatial units as mm; record this assumption")
    args = parser.parse_args()
    result = compare_masks(args.prediction, args.reference, args.threshold, args.assume_unknown_mm)
    write_result(result, args.output, (args.prediction, args.reference))


if __name__ == "__main__":
    main()
