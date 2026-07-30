#!/usr/bin/env python3
"""Static and fixture validation for the stage-two CUT&Tag DSL2 handoff."""

from __future__ import annotations

import csv
import gzip
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
CSV_FILE = REPO / "tests/data/samplesheet.csv"
RUN_NF = REPO / "run.nf"


def check(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)
    print(f"PASS: {message}")


def validate_csv() -> None:
    with CSV_FILE.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        required = {
            "id",
            "role",
            "group",
            "replicate",
            "control_id",
            "fastq_1",
            "fastq_2",
            "peak_caller",
        }
        check(reader.fieldnames is not None, "CSV has a header")
        missing = required.difference(reader.fieldnames or [])
        check(not missing, f"CSV contains required columns ({', '.join(sorted(required))})")
        rows = list(reader)

    check(len(rows) == 3, "CSV fixture contains one control and two treatments")
    ids = [row["id"].strip() for row in rows]
    check(len(ids) == len(set(ids)), "CSV sample IDs are unique")

    controls = {row["id"].strip() for row in rows if row["role"].strip().lower() == "control"}
    treatments = [row for row in rows if row["role"].strip().lower() == "sample"]
    check(len(controls) == 1, "CSV fixture contains exactly one control")
    check(len(treatments) == 2, "CSV fixture contains exactly two treatments")
    check(
        all(row["control_id"].strip() in controls for row in treatments),
        "Every treatment control_id resolves to a CSV control",
    )

    replicates: dict[str, list[int]] = defaultdict(list)
    for row in treatments:
        replicates[row["group"].strip()].append(int(row["replicate"]))
    check(
        all(len(values) == len(set(values)) for values in replicates.values()),
        "Replicate numbers are unique within each treatment group",
    )
    check(replicates == {"H3K27ac": [1, 2]}, "CSV fixture defines the expected ordered replicate group")

    pooled_groups = {
        row["group"].strip()
        for row in treatments
        if row["peak_caller"].strip().lower() == "macs2"
        and row.get("pool_replicates", "").strip().lower() in {"true", "yes", "y", "1"}
    }
    pooled_task_count = sum(
        1
        for group in pooled_groups
        if sum(1 for row in treatments if row["group"].strip() == group) >= 2
    )
    idr_task_count = sum(
        1
        for group in pooled_groups
        if sum(1 for row in treatments if row["group"].strip() == group) == 2
    )
    task_counts = {
        "RUN_CONTROL": len(controls),
        "RUN_SAMPLE_WITH_CONTROL": len(treatments),
        "RUN_POOLED_MACS2": pooled_task_count,
        "RUN_IDR": idr_task_count,
        "RUN_POST_PROCESSING": 1,
    }
    check(
        task_counts
        == {
            "RUN_CONTROL": 1,
            "RUN_SAMPLE_WITH_CONTROL": 2,
            "RUN_POOLED_MACS2": 1,
            "RUN_IDR": 1,
            "RUN_POST_PROCESSING": 1,
        },
        "CSV fixture implies the expected six-task workflow graph",
    )

    for row in rows:
        for field in ("fastq_1", "fastq_2"):
            path = (CSV_FILE.parent / row[field].strip()).resolve()
            check(path.is_file(), f"CSV-relative FASTQ exists: {path.relative_to(REPO)}")
            with gzip.open(path, "rb") as handle:
                check(bool(handle.read(1)), f"FASTQ gzip stream is readable: {path.relative_to(REPO)}")


def validate_manifests() -> None:
    expected_counts = {
        REPO / "tests/expected/stub_outputs.txt": 74,
        REPO / "tests/expected/actual_outputs.txt": 53,
    }
    for manifest, expected_count in expected_counts.items():
        paths = [
            line.strip()
            for line in manifest.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        ]
        check(len(paths) == expected_count, f"{manifest.name} contains {expected_count} output paths")
        duplicates = [path for path, count in Counter(paths).items() if count > 1]
        check(not duplicates, f"{manifest.name} contains no duplicate paths")
        check(all(not Path(path).is_absolute() for path in paths), f"{manifest.name} uses only relative paths")


