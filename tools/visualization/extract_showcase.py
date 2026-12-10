"""Export public, path-free case measures from scimagR's verified cohort evaluation."""

import argparse
import csv
import json
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def write_table(path, rows):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "evaluation", type=Path, help="Directory holding per-case.json and component tables"
    )
    parser.add_argument("--output", type=Path, default=REPO / "inst/extdata/showcase")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    records = json.loads((args.evaluation / "per-case.json").read_text())
    agreement = []
    for case in records:
        if case["cohort"] not in ("structural", "postoperative"):
            continue
        if not case["input_matches_acquisition"] or not case["reference_matches_acquisition"]:
            raise ValueError("Source acquisition hash mismatch")
        postop = case["cohort"] == "postoperative"
        secondary = "secondary_dice" in case
        prefix = "secondary_" if secondary else ""
        subject = case["pat_id"].split("_")[1] if postop else case["pat_id"].split("_")[-1]
        agreement.append(
            dict(
                dataset=case["dataset"],
                subject=subject,
                session=case["session"],
                stratum="postoperative_derived"
                if postop
                else ("manual_secondary" if secondary else "manual_primary"),
                reference_type="SCT and RBF fusion" if postop else "historical manual",
                grid_method="nearest-neighbour reference resampling"
                if secondary
                else "aligned after lossless reorientation",
                dice_full=case[prefix + "dice"],
                dice_reference_slab=case[prefix + "dice_reference_slab"],
                reference_mm_assumed=case["assumed_reference_mm"],
            )
        )
    with (args.evaluation / "postoperative-lesion-components.csv").open(newline="") as handle:
        components = [
            dict(
                subject=r["pat_id"].split("_")[1],
                component_id=r["label"],
                volume_mm3=r["volume [mm3]"],
            )
            for r in csv.DictReader(handle)
        ]
    if len(agreement) != 18 or len(components) != 9:
        raise ValueError("Unexpected cohort denominator")
    write_table(args.output / "cord-agreement.csv", agreement)
    write_table(args.output / "lesion-components.csv", components)
    images = [
        dict(
            subject=r["pat_id"].split("_")[1],
            input_sha256=r["input_sha256"],
            cord_sha256=r["prediction_sha256"],
            lesion_sha256=r["lesion_sha256"],
        )
        for r in records
        if r["cohort"] == "sci"
    ]
    write_table(args.output / "mri-sources.csv", images)


if __name__ == "__main__":
    main()
