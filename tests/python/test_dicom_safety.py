"""Synthetic end-to-end checks for the packaged DICOM command-line helpers."""

import csv
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import pydicom
from pydicom.dataset import Dataset
from pydicom.sequence import Sequence

SCRIPT_DIR = Path(sys.argv.pop(1))
FIXTURE = Path(sys.argv.pop(1))


class DicomSafety(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.dicom = self.root / "dicom"
        self.mapping = self.root / "secure" / "mapping.csv"

    @staticmethod
    def read_rows(path):
        with path.open(newline="", encoding="utf-8") as handle:
            return list(csv.DictReader(handle))

    def image(self, patient="B", name="image.dcm"):
        path = self.dicom / patient / "s1" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(FIXTURE, path)
        return path

    def run_tool(self, name, *args):
        return subprocess.run(
            [sys.executable, str(SCRIPT_DIR / name), *map(str, args)],
            capture_output=True, text=True, timeout=30,
        )

    def test_recursive_identifiers_and_pixels(self):
        path = self.image()
        ds = pydicom.dcmread(path)
        pixels = ds.PixelData
        child = Dataset()
        child.PatientName = "SYNTHETIC^NESTED"
        child.PatientID = "NESTED"
        child.add_new((0x0011, 0x1010), "LO", "PRIVATE")
        ds.RequestAttributesSequence = Sequence([child])
        ds.save_as(path)
        res = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
        self.assertEqual(res.returncode, 0, res.stderr)
        result = pydicom.dcmread(path)
        self.assertEqual(str(result.RequestAttributesSequence[0].PatientName), "")
        self.assertEqual(str(result.RequestAttributesSequence[0].PatientID), "SCI001")
        self.assertFalse(any(el.tag.is_private for el in result.iterall()))
        self.assertEqual(result.PixelData, pixels)
        self.assertEqual(result.PatientIdentityRemoved, "YES")

    def test_mapping_is_stable_when_new_patient_sorts_before_existing(self):
        path = self.image()
        first = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
        self.assertEqual(first.returncode, 0, first.stderr)
        self.image(patient="A")
        second = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(pydicom.dcmread(path).PatientID, "SCI001")
        rows = self.read_rows(self.mapping)
        self.assertEqual({r["original_id"]: r["anon_id"] for r in rows},
                         {"B": "SCI001", "A": "SCI002"})

    def test_invalid_dicom_fails_before_mutating_good_source(self):
        path = self.image()
        before = hashlib.sha256(path.read_bytes()).hexdigest()
        (path.parent / "broken.dcm").write_bytes(b"not a dicom")
        res = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(hashlib.sha256(path.read_bytes()).hexdigest(), before)
        receipt = json.loads(Path(str(self.mapping) + ".receipt.json").read_text())
        self.assertEqual(receipt["status"], "failed")
        self.assertGreater(receipt["failed"], 0)

    def test_copy_mode_preserves_source_and_refuses_collision(self):
        path = self.image()
        before = path.read_bytes()
        output = self.root / "derived"
        args = (self.dicom, self.mapping, "SCI", "--output-dir", output)
        first = self.run_tool("anonymize_dicom.py", *args)
        self.assertEqual(first.returncode, 0, first.stderr)
        target = output / path.relative_to(self.dicom)
        self.assertTrue(target.is_file())
        self.assertEqual(path.read_bytes(), before)
        self.assertEqual(pydicom.dcmread(target).PatientID, "SCI001")
        second = self.run_tool("anonymize_dicom.py", *args)
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(path.read_bytes(), before)

    def test_ambiguous_mapping_is_rejected(self):
        path = self.image()
        self.mapping.parent.mkdir()
        self.mapping.write_text("original_id,anon_id\nB,SCI001\nB,SCI002\n")
        before = path.read_bytes()
        res = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(path.read_bytes(), before)

    def test_metadata_failure_does_not_replace_previous_csv(self):
        path = self.image()
        path.write_bytes(b"broken")
        out = self.root / "metadata.csv"
        out.write_text("PREVIOUS\n")
        res = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(out.read_text(), "PREVIOUS\n")

    def test_metadata_reads_arbitrary_dicom_extension(self):
        self.image(name="image.IMA")
        out = self.root / "metadata.csv"
        res = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue(out.is_file())
        rows = self.read_rows(out)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["pat_id"], "B")

    def test_documentation_sidecars_preserve_extensionless_dicom(self):
        path = self.image(name="image_without_extension")
        names = ["LICENSE", "LICENCE", "COPYING", "README", "ReadMe.rst",
                 "LICENSE.markdown", "COPYING.LESSER", "LICENSE-MIT"]
        for name in names:
            (path.parent / name).write_text("Dataset documentation\n")
        out = self.root / "metadata.csv"
        metadata = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
        self.assertEqual(metadata.returncode, 0, metadata.stderr)
        rows = self.read_rows(out)
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]["n_instances"], "1")
        receipt = json.loads(Path(str(out) + ".receipt.json").read_text())
        self.assertEqual({Path(p).name for p in receipt["ignored"]}, set(names))
        before = path.read_bytes()
        output = self.root / "derived"
        anon = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping,
                             "SCI", "--output-dir", output)
        self.assertEqual(anon.returncode, 0, anon.stderr)
        self.assertEqual(path.read_bytes(), before)
        self.assertEqual(pydicom.dcmread(output / path.relative_to(self.dicom)).PatientID,
                         "SCI001")
        receipt = json.loads(Path(str(self.mapping) + ".receipt.json").read_text())
        self.assertEqual({Path(p).name for p in receipt["ignored"]}, set(names))

    def test_documentation_names_do_not_hide_invalid_dicom(self):
        path = self.image()
        before = path.read_bytes()
        (path.parent / "LICENSE").write_text("Dataset licence\n")
        for name in ("LICENSE.dcm", "unreadable_without_extension"):
            with self.subTest(name=name):
                bad = path.parent / name
                bad.write_bytes(b"not a dicom")
                out = self.root / "metadata.csv"
                metadata = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
                self.assertNotEqual(metadata.returncode, 0)
                receipt = json.loads(Path(str(out) + ".receipt.json").read_text())
                self.assertIn(str(bad), {e["path"] for e in receipt["errors"]})
                anon = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
                self.assertNotEqual(anon.returncode, 0)
                self.assertEqual(path.read_bytes(), before)
                receipt = json.loads(Path(str(self.mapping) + ".receipt.json").read_text())
                self.assertIn(str(bad), {e["path"] for e in receipt["errors"]})
                bad.unlink()

    @unittest.skipIf(os.name == "nt" or (hasattr(os, "geteuid") and os.geteuid() == 0),
                     "Requires ordinary POSIX directory permissions")
    def test_unreadable_subtree_fails_before_success_or_source_changes(self):
        path = self.image()
        before = path.read_bytes()
        blocked = path.parent / "blocked"
        blocked.mkdir()
        shutil.copyfile(FIXTURE, blocked / "hidden.dcm")
        blocked.chmod(0)
        self.addCleanup(blocked.chmod, 0o700)
        out = self.root / "metadata.csv"
        out.write_text("PREVIOUS\n")
        metadata = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
        self.assertNotEqual(metadata.returncode, 0)
        self.assertEqual(out.read_text(), "PREVIOUS\n")
        receipt = json.loads(Path(str(out) + ".receipt.json").read_text())
        self.assertEqual(receipt["status"], "failed")
        self.assertIn(str(blocked), {e["path"] for e in receipt["errors"]})
        for extra in ((), ("SCI", "--output-dir", self.root / "derived")):
            anon = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping, *extra)
            self.assertNotEqual(anon.returncode, 0)
            self.assertEqual(path.read_bytes(), before)
            receipt = json.loads(Path(str(self.mapping) + ".receipt.json").read_text())
            self.assertEqual(receipt["status"], "failed")
            self.assertIn(str(blocked), {e["path"] for e in receipt["errors"]})
            self.assertFalse((self.root / "derived").exists())

    def test_misplaced_dicom_is_accounted_for(self):
        path = self.image()
        before = path.read_bytes()
        out = self.root / "metadata.csv"
        for directory in (self.dicom, path.parent.parent):
            with self.subTest(directory=directory):
                misplaced = directory / "misplaced.dcm"
                shutil.copyfile(FIXTURE, misplaced)
                out.write_text("PREVIOUS\n")
                metadata = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
                self.assertNotEqual(metadata.returncode, 0)
                self.assertEqual(out.read_text(), "PREVIOUS\n")
                receipt = json.loads(Path(str(out) + ".receipt.json").read_text())
                self.assertIn(str(misplaced), {e["path"] for e in receipt["errors"]})
                if directory == self.dicom:
                    anon = self.run_tool("anonymize_dicom.py", self.dicom, self.mapping)
                    self.assertNotEqual(anon.returncode, 0)
                    self.assertEqual(path.read_bytes(), before)
                    receipt = json.loads(Path(str(self.mapping) + ".receipt.json").read_text())
                    self.assertIn(str(misplaced), {e["path"] for e in receipt["errors"]})
                misplaced.unlink()

    def test_mixed_session_requires_explicit_series_mode(self):
        self.image(name="01_MR.dcm")
        second = self.image(name="02_CT.dcm")
        ds = pydicom.dcmread(second)
        ds.Modality = "CT"
        ds.SeriesInstanceUID = pydicom.uid.generate_uid()
        ds.save_as(second)
        out = self.root / "metadata.csv"
        res = self.run_tool("extract_dicom_metadata.py", self.dicom, out)
        self.assertNotEqual(res.returncode, 0)
        res = self.run_tool("extract_dicom_metadata.py", self.dicom, out, "--per-series")
        self.assertEqual(res.returncode, 0, res.stderr)
        rows = self.read_rows(out)
        self.assertEqual(len(rows), 2)
        self.assertEqual({r["modality"] for r in rows}, {"CT", "MR"})
        self.assertTrue(all(r["series_uid"] for r in rows))


if __name__ == "__main__":
    unittest.main()
