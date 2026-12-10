#!/usr/bin/env python3
"""Extract checked metadata from <patient>/<session>/ DICOM directories.

Default: one row per session, rejecting different dates or modalities. Use
--per-series for one row per SeriesInstanceUID. No PatientID header is exported.
"""

import argparse
import sys
from collections import defaultdict
from pathlib import Path

import pydicom

sys.dont_write_bytecode = True
from dicom_common import is_within, scan_dicom, write_csv, write_json

FIELDS = [
    ("StudyDate", "study_date"), ("Modality", "modality"),
    ("SeriesDescription", "series_description"),
    ("MagneticFieldStrength", "field_strength"), ("Manufacturer", "manufacturer"),
    ("ManufacturerModelName", "scanner_model"), ("SliceThickness", "slice_thickness"),
    ("PixelSpacing", "pixel_spacing"), ("Rows", "rows"), ("Columns", "columns"),
    ("InstitutionName", "institution"),
]


def extract_metadata(path, patient, session):
    ds = pydicom.dcmread(path, stop_before_pixels=True)
    row = {"pat_id": patient, "session": session, "dcm_path": str(path),
           "series_uid": str(getattr(ds, "SeriesInstanceUID", "")),
           "study_uid": str(getattr(ds, "StudyInstanceUID", ""))}
    for tag, field in FIELDS:
        value = getattr(ds, tag, "")
        if tag == "PixelSpacing" and not isinstance(value, str):
            value = "x".join(str(item) for item in value)
        elif tag == "StudyDate" and len(str(value)) == 8:
            value = str(value)
            value = f"{value[:4]}-{value[4:6]}-{value[6:8]}"
        row[field] = str(value)
    return row


def aggregate(rows, per_series):
    result = dict(rows[0])
    mixed = []
    for field in [value for _, value in FIELDS] + ["series_uid", "study_uid"]:
        values = sorted({row[field] for row in rows})
        if len(values) > 1:
            if field in {"study_date", "modality", "study_uid"}:
                raise ValueError(f"Conflicting {field} in a {'series' if per_series else 'session'}; use explicit series organisation")
            result[field] = " | ".join(values) if field == "series_description" else ""
            mixed.append(field)
    result["n_instances"] = len(rows)
    result["n_series"] = len({row["series_uid"] for row in rows})
    result["mixed_fields"] = ",".join(mixed)
    return result


def run(args):
    root = Path(args.dicom_root).resolve()
    output = Path(args.output_csv).resolve()
    if not root.is_dir():
        raise ValueError(f"DICOM directory not found: {root}")
    if is_within(output, root):
        raise ValueError("Metadata output must be outside the raw DICOM tree")
    receipt = {"status": "failed", "sessions": 0, "rows": 0, "ignored": [], "errors": []}
    try:
        rows = []
        paths, ignored, errors = scan_dicom(root)
        receipt["ignored"].extend(ignored)
        receipt["errors"].extend(errors)
        session_paths = defaultdict(list)
        for path in paths:
            parts = path.relative_to(root).parts
            if len(parts) < 3:
                receipt["errors"].append({
                    "path": str(path),
                    "error": "Misplaced DICOM: expected <patient>/<session>/<file>",
                })
            else:
                session_paths[(parts[0], parts[1])].append(path)
        for patient in sorted(root.iterdir()):
            if patient.is_symlink():
                raise ValueError(f"Symlink patient directory is not supported: {patient}")
            if not patient.is_dir():
                continue
            for session in sorted(patient.iterdir()):
                if session.is_symlink():
                    raise ValueError(f"Symlink session directory is not supported: {session}")
                if not session.is_dir():
                    continue
                receipt["sessions"] += 1
                paths = session_paths[(patient.name, session.name)]
                if not paths:
                    receipt["errors"].append({"path": str(session), "error": "No readable DICOM files"})
                    continue
                groups = defaultdict(list)
                for path in paths:
                    try:
                        row = extract_metadata(path, patient.name, session.name)
                        if args.per_series and not row["series_uid"]:
                            raise ValueError("Missing SeriesInstanceUID")
                        key = row["series_uid"] if args.per_series else "session"
                        groups[key].append(row)
                    except Exception as error:
                        receipt["errors"].append({"path": str(path), "error": str(error)})
                for key in sorted(groups):
                    try:
                        rows.append(aggregate(groups[key], args.per_series))
                    except Exception as error:
                        receipt["errors"].append({"path": str(session), "error": str(error)})
        if not rows:
            receipt["errors"].append({"path": str(root), "error": "No DICOM metadata extracted"})
        if receipt["errors"]:
            raise ValueError("Metadata extraction failed for one or more sessions; previous output preserved")
        fields = ["pat_id", "session", "dcm_path"] + [field for _, field in FIELDS]
        fields += ["series_uid", "study_uid", "n_instances", "n_series", "mixed_fields"]
        write_csv(output, rows, fields)
        receipt["status"] = "complete"
        receipt["rows"] = len(rows)
        print(f"Metadata saved to {output} ({len(rows)} rows; {receipt['sessions']} sessions)")
    except Exception as error:
        if not receipt["errors"]:
            receipt["errors"].append({"path": str(root), "error": str(error)})
        raise
    finally:
        write_json(str(output) + ".receipt.json", receipt)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dicom_root")
    parser.add_argument("output_csv")
    parser.add_argument("--per-series", action="store_true")
    try:
        run(parser.parse_args())
    except Exception as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
