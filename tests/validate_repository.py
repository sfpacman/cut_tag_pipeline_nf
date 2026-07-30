#!/usr/bin/env python3
"""Static and executable-fixture validation for CUT&Tag DSL2 Stage 3."""

from __future__ import annotations

import csv
import gzip
import re
import subprocess
import sys
import tempfile
from collections import Counter, defaultdict
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parents[1]
CSV_FILE = REPO / "tests/data/samplesheet.csv"
RUN_NF = REPO / "run.nf"
NEXTFLOW_CONFIG = REPO / "nextflow.config"


def check(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)
    print(f"PASS: {message}")


def non_comment_lines(path: Path) -> list[str]:
    return [
        line.strip()
        for line in path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]


def is_safe_relative_path(value: object) -> bool:
    path = str(value).replace("\\", "/").strip()
    if not path or path.startswith("/") or re.match(r"^[A-Za-z]:/", path):
        return False
    return all(segment not in {"", ".", ".."} for segment in path.split("/"))


def shell_call_options(path: Path) -> list[tuple[str, set[str]]]:
    """Return quoted `bash .../wrapper.sh` calls and the named options passed."""
    lines = path.read_text(encoding="utf-8").splitlines()
    calls: list[tuple[str, set[str]]] = []
    for index, line in enumerate(lines):
        match = re.search(r'bash\s+"[^"]*/([^"/]+\.sh)"', line)
        if match is None:
            continue

        block = [line]
        cursor = index
        while block[-1].rstrip().endswith("\\") and cursor + 1 < len(lines):
            cursor += 1
            block.append(lines[cursor])
        options = set(re.findall(r"--[A-Za-z0-9-]+", "\n".join(block)))
        calls.append((match.group(1), options))
    return calls


def accepted_shell_options(path: Path) -> set[str]:
    source = path.read_text(encoding="utf-8")
    return set(re.findall(r"(?m)^\s*(--[A-Za-z0-9-]+)\)", source))


