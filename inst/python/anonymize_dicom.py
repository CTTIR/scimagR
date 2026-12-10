#!/usr/bin/env python3
"""Apply a limited, explicit DICOM header pseudonymisation policy.

Dates, UIDs, free text outside the named tags, folder names and pixel data are
retained. This is not a DICOM PS3.15 confidentiality-profile implementation.
Without --output-dir, source DICOM files are changed in place.
"""

import argparse
import csv
import os
import re
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

import pydicom

sys.dont_write_bytecode = True
from dicom_common import is_within, scan_dicom, write_csv, write_json

TAGS_TO_REMOVE = (
    "PatientName", "PatientBirthDate", "PatientAddress", "PatientTelephoneNumbers",
    "ReferringPhysicianName", "InstitutionName", "InstitutionAddress",
    "InstitutionalDepartmentName", "PhysiciansOfRecord", "PerformingPhysicianName",
    "OperatorsName",
)


def scrub_dataset(ds, anon_id, root=False):
    for name in TAGS_TO_REMOVE:
        if name in ds:
            setattr(ds, name, "")
    if root or "PatientID" in ds:
        ds.PatientID = anon_id
    for element in list(ds):
        if element.VR == "SQ":
            for item in element.value:
                scrub_dataset(item, anon_id)
    ds.remove_private_tags()


def verify_dataset(ds, anon_id):
    for element in ds.iterall():
        if element.tag.is_private:
            raise ValueError("Private tag remains after pseudonymisation")
        if element.keyword in TAGS_TO_REMOVE and str(element.value):
            raise ValueError(f"Targeted identifying tag remains: {element.keyword}")
        if element.keyword == "PatientID" and str(element.value) != anon_id:
            raise ValueError("PatientID replacement did not persist")


def anonymize_file(source, destination, anon_id):
    ds = pydicom.dcmread(source)
    pixels = getattr(ds, "PixelData", None)
    scrub_dataset(ds, anon_id, root=True)
    ds.PatientIdentityRemoved = "YES"
    ds.DeidentificationMethod = "scimagR limited header pseudonymisation"
    destination.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(prefix=".scimagr-", dir=destination.parent)
    os.close(descriptor)
    try:
        ds.save_as(temporary)
        result = pydicom.dcmread(temporary)
        verify_dataset(result, anon_id)
        if getattr(result, "PixelData", None) != pixels:
            raise ValueError("Pixel data changed during header rewriting")
        if source == destination:
            os.chmod(temporary, source.stat().st_mode & 0o777)
        os.replace(temporary, destination)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def read_mapping(path, prefix):
    mapping = {}
    if path.exists():
        with path.open(newline="", encoding="utf-8-sig") as handle:
            reader = csv.DictReader(handle)
            if reader.fieldnames != ["original_id", "anon_id"]:
                raise ValueError("Mapping must have original_id and anon_id columns")
            for row in reader:
                original, anon = row["original_id"], row["anon_id"]
                if not original or original in mapping or anon in mapping.values():
                    raise ValueError("Mapping must contain unique original and anonymised IDs")
                if not re.fullmatch(re.escape(prefix) + r"[0-9]{3,}", anon or ""):
                    raise ValueError("Existing mapping does not match the requested prefix")
                mapping[original] = anon
    return mapping


def run(args):
    raw = Path(args.dicom_root).resolve()
    mapping_file = Path(args.mapping_csv).resolve()
    output = Path(args.output_dir).resolve() if args.output_dir else raw
    if not raw.is_dir():
        raise ValueError(f"DICOM directory not found: {raw}")
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]*", args.prefix):
        raise ValueError("Prefix must begin with a letter and contain only letters, digits, _ or -")
    if is_within(mapping_file, raw) or is_within(mapping_file, output):
        raise ValueError("Store the mapping outside the source and output DICOM trees")
    if args.output_dir and (raw == output or is_within(raw, output) or is_within(output, raw)):
        raise ValueError("Copy-mode output and source directories must be disjoint")
    mapping_file.parent.mkdir(parents=True, exist_ok=True)
    lock = Path(str(mapping_file) + ".lock")
    lock.mkdir()  # An existing lock requires explicit inspection, not silent takeover.
    receipt_file = Path(str(mapping_file) + ".receipt.json")
    receipt = {"status": "failed", "processed": 0, "failed": 0,
               "files": [], "ignored": [], "errors": [], "mode": "copy" if args.output_dir else "in-place"}
    try:
        mapping = read_mapping(mapping_file, args.prefix)
        counter = max([int(value[len(args.prefix):]) for value in mapping.values()] or [0]) + 1
        work = []
        paths, ignored, errors = scan_dicom(raw)
        receipt["ignored"].extend(ignored)
        receipt["errors"].extend(errors)
        patient_paths = defaultdict(list)
        for path in paths:
            parts = path.relative_to(raw).parts
            if len(parts) < 2:
                receipt["errors"].append({
                    "path": str(path),
                    "error": "Misplaced DICOM: expected <patient>/<file> or nested patient directories",
                })
            else:
                patient_paths[parts[0]].append(path)
        for patient in sorted(raw.iterdir()):
            if patient.is_symlink():
                raise ValueError(f"Symlink patient directory is not supported: {patient}")
            if not patient.is_dir():
                continue
            paths = patient_paths[patient.name]
            if not paths:
                receipt["errors"].append({"path": str(patient), "error": "No readable DICOM files"})
            if patient.name not in mapping:
                mapping[patient.name] = f"{args.prefix}{counter:03d}"
                counter += 1
            for source in paths:
                destination = output / source.relative_to(raw)
                if not is_within(destination.resolve(), output):
                    receipt["errors"].append({"path": str(destination), "error": "Output escapes its root through a symlink"})
                if args.output_dir and destination.exists():
                    receipt["errors"].append({"path": str(destination), "error": "Copy-mode output already exists"})
                # Read full data before any mutation, not just a header probe.
                try:
                    pydicom.dcmread(source)
                except Exception as error:
                    receipt["errors"].append({"path": str(source), "error": str(error)})
                work.append((source, destination, mapping[patient.name]))
        if not work:
            receipt["errors"].append({"path": str(raw), "error": "No DICOM files to process"})
        if receipt["errors"]:
            raise ValueError("DICOM preflight failed; source files were not changed")
        # Reserve stable IDs before the first image mutation so interrupted runs can resume.
        write_csv(mapping_file, [{"original_id": key, "anon_id": value}
                                for key, value in mapping.items()],
                  ["original_id", "anon_id"], private=True)
        receipt["status"] = "running"
        write_json(receipt_file, receipt)
        for source, destination, anon_id in work:
            try:
                anonymize_file(source, destination, anon_id)
                receipt["processed"] += 1
                receipt["files"].append({"source": str(source), "output": str(destination), "status": "complete"})
            except Exception as error:
                receipt["errors"].append({"path": str(source), "error": str(error)})
                raise
        receipt["status"] = "complete"
        print(f"Header pseudonymisation complete: {receipt['processed']} DICOM files; mapping {mapping_file}")
    except Exception as error:
        if not receipt["errors"]:
            receipt["errors"].append({"path": str(raw), "error": str(error)})
        raise
    finally:
        receipt["failed"] = len(receipt["errors"])
        if receipt["status"] != "complete":
            receipt["status"] = "failed"
        try:
            write_json(receipt_file, receipt)
        finally:
            lock.rmdir()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dicom_root")
    parser.add_argument("mapping_csv")
    parser.add_argument("prefix", nargs="?", default="SCI")
    parser.add_argument("--output-dir")
    try:
        run(parser.parse_args())
    except Exception as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
