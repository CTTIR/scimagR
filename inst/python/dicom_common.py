"""Small filesystem helpers shared by the DICOM command-line programs."""

import csv
import json
import os
import tempfile
from pathlib import Path

import pydicom

SIDECAR_SUFFIXES = {".json", ".txt", ".csv", ".tsv", ".bval", ".bvec", ".xml",
                    ".log", ".md", ".png", ".jpg", ".jpeg", ".pdf"}
DOCUMENTATION_NAMES = {"license", "licence", "copying", "readme",
                       "copying.lesser", "license-mit", "license-apache"}
DOCUMENTATION_SUFFIXES = {".txt", ".md", ".markdown", ".rst", ".text",
                          ".html", ".htm"}


def is_documentation(path):
    """Recognise conventional documentation names without hiding DICOM names."""
    name = path.name.lower()
    if path.suffix.lower() in DOCUMENTATION_SUFFIXES:
        name = path.stem.lower()
    return name in DOCUMENTATION_NAMES


def is_within(path, root):
    try:
        Path(path).relative_to(root)
        return True
    except ValueError:
        return False


def atomic_write(path, writer, private=False):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(prefix=".scimagr-", dir=path.parent)
    try:
        with os.fdopen(descriptor, "w", newline="", encoding="utf-8") as handle:
            writer(handle)
            handle.flush()
            os.fsync(handle.fileno())
        if private:
            os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def write_json(path, value):
    atomic_write(path, lambda handle: json.dump(value, handle, indent=2), private=True)


def write_csv(path, rows, fields, private=False):
    def write(handle):
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    atomic_write(path, write, private=private)


def scan_dicom(directory):
    """Return readable DICOM paths, ignored sidecars and explicit failures."""
    found, ignored, errors = [], [], []

    def traversal_error(error):
        errors.append({"path": str(error.filename or directory),
                       "error": f"Cannot traverse DICOM directory: {error}"})

    for current, dirs, files in os.walk(directory, followlinks=False,
                                         onerror=traversal_error):
        dirs.sort()
        for name in list(dirs):
            path = Path(current) / name
            if path.is_symlink():
                errors.append({"path": str(path), "error": "Symlink directories are not followed"})
                dirs.remove(name)
        for name in sorted(files):
            path = Path(current) / name
            if path.is_symlink():
                errors.append({"path": str(path), "error": "Symlink files are not processed"})
                continue
            if (path.suffix.lower() in SIDECAR_SUFFIXES or name == ".DS_Store"
                    or is_documentation(path)):
                ignored.append(str(path))
                continue
            try:
                ds = pydicom.dcmread(path, stop_before_pixels=True)
                if not getattr(ds, "SOPClassUID", None):
                    raise ValueError("Missing SOPClassUID")
                found.append(path)
            except Exception as error:
                errors.append({"path": str(path), "error": str(error)})
    return found, ignored, errors