def validate_run_nf() -> None:
    source = RUN_NF.read_text(encoding="utf-8")
    expected_processes = [
        "RUN_CONTROL",
        "RUN_SAMPLE_WITH_CONTROL",
        "RUN_POOLED_MACS2",
        "RUN_IDR",
        "RUN_POST_PROCESSING",
    ]
    found = re.findall(r"(?m)^process\s+([A-Z0-9_]+)\s*\{", source)
    check(found == expected_processes, "run.nf declares the five expected processes in dataflow order")
    check(source.count("\n    stub:\n") == 5, "Every run.nf process defines a stub section")
    check(".splitCsv(header: true, strip: true)" in source, "run.nf parses CSV headers into stripped row maps")
    check("--input must reference a .csv or .csv.gz" in source, "run.nf validates CSV filename suffixes")
    check("csvFile.getFileName().toString().toLowerCase()" in source, "CSV suffix validation uses the portable Java Path filename API")
    check("baseDir.resolve(pathString).normalize().toString()" in source, "CSV-relative FASTQs resolve from the samplesheet parent")
    check("Supply samples with either '--input samplesheet.csv'" in source, "run.nf rejects simultaneous YAML and CSV sample definitions")
    check(source.count(".combine(ch_control_files, by: 0)") == 2, "Control matching is keyed for treatments and pooled groups")
    check(".groupTuple(by: 0)" in source, "Replicates are grouped by group metadata")
    check("left[0].replicate <=> right[0].replicate" in source, "Replicate inputs are sorted numerically")
    check("def ch_records = null" in source, "CSV/YAML record channel has an explicit strict-syntax declaration")

    first_present = source[source.index("def firstPresent"):source.index("def resolveSamplePath")]
    check("for (" not in first_present, "CSV field alias helper avoids unsupported Groovy for loops")

    # Coarse delimiter check after removing comments and quoted blocks. This is
    # not a replacement for `nextflow lint`, but catches accidental truncation.
    scrubbed = re.sub(r"(?s)/\*.*?\*/", "", source)
    scrubbed = re.sub(r"(?m)//.*$", "", scrubbed)
    scrubbed = re.sub(r'(?s)""".*?"""', '""', scrubbed)
    scrubbed = re.sub(r"(?s)'''.*?'''", "''", scrubbed)
    for left, right in (("(", ")"), ("[", "]"), ("{", "}")):
        check(scrubbed.count(left) == scrubbed.count(right), f"run.nf has balanced {left}{right} delimiters")


def validate_nf_tests() -> None:
    stub_test = (REPO / "tests/run_stub.nf.test").read_text(encoding="utf-8")
    actual_test = (REPO / "tests/run_actual.nf.test").read_text(encoding="utf-8")
    check('options "-stub-run"' in stub_test, "Stub nf-test enables Nextflow stub mode")
    check("workflow.trace.succeeded().size() == 6" in stub_test, "Stub nf-test expects six successful tasks")
    check("outputFile.length() == 0" in stub_test, "Stub nf-test requires zero-byte expected outputs")
    check('options "-stub-run"' not in actual_test, "Integration nf-test executes process script blocks")
    check("workflow.trace.succeeded().size() == 6" in actual_test, "Integration nf-test expects six successful tasks")
    check("outputFile.length() > 0" in actual_test, "Integration nf-test requires non-empty expected outputs")
    check("${baseDir}" in stub_test and "${baseDir}" in actual_test, "nf-test fixture paths use the repository base directory")


def validate_scripts() -> None:
    scripts = sorted(
        set(REPO.glob("script/**/*.sh"))
        | set(REPO.glob("tests/**/*.sh"))
        | set(REPO.glob("debug/**/*.sh"))
    )
    check(bool(scripts), "Shell-script inventory is non-empty")
    for script in scripts:
        subprocess.run(["bash", "-n", str(script)], check=True)
    check(True, f"bash -n accepts all {len(scripts)} shell scripts")

    fixture_scripts = sorted((REPO / "tests/fixtures/actual").glob("**/*.sh"))
    check(all(path.stat().st_mode & 0o111 for path in fixture_scripts), "All executable integration fixture wrappers have execute permission")


def main() -> int:
    try:
        validate_csv()
        validate_manifests()
        validate_run_nf()
        validate_nf_tests()
        validate_scripts()
    except (AssertionError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1
    print("PASS: repository static validation completed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