def validate_yaml_examples() -> None:
    yaml_files = [
        REPO / "config/run.example.yaml",
        REPO / "config/run.stub.yaml",
        REPO / "config/output.custom.example.yaml",
    ]
    documents: dict[Path, dict[str, object]] = {}
    for path in yaml_files:
        loaded = yaml.safe_load(path.read_text(encoding="utf-8"))
        check(isinstance(loaded, dict), f"{path.name} parses as a YAML mapping")
        documents[path] = loaded

        for section in ("output_layout", "reference"):
            values = loaded.get(section, {})
            check(isinstance(values, dict), f"{path.name} {section} is a mapping when present")
            check(
                all(is_safe_relative_path(value) for value in values.values()),
                f"{path.name} {section} values are safe relative paths",
            )

        naming = loaded.get("output_naming", {})
        check(isinstance(naming, dict), f"{path.name} output_naming is a mapping when present")
        check(
            all("/" not in str(value) and "\\" not in str(value) for value in naming.values()),
            f"{path.name} output_naming values are filenames rather than paths",
        )

    custom = documents[REPO / "config/output.custom.example.yaml"]
    custom_layout = custom["output_layout"]
    custom_naming = custom["output_naming"]
    check("{sample}" in str(custom_layout["sample_dir"]), "Custom sample directory includes {sample}")
    check("{group}" in str(custom_layout["group_dir"]), "Custom group directory includes {group}")
    check("{sample}" in str(custom_naming["alignment_stem"]), "Custom alignment stem includes {sample}")

    for path in (REPO / "config/run.example.yaml", REPO / "config/run.stub.yaml"):
        samples = documents[path].get("samples")
        check(isinstance(samples, list) and samples, f"{path.name} contains a non-empty samples list")
        ids = {str(sample["id"]) for sample in samples}
        controls = {str(sample["id"]) for sample in samples if sample.get("role") == "control"}
        treatments = [sample for sample in samples if sample.get("role") == "sample"]
        check(len(ids) == len(samples), f"{path.name} sample IDs are unique")
        check(bool(controls), f"{path.name} defines at least one control")
        check(
            all(str(sample.get("control_id")) in controls for sample in treatments),
            f"{path.name} treatment control IDs resolve",
        )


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
    check(controls == {"IgG_rep1"}, "CSV fixture contains the expected control")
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
    check(replicates == {"H3K27ac": [1, 2]}, "CSV fixture defines the expected replicate group")

    task_counts = {
        "RUN_CONTROL": len(controls),
        "RUN_SAMPLE_WITH_CONTROL": len(treatments),
        "RUN_POOLED_MACS2": 1,
        "RUN_IDR": 1,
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
    subprocess.run([sys.executable, str(REPO / "tests/generate_expected_manifests.py")], check=True)
    expected_counts = {
        REPO / "tests/expected/stub_outputs.txt": 97,
        REPO / "tests/expected/actual_outputs.txt": 105,
    }
    for manifest, expected_count in expected_counts.items():
        paths = non_comment_lines(manifest)
        check(len(paths) == expected_count, f"{manifest.name} contains {expected_count} output paths")
        duplicates = [path for path, count in Counter(paths).items() if count > 1]
        check(not duplicates, f"{manifest.name} contains no duplicate paths")
        check(all(not Path(path).is_absolute() for path in paths), f"{manifest.name} uses only relative paths")
        check(
            all(path.startswith(("artifacts/", "reports/")) for path in paths),
            f"{manifest.name} exercises the non-default output roots",
        )


def validate_config_contract() -> None:
    source = NEXTFLOW_CONFIG.read_text(encoding="utf-8")
    for section in (
        "output_layout_defaults",
        "output_naming_defaults",
        "reference_defaults",
        "runtime_defaults",
    ):
        check(f"{section} = [" in source, f"nextflow.config defines canonical {section}")
    for section in ("output_layout", "output_naming", "reference", "runtime"):
        check(re.search(rf"(?m)^\s*{section}\s*=\s*\[:\]\s*$", source) is not None,
              f"nextflow.config exposes {section} as an override map")
    check("version         = '0.3.0dev'" in source, "Nextflow manifest identifies Stage 3")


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
    check("normaliseSamples(rawRows, defaults)" in source, "CSV and YAML records share metadata normalization")
    check("mergeContractSection" in source, "run.nf merges configured defaults with per-run overrides")
    check("params.output_layout_defaults" in source, "run.nf reads layout defaults from configuration")
    check("params.output_naming_defaults" in source, "run.nf reads naming defaults from configuration")
    check("sampleContractText" in source, "run.nf materializes a per-sample output contract")
    check("entries['runtime.threads'] = threads.toString()" in source,
          "sample contracts capture the process CPU allocation")
    check("output_layout.sample_dir must contain the '{sample}' placeholder" in source,
          "run.nf requires sample-specific output roots")
    check("output_layout.group_dir must contain the '{group}' placeholder" in source,
          "run.nf requires group-specific output roots")
    check("flattenedSampleOutputs" in source,
          "run.nf rejects final-result filenames that are not sample-specific")

    for forbidden in (
        "alignment/bam",
        "alignment/bed",
        "peak_calling/",
        "post_processing/sample_results",
        "post_processing/final_results",
        "/media/",
        "/home/",
        "GRCh38",
        "hg38",
    ):
        check(forbidden not in source, f"run.nf does not hard-code '{forbidden}'")

    check(
        'sample_dir.resolve("' not in source and "sample_dir.resolve('" not in source,
        "run.nf resolves sample outputs from metadata rather than directory literals",
    )
    check(source.count(".combine(ch_control_files, by: 0)") == 2,
          "Control matching remains keyed for treatments and pooled groups")
    check(".groupTuple(by: 0)" in source, "Replicates remain grouped by normalized group metadata")
    check("left[0].replicate <=> right[0].replicate" in source, "Replicate inputs remain numerically ordered")
    check("--contract \"${contractPath}\"" in source, "Sample processes pass the generated contract explicitly")
    check("--output-peak \"${meta.output.root_dir}/${meta.output.files.pooled_peak}\"" in source,
          "Pooled peak paths come from group metadata")
    check("--contract-name \"${run_output.contract_name}\"" in source,
          "Post-processing discovers sample outputs through contracts")
    check(source.count("saveAs: { ignored -> meta.output.root_dir }") == 2,
          "Control and treatment directory publishing preserves configured sample roots")
    check(source.count("java.nio.file.Paths.get(filename.toString()).getFileName().toString()") == 2,
          "Pooled and IDR publishing retain both filenames under the configured group root")
    check(source.count('"${meta.output.root_dir}/${basename}"') == 2,
          "Pooled and IDR saveAs closures return full configured relative paths")
    check("saveAs: { ignored -> run_output.postprocess_root }" in source,
          "Post-processing publishing preserves a nested configured root path")

    # Coarse delimiter check after removing comments and quoted script blocks.
    # This supplements, but does not replace, Nextflow parser execution.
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
    check("expected.size() == 97" in stub_test, "Stub nf-test checks the 97-path contract")
    check("outputFile.length() == 0" in stub_test, "Stub nf-test requires zero-byte process outputs")
    check("contract.length() > 0" in stub_test, "Stub nf-test requires a non-empty contract file")
    check('options "-stub-run"' not in actual_test, "Integration nf-test executes process script blocks")
    check("workflow.trace.succeeded().size() == 6" in actual_test,
          "Integration nf-test expects six successful tasks")
    check("expected.size() == 105" in actual_test, "Integration nf-test checks the 105-path contract")
    check("outputFile.length() > 0" in actual_test,
          "Integration nf-test requires non-empty expected outputs")
    check("mapping/bam" in stub_test and "mapping/bam" in actual_test,
          "Both nf-tests use a non-default BAM directory")
    check("testref" in stub_test and "testref" in actual_test,
          "Both nf-tests use a non-default genome token")
    check("samples/IgG_rep1/alignment/bam" in stub_test,
          "Stub nf-test asserts the legacy path is absent")
    check("samples/H3K27ac_rep1/alignment/bam" in actual_test,
          "Integration nf-test asserts the legacy path is absent")


def validate_scripts() -> None:
    scripts = sorted(set(REPO.glob("script/**/*.sh")) | set(REPO.glob("tests/**/*.sh")))
    check(bool(scripts), "Shell-script inventory is non-empty")
    for script in scripts:
        subprocess.run(["bash", "-n", str(script)], check=True)
    check(True, f"bash -n accepts all {len(scripts)} shell scripts")

    public_wrappers = [
        path
        for path in sorted(REPO.glob("script/**/*.sh"))
        if path.name not in {"output_contract.sh", "get_fragmentLen.sh"}
    ]
    check(all(path.stat().st_mode & 0o111 for path in public_wrappers),
          "All public shell wrappers have execute permission")
    for wrapper in public_wrappers:
        result = subprocess.run(
            ["bash", str(wrapper), "--help"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        check(result.returncode == 0, f"{wrapper.relative_to(REPO)} accepts --help")

    active_sources = [RUN_NF]
    active_sources.extend(sorted(REPO.glob("script/**/*")))
    forbidden_machine_paths = re.compile(r"/(?:media|home|mnt|scratch|data)[A-Za-z0-9_./-]*")
    violations: list[str] = []
    for path in active_sources:
        if not path.is_file() or path.suffix not in {".nf", ".sh", ".R"}:
            continue
        text = path.read_text(encoding="utf-8")
        if forbidden_machine_paths.search(text):
            violations.append(str(path.relative_to(REPO)))
    check(not violations, "Active workflow and scripts contain no machine-specific absolute paths")

    shell_sources = "\n".join(path.read_text(encoding="utf-8") for path in REPO.glob("script/**/*.sh"))
    for forbidden in (
        "alignment/bam",
        "alignment/bed",
        "peak_calling/macs2",
        "peak_calling/SEACR",
        "trimmed_reads",
        "post_processing/sample_results",
        "hg38",
        "GRCh38",
    ):
        check(forbidden not in shell_sources, f"Shell scripts do not embed the legacy layout '{forbidden}'")

    run_cut_tag = (REPO / "script/main/run_cut_tag.sh").read_text(encoding="utf-8")
    check("--contract FILE" in run_cut_tag, "run_cut_tag.sh exposes the contract interface")
    check("contract_output_path" in run_cut_tag, "run_cut_tag.sh resolves outputs from the contract")
    check("reference.bowtie2_index" in run_cut_tag, "run_cut_tag.sh resolves references from the contract")

    named_interfaces = {
        "script/main/run_cut_tag.sh": ("--contract", "--output-root"),
        "script/main/run_fastqc.sh": ("--fastq", "--output-html"),
        "script/main/align_genome.sh": ("--output-bam", "--index-prefix"),
        "script/main/run_trimmomatic.sh": ("--r1-paired", "--adapters"),
        "script/main/run_picard_duplicates.sh": ("--sorted-bam", "--metrics"),
        "script/main/filter_bam.sh": ("--filtered-bam", "--min-mapq"),
        "script/main/get_CPM.sh": ("--output-bigwig", "--effective-genome-size"),
        "script/main/convert_file.sh": ("--output-bedgraph", "--chrom-sizes"),
        "script/main/run_macs2.sh": ("--output-peak", "--genome-size"),
        "script/main/run_seacr.sh": ("--output-peak", "--sample-bedgraph"),
        "script/main/run_homer.sh": ("--control-bam", "--output-peak"),
        "script/main/run_spp.sh": ("--output-peak", "--output-summary"),
        "script/main/run_peak_calling.sh": ("--peak-caller", "--output-peak"),
        "script/main/run_spike_in.sh": ("--contract", "--output-root"),
        "script/main/run_rose2.sh": ("--output-dir", "--genome"),
        "script/main/run_coltron.sh": ("--output-dir", "--enhancer-file"),
        "script/main/scaling_factor/align_spike-in_genome.sh": ("--output-bam", "--index-prefix"),
        "script/pooled_sample_processing/pooled_run_macs2.sh": ("--output-peak", "--replicate-bam"),
        "script/pooled_sample_processing/run_idr.sh": ("--output-summary", "--replicate-peak"),
        "script/post_processing/run_QC.sh": ("--contract-name", "--root-result-dir"),
        "script/post_processing/symlink_final_result.sh": ("--contract-name", "--final-result-dir"),
    }
    for relative, required_options in named_interfaces.items():
        text = (REPO / relative).read_text(encoding="utf-8")
        check(all(option in text for option in required_options), f"{relative} uses explicit named paths")

    wrapper_by_name: dict[str, Path] = {}
    for relative in named_interfaces:
        wrapper = REPO / relative
        check(wrapper.name not in wrapper_by_name,
              f"Public wrapper basename is unique: {wrapper.name}")
        wrapper_by_name[wrapper.name] = wrapper

    callers = [
        RUN_NF,
        REPO / "script/main/run_cut_tag.sh",
        REPO / "script/main/run_peak_calling.sh",
        REPO / "script/main/run_spike_in.sh",
    ]
    checked_calls = 0
    for caller in callers:
        for callee_name, passed_options in shell_call_options(caller):
            if callee_name not in wrapper_by_name:
                continue
            accepted = accepted_shell_options(wrapper_by_name[callee_name])
            unknown = sorted(passed_options.difference(accepted))
            check(
                not unknown,
                f"{caller.relative_to(REPO)} passes only accepted options to {callee_name}",
            )
            checked_calls += 1
    check(checked_calls >= 20,
          "Workflow and dispatcher call sites were checked against wrapper option parsers")

    r_qc = (REPO / "script/post_processing/QC/parse_QC_summary.R").read_text(encoding="utf-8")
    check("hg38" not in r_qc and "GRCh38" not in r_qc,
          "QC column names are genome-agnostic")

    fixture_scripts = sorted((REPO / "tests/fixtures/actual").glob("**/*.sh"))
    check(all(path.stat().st_mode & 0o111 for path in fixture_scripts),
          "All executable integration fixture wrappers have execute permission")
    check((REPO / "tests/write_fixture_contract.py").stat().st_mode & 0o111,
          "Fixture contract writer has execute permission")

    with tempfile.TemporaryDirectory(prefix="cut-tag-contract-validation.") as temp_dir:
        contract = Path(temp_dir) / "contract.tsv"
        subprocess.run(
            [
                sys.executable,
                str(REPO / "tests/write_fixture_contract.py"),
                "--output", str(contract),
                "--sample", "validation_sample",
                "--role", "sample",
                "--group", "validation_group",
                "--replicate", "1",
                "--peak-caller", "macs2",
                "--ref-dir", str(REPO / "debug/stub/ref"),
            ],
            check=True,
        )
        entries = dict(
            line.rstrip("\n").split("\t", 1)
            for line in contract.read_text(encoding="utf-8").splitlines()
        )
        required_contract_keys = {
            "runtime.threads",
            "reference.adapters",
            "reference.bowtie2_index",
            "reference.target_bed",
            "reference.chrom_sizes",
            "reference.spikein_index",
            "file.filtered_bam",
            "file.macs2_peak",
        }
        check(required_contract_keys.issubset(entries),
              "Executable fixture contract uses the production contract schema")


def main() -> int:
    try:
        validate_csv()
        validate_yaml_examples()
        validate_manifests()
        validate_config_contract()
        validate_run_nf()
        validate_nf_tests()
        validate_scripts()
    except (AssertionError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1
    print("PASS: Stage 3 repository static validation completed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
