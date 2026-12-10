import tempfile
import unittest
from pathlib import Path

import nibabel as nib
import numpy as np

from compare_masks import compare_masks


class MaskComparisonTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

    def save(self, name, values, affine=None):
        path = self.root / name
        data = np.asarray(values, dtype=float).reshape((2, 2, 2))
        image = nib.Nifti1Image(data, np.diag([2, 3, 4, 1]) if affine is None else affine)
        image.header.set_xyzt_units("mm")
        nib.save(image, path)
        return path

    def test_hand_calculated_overlap_and_physical_volume(self):
        p = self.save("p.nii.gz", [1, 1, 0, 0, 0, 0, 0, 0])
        r = self.save("r.nii.gz", [1, 0, 1, 1, 0, 0, 0, 0])
        result = compare_masks(p, r)
        self.assertAlmostEqual(result["dice"], 0.4)
        self.assertAlmostEqual(result["jaccard"], 0.25)
        self.assertAlmostEqual(result["prediction_mm3"], 48)
        self.assertAlmostEqual(result["reference_mm3"], 72)
        self.assertAlmostEqual(result["relative_volume_error"], -1 / 3)

    def test_empty_masks_and_strict_threshold(self):
        p = self.save("p.nii.gz", [0.5] * 8)
        r = self.save("r.nii.gz", [0] * 8)
        result = compare_masks(p, r)
        self.assertEqual(result["dice"], 1)
        self.assertIsNone(result["relative_volume_error"])

    def test_geometry_and_invalid_voxels_fail(self):
        p = self.save("p.nii.gz", [1] * 8)
        r = self.save("r.nii.gz", [1] * 8, np.eye(4))
        with self.assertRaisesRegex(ValueError, "geometry"):
            compare_masks(p, r)

    def test_partial_reference_extent_is_reported_separately(self):
        p = self.save("p.nii.gz", [1, 1, 0, 0, 0, 0, 0, 0])
        r = self.save("r.nii.gz", [1, 0, 0, 0, 0, 0, 0, 0])
        result = compare_masks(p, r)
        self.assertAlmostEqual(result["dice"], 2 / 3)
        self.assertEqual(result["dice_reference_slab"], 1)
        self.assertEqual(result["reference_slab_slices"], 1)
        r = self.save("r.nii.gz", [np.nan] + [1] * 7)
        with self.assertRaisesRegex(ValueError, "finite"):
            compare_masks(p, r)


class OutputSafetyTests(unittest.TestCase):
    def test_output_must_not_alias_a_source(self):
        import compare_masks as module
        import os
        with tempfile.TemporaryDirectory() as root:
            source = Path(root) / "source.nii"
            source.write_bytes(b"preserved source")
            for name in (source, Path(root) / "symlink", Path(root) / "hardlink"):
                if name.name == "symlink":
                    name.symlink_to(source)
                elif name.name == "hardlink":
                    os.link(source, name)
                with self.assertRaisesRegex(ValueError, "source|symbolic"):
                    module.write_result({"valid": True}, name, (source,))
                self.assertEqual(source.read_bytes(), b"preserved source")

    def test_successful_json_is_published(self):
        import compare_masks as module
        import json
        with tempfile.TemporaryDirectory() as root:
            output = Path(root) / "new" / "result.json"
            module.write_result({"valid": True}, output, ())
            self.assertEqual(json.loads(output.read_text()), {"valid": True})


class SpatialUnitTests(unittest.TestCase):
    def test_units_are_explicit_and_never_treated_as_equal_numeric_affines(self):
        with tempfile.TemporaryDirectory() as root:
            paths = []
            for unit in ("mm", "meter", "unknown"):
                path = Path(root) / (unit + ".nii.gz")
                image = nib.Nifti1Image(np.ones((3, 3, 3)), np.eye(4))
                image.header.set_xyzt_units(unit)
                nib.save(image, path)
                paths.append(path)
            with self.assertRaisesRegex(ValueError, "millimet|unit"):
                compare_masks(paths[1], paths[0])
            with self.assertRaisesRegex(ValueError, "millimet|unit"):
                compare_masks(paths[2], paths[0])
            result = compare_masks(paths[2], paths[0], assume_unknown_mm=True)
            self.assertEqual(result["prediction_mm3"], 27)
            self.assertTrue(result["unknown_units_assumed_mm"])
            with self.assertRaisesRegex(ValueError, "millimet|unit"):
                compare_masks(paths[1], paths[0], assume_unknown_mm=True)


if __name__ == "__main__":
    unittest.main()
