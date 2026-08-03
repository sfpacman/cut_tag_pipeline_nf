#!/usr/bin/env python3
"""Static and executable-fixture validation for CUT&Tag DSL2 Stage 3."""

from __future__ import annotations

import csv
import gzip
import os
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
CONTAINER_CONFIG = REPO / "conf/containers.config"
CONTAINER_DEFINITION = REPO / "containers/cut_tag_pipeline.def"
CONTAINER_ENVIRONMENT = REPO / "containers/environment.yml"
CONTAINER_DOCUMENTATION = REPO / "containers/README.md"


class ValidationFailure(RuntimeError):
    """Raised when a repository invariant is not satisfied."""


def check(condition: bool, message: str) -> None:
    if not condition:
        raise ValidationFailure(message)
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


def tracked_paths() -> list[Path]:
    """Return tracked worktree paths, falling back to a source-tree walk."""

    git_dir = REPO / ".git"
    if git_dir.exists():
        result = subprocess.run(
            ["git", "ls-files", "-z"],
            cwd=REPO,
            check=True,
            capture_output=True,
        )
        return [
            REPO / raw_path.decode("utf-8")
            for raw_path in result.stdout.split(b"\0")
            if raw_path
        ]

    ignored_roots = {
        ".git",
        ".nextflow",
        ".nf-test",
        "work",
        "results",
        "stub_results",
        "test_stub_results",
        "test_actual_results",
        "test_stub_work",
        "test_actual_work",
    }
    return [
        path
        for path in REPO.rglob("*")
        if not any(part in ignored_roots for part in path.relative_to(REPO).parts)
    ]


def validate_repository_hygiene() -> None:
    paths = tracked_paths()

    symlink_violations: list[str] = []
    repository_root = REPO.resolve()
    for path in paths:
        if not path.is_symlink():
            continue

        target_text = os.readlink(path)
        target = Path(target_text)
        if target.is_absolute():
            symlink_violations.append(
                f"{path.relative_to(REPO)} -> {target_text} (absolute target)"
            )
            continue

        resolved_target = (path.parent / target).resolve()
        try:
            resolved_target.relative_to(repository_root)
        except ValueError:
            symlink_violations.append(
                f"{path.relative_to(REPO)} -> {target_text} (outside repository)"
            )
            continue
        if not resolved_target.exists():
            symlink_violations.append(
                f"{path.relative_to(REPO)} -> {target_text} (broken target)"
            )

    check(
        not symlink_violations,
        "Tracked symlinks are portable, repository-local, and resolve",
    )

    source_suffixes = {".nf", ".config", ".def", ".sh", ".R", ".yaml", ".yml", ".wdl"}
    machine_path_pattern = re.compile(
        r"(?<![A-Za-z0-9_.-])/(?:media|home|mnt|scratch|data)(?:/[^\s\"']*)?"
    )
    machine_path_violations: list[str] = []
    for path in paths:
        if path.is_symlink() or not path.is_file() or path.suffix not in source_suffixes:
            continue
        text = path.read_text(encoding="utf-8")
        if machine_path_pattern.search(text):
            machine_path_violations.append(str(path.relative_to(REPO)))

    check(
        not machine_path_violations,
        "Tracked workflow, configuration, and script sources contain no machine-specific paths",
    )

    check((REPO / "ref/README.md").is_file(), "Reference bundle boundary is documented")
    check(
        (REPO / "ref/bowtie2_idx/README.md").is_file()
        and (REPO / "ref/trimmomatic/adapters/README.md").is_file(),
        "Unbundled Bowtie2 and adapter assets use documented placeholders",
    )


    legacy_entrypoints = [
        REPO / "cut_tag_v1.wdl",
        REPO / "config/location.yaml",
        REPO / "debug/config/location.yaml",
        REPO / "debug/test_cut_run.nf",
        REPO / "debug/test_sample.csv",
        REPO / "debug/script/main/run_test_cut_tag.sh",
        REPO / "example/RN-16705--04--01--2022_run.sh",
    ]
    check(
        not any(path.exists() or path.is_symlink() for path in legacy_entrypoints),
        "Broken Stage 2 debug, WDL, location, and launch entrypoints are absent",
    )

    workflow_entrypoints = sorted(
        path.relative_to(REPO)
        for path in paths
        if path.is_file() and path.suffix in {".nf", ".wdl"}
    )
    check(
        workflow_entrypoints == [Path("run.nf")],
        "run.nf is the only tracked workflow entry point",
    )
    check(
        (REPO / "debug/README.md").is_file()
        and (REPO / "example/README.md").is_file(),
        "Debug and example paths document the supported Stage 3 entry point",
    )


def shell_call_options(path: Path) -> list[tuple[str, set[str]]]:
    """Return quoted `bash .../wrapper.sh` calls and their named options."""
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

        directories = loaded.get("output_directories", {})
        check(
            isinstance(directories, dict),
            f"{path.name} output_directories is a mapping when present",
        )
        check(
            all(is_safe_relative_path(value) for value in directories.values()),
            f"{path.name} output directory values are safe relative paths",
        )

        reference_assets = loaded.get("reference_assets", {})
        check(
            isinstance(reference_assets, dict),
            f"{path.name} reference_assets is a mapping when present",
        )
        check(
            all(is_safe_relative_path(value) for value in reference_assets.values()),
            f"{path.name} reference asset values are safe paths relative to ref_dir",
        )

        filename_templates = loaded.get("output_filename_templates", {})
        check(
            isinstance(filename_templates, dict),
            f"{path.name} output_filename_templates is a mapping when present",
        )
        check(
            all("/" not in str(value) and "\\" not in str(value) for value in filename_templates.values()),
            f"{path.name} output filename templates do not contain path separators",
        )

        analysis = loaded.get("analysis", {})
        check(isinstance(analysis, dict), f"{path.name} analysis is a mapping when present")

    custom = documents[REPO / "config/output.custom.example.yaml"]
    custom_directories = custom["output_directories"]
    custom_templates = custom["output_filename_templates"]
    check(
        "{sample}" in str(custom_directories["sample_dir_template"]),
        "Custom sample directory template contains {sample}",
    )
    check(
        "{replicate_group}" in str(custom_directories["replicate_group_dir_template"]),
        "Custom replicate-group directory template contains {replicate_group}",
    )
    check(
        "{sample}" in str(custom_templates["alignment_stem"]),
        "Custom alignment stem contains {sample}",
    )
    check(
        "{genome_id}" in str(custom_templates["alignment_stem"]),
        "Custom alignment stem uses the explicit genome_id token",
    )
    check(
        custom_templates["sample_manifest"] == "sample-run-manifest.tsv",
        "Custom configuration uses the sample-run-manifest filename",
    )

    for path in (REPO / "config/run.example.yaml", REPO / "config/run.stub.yaml"):
        samples = documents[path].get("samples")
        check(isinstance(samples, list) and samples, f"{path.name} contains a non-empty samples list")
        ids = {str(sample["id"]) for sample in samples}
        controls = {str(sample["id"]) for sample in samples if sample.get("role") == "control"}
        sample_records = [sample for sample in samples if sample.get("role") == "sample"]
        check(len(ids) == len(samples), f"{path.name} sample IDs are unique")
        check(bool(controls), f"{path.name} defines at least one negative/background control")
        check(bool(sample_records), f"{path.name} retains role: sample for non-control records")
        check(
            all(str(sample.get("control_id")) in controls for sample in sample_records),
            f"{path.name} sample control IDs resolve",
        )
        check(
            all("replicate_group" in sample and "replicate_number" in sample for sample in samples),
            f"{path.name} uses explicit replicate_group and replicate_number fields",
        )


def validate_csv() -> None:
    with CSV_FILE.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        required = {
            "id",
            "role",
            "replicate_group",
            "replicate_number",
            "control_id",
            "fastq_1",
            "fastq_2",
            "peak_caller",
            "is_transcription_factor",
            "skip_trimming",
            "run_rose2",
            "use_spike_in",
            "include_in_pooled_peak_calling",
        }
        check(reader.fieldnames is not None, "CSV has a header")
        missing = required.difference(reader.fieldnames or [])
        check(not missing, f"CSV contains canonical columns ({', '.join(sorted(required))})")
        rows = list(reader)

    check(len(rows) == 3, "CSV fixture contains one control and two samples")
    ids = [row["id"].strip() for row in rows]
    check(len(ids) == len(set(ids)), "CSV sample IDs are unique")

    controls = {row["id"].strip() for row in rows if row["role"].strip().lower() == "control"}
    sample_records = [row for row in rows if row["role"].strip().lower() == "sample"]
    check(controls == {"IgG_rep1"}, "CSV fixture contains the expected background control")
    check(len(sample_records) == 2, "CSV fixture retains exactly two role: sample records")
    check(
        all(row["control_id"].strip() in controls for row in sample_records),
        "Every role: sample record resolves its control_id",
    )

    replicates: dict[str, list[int]] = defaultdict(list)
    for row in sample_records:
        replicates[row["replicate_group"].strip()].append(int(row["replicate_number"]))
    check(
        all(len(values) == len(set(values)) for values in replicates.values()),
        "Replicate numbers are unique within each replicate group",
    )
    check(replicates == {"H3K27ac": [1, 2]}, "CSV fixture defines the expected replicate group")

    task_counts = {
        "RUN_CONTROL": len(controls),
        "RUN_SAMPLE_WITH_CONTROL": len(sample_records),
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


def validate_expected_output_manifests() -> None:
    subprocess.run(
        [sys.executable, str(REPO / "tests/generate_expected_output_manifests.py")],
        check=True,
    )
    expected_counts = {
        REPO / "tests/expected/stub_outputs.txt": 97,
        REPO / "tests/expected/actual_outputs.txt": 105,
    }
    for manifest, expected_count in expected_counts.items():
        paths = non_comment_lines(manifest)
        check(len(paths) == expected_count, f"{manifest.name} contains {expected_count} output paths")
        duplicates = [path for path, count in Counter(paths).items() if count > 1]
        check(not duplicates, f"{manifest.name} contains no duplicate paths")
        check(all(not Path(path).is_absolute() for path in paths), f"{manifest.name} uses relative paths")
        check(
            all(path.startswith(("artifacts/", "reports/")) for path in paths),
            f"{manifest.name} exercises custom output roots",
        )
        check(
            all(".bt2." not in path for path in paths),
            f"{manifest.name} records the fixed Bowtie2 software label",
        )


def validate_pipeline_config() -> None:
    source = NEXTFLOW_CONFIG.read_text(encoding="utf-8")
    for section in (
        "output_directory_defaults",
        "output_filename_template_defaults",
        "reference_asset_defaults",
        "analysis_defaults",
    ):
        check(f"{section} = [" in source, f"nextflow.config defines canonical {section}")
    for section in (
        "output_directories",
        "output_filename_templates",
        "reference_assets",
        "analysis",
    ):
        check(
            re.search(rf"(?m)^\s*{section}\s*=\s*\[:\]\s*$", source) is not None,
            f"nextflow.config exposes {section} as an override map",
        )

    check("sample_manifest         : 'sample-run-manifest.tsv'" in source,
          "Default per-sample metadata file is named sample-run-manifest.tsv")
    check("sample_dir_template" in source and "replicate_group_dir_template" in source,
          "Directory templates identify themselves as templates")
    check("final_peak" not in source, "Dead final_peak setting was removed")
    check("aligner" not in re.search(r"analysis_defaults\s*=\s*\[(.*?)\n\s*\]", source, re.S).group(1),
          "User analysis settings do not pretend to select an aligner")
    check("version         = '0.3.1dev'" in source, "Nextflow manifest identifies Stage 3")

    effective_size_match = re.search(
        r"(?m)^\s*effective_genome_size\s*:\s*([0-9]+)\s*,?\s*$",
        source,
    )
    check(effective_size_match is not None, "Default effective genome size is an integer literal")
    effective_size = int(effective_size_match.group(1))
    check(
        effective_size > 2_147_483_647,
        "Validation fixture exercises an effective genome size above the 32-bit limit",
    )
    check(
        effective_size <= 9_223_372_036_854_775_807,
        "Default effective genome size fits the signed 64-bit parser",
    )



def profile_body(source: str, profile_name: str) -> str:
    """Return a simple profile body from nextflow.config."""

    match = re.search(
        rf"(?ms)^    {re.escape(profile_name)} \{{\n(.*?)^    \}}$",
        source,
    )
    if match is None:
        raise ValidationFailure(f"nextflow.config defines the {profile_name} profile")
    return match.group(1)


def validate_containers() -> None:
    """Validate pinned definitions and static Nextflow container wiring."""

    required_paths = (
        CONTAINER_CONFIG,
        CONTAINER_DEFINITION,
        CONTAINER_ENVIRONMENT,
        CONTAINER_DOCUMENTATION,
    )
    for required_path in required_paths:
        check(required_path.is_file(), f"{required_path.relative_to(REPO)} exists")

    environment = yaml.safe_load(CONTAINER_ENVIRONMENT.read_text(encoding="utf-8"))
    check(isinstance(environment, dict), "Container environment parses as a YAML mapping")
    check(environment.get("name") == "base", "Container packages install into the micromamba base environment")
    check(
        environment.get("channels") == ["conda-forge", "bioconda", "nodefaults"],
        "Container environment uses ordered conda-forge/Bioconda channels without defaults",
    )

    dependencies = environment.get("dependencies")
    check(isinstance(dependencies, list) and dependencies, "Container environment declares dependencies")
    check(
        all(isinstance(dependency, str) for dependency in dependencies),
        "Container environment contains only direct package pins",
    )

    parsed_dependencies: dict[str, str] = {}
    for dependency in dependencies:
        check(
            dependency.count("=") == 1
            and not any(operator in dependency for operator in ("<", ">", "!", "~", "*")),
            f"Container dependency is exactly version-pinned: {dependency}",
        )
        package_name, package_version = dependency.split("=", 1)
        check(package_name not in parsed_dependencies, f"Container package pin is unique: {package_name}")
        parsed_dependencies[package_name] = package_version

    expected_dependencies = {
        "python": "3.9.18",
        "numpy": "1.19.5",
        "scipy": "1.9.3",
        "fastqc": "0.12.1",
        "trimmomatic": "0.39",
        "bowtie2": "2.5.1",
        "samtools": "1.17",
        "picard": "3.1.0",
        "openjdk": "20.0.0",
        "deeptools": "3.5.4",
        "bedtools": "2.31.0",
        "macs2": "2.2.9.1",
        "seacr": "1.3",
        "idr": "2.0.4.2",
        "r-base": "4.3.1",
        "r-r.utils": "2.12.3",
        "r-dplyr": "1.1.3",
        "bioconductor-rtracklayer": "1.62.0",
        "bioconductor-chromvar": "1.24.0",
    }
    check(
        parsed_dependencies == expected_dependencies,
        "Container environment contains the reviewed direct runtime package set",
    )

    definition = CONTAINER_DEFINITION.read_text(encoding="utf-8")
    base_digest = "sha256:0d2870c1159dfb0c285e1c942c68385cd1110255cc9551838a29e48793e21af1"
    check("Bootstrap: docker" in definition, "Container definition uses the OCI/Docker bootstrap agent")
    check(
        f"From: mambaorg/micromamba@{base_digest}" in definition,
        "Container base image is pinned by immutable OCI digest",
    )
    check("1.5.8-jammy" in definition, "Container labels retain the human-readable base-image version")
    check("latest" not in definition.lower(), "Container definition does not use a latest tag")
    check(
        "containers/environment.yml /tmp/cut-tag-environment.yml" in definition,
        "Container definition installs the version-controlled environment file",
    )
    for section in ("%labels", "%files", "%post", "%environment", "%test"):
        check(definition.count(section) == 1, f"Container definition has one {section} section")
    check(
        "/bin/micromamba install --yes --name base --file /tmp/cut-tag-environment.yml" in definition,
        "Container definition installs the pinned package specification",
    )
    for executable in (
        "fastqc", "trimmomatic", "bowtie2", "samtools", "picard", "bamCoverage",
        "bedtools", "macs2", "SEACR_1.3.sh", "idr", "Rscript", "python",
    ):
        check(executable in definition, f"Container build test covers executable {executable}")
    for package_name, package_version in (
        ("R.utils", "2.12.3"),
        ("dplyr", "1.1.3"),
        ("rtracklayer", "1.62.0"),
        ("chromVAR", "1.24.0"),
    ):
        check(
            f'packageVersion("{package_name}")) == "{package_version}"' in definition,
            f"Container build test checks {package_name} {package_version}",
        )

    container_config = CONTAINER_CONFIG.read_text(encoding="utf-8")
    check(
        'container_image = "${projectDir}/containers/images/cut-tag-pipeline-0.3.1dev.sif"'
        in container_config,
        "Container image parameter resolves to a versioned project-local absolute path",
    )
    expected_processes = (
        "RUN_CONTROL",
        "RUN_SAMPLE_WITH_CONTROL",
        "RUN_POOLED_MACS2",
        "RUN_IDR",
        "RUN_POST_PROCESSING",
    )
    configured_processes = re.findall(r"(?m)^    withName: ([A-Z0-9_]+) \{$", container_config)
    check(
        configured_processes == list(expected_processes),
        "Container configuration maps the five Stage 3 processes in dataflow order",
    )
    check(
        container_config.count("container = params.container_image") == len(expected_processes),
        "Every Stage 3 process uses the configurable runtime image",
    )

    nextflow_config = NEXTFLOW_CONFIG.read_text(encoding="utf-8")
    check(
        "includeConfig 'conf/containers.config'" in nextflow_config,
        "nextflow.config includes the process container mapping",
    )
    for host_profile in ("standard", "test_stub", "test_actual"):
        body = profile_body(nextflow_config, host_profile)
        for engine in ("docker", "singularity", "apptainer"):
            check(
                re.search(rf"(?m)^\s*{engine}\.enabled\s*=\s*false\s*$", body) is not None,
                f"{host_profile} preserves host execution by disabling {engine}",
            )

    singularity_profile = profile_body(nextflow_config, "singularity")
    check("singularity.enabled         = true" in singularity_profile,
          "Singularity profile enables SingularityCE")
    check("singularity.autoMounts      = true" in singularity_profile,
          "Singularity profile enables host-path automounts")
    check("docker.enabled              = false" in singularity_profile
          and "apptainer.enabled           = false" in singularity_profile,
          "Singularity profile disables competing container engines")

    apptainer_profile = profile_body(nextflow_config, "apptainer")
    check("apptainer.enabled           = true" in apptainer_profile,
          "Apptainer profile enables Apptainer")
    check("apptainer.autoMounts        = true" in apptainer_profile,
          "Apptainer profile enables host-path automounts")
    check("docker.enabled              = false" in apptainer_profile
          and "singularity.enabled         = false" in apptainer_profile,
          "Apptainer profile disables competing container engines")

    gitignore = (REPO / ".gitignore").read_text(encoding="utf-8")
    check("containers/images/" in gitignore and "*.sif" in gitignore,
          "Locally built SIF images are excluded from Git")

    documentation = CONTAINER_DOCUMENTATION.read_text(encoding="utf-8")
    check("run_rose2=true" in documentation and "custom image" in documentation,
          "Container documentation records the optional ROSE2 image boundary")
    check("**unverified**" in documentation.lower() and "not passed" in documentation.lower(),
          "Container documentation marks unexecuted build and runtime checks as unverified")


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

    check(".splitCsv(header: true, strip: true)" in source, "run.nf parses CSV headers into row maps")
    check("normaliseSamples(rawRows, defaults)" in source, "CSV and YAML share sample normalization")
    check("def firstPresent(raw, fieldNames, canonicalFieldName)" in source,
          "Sample alias resolution identifies the canonical field being validated")
    check("populatedFields.size() > 1" in source and
          "was supplied through multiple columns/keys" in source,
          "Sample normalization rejects simultaneously populated aliases")
    check("def sampleFieldAliases = [" in source and
          "def allowedSampleFields = sampleFieldAliases.values().flatten().toSet()" in source,
          "Sample normalization defines one explicit CSV/YAML field vocabulary")
    check("contains unknown columns/keys" in source,
          "Sample normalization rejects unknown CSV columns and YAML keys")
    check(source.index("def unknownFields") < source.index("def idValue"),
          "Unknown sample fields fail before canonical metadata is extracted")
    check("candidate.toString().toLong()" in source,
          "Integer configuration values use a signed 64-bit parser")
    check(".toInteger()" not in source,
          "run.nf does not narrow effective genome sizes to 32 bits")
    check("mergeConfigSection" in source, "run.nf merges default and per-run configuration sections")
    check("resolvePipelineConfig" in source, "run.nf resolves a validated pipeline configuration")
    check("params.output_directory_defaults" in source, "run.nf reads output directory defaults")
    check("params.output_filename_template_defaults" in source, "run.nf reads filename-template defaults")
    check("params.reference_asset_defaults" in source, "run.nf reads reference-asset defaults")
    check("params.analysis_defaults" in source, "run.nf reads analysis defaults")
    check("renderSampleManifest" in source, "run.nf renders a per-sample run manifest")
    check("entries['manifest.schema_version']" in source, "Sample run manifest records its schema version")
    check("entries['execution.threads'] = threads.toString()" in source,
          "Sample run manifest records process CPU allocation as execution metadata")
    check("entries['software.aligner'] = meta.software.aligner" in source,
          "Sample run manifest records Bowtie2 as software metadata")
    check("entries['sample.replicate_group']" in source and "entries['sample.replicate_number']" in source,
          "Sample run manifest uses explicit replicate terminology")
    check("output_directories.sample_dir_template must contain the '{sample}' placeholder" in source,
          "run.nf requires sample-specific directory templates")
    check("in its final path segment so post-processing can stage sample directories uniquely" in source,
          "Sample directory basenames remain unique during post-processing staging")
    check("'{replicate_group}' placeholder" in source,
          "run.nf requires replicate-group-specific directory templates")
    check("def validateOutputPathTopology(filePaths, directoryPaths, context)" in source,
          "run.nf centralizes rendered output topology validation")
    check(source.count("validateOutputPathTopology(") == 4,
          "Sample, replicate-group, and run-level outputs use topology validation")
    check('otherFilePath.startsWith("${filePath}/")' in source,
          "Output topology validation rejects files that shadow descendant files")
    check('directoryPath == filePath || directoryPath.startsWith("${filePath}/")' in source,
          "Output topology validation rejects files that shadow directories")
    check("output paths contain blocking file conflicts" in source,
          "Output topology failures explain that a configured file blocks another path")
    check("def runDirectories = paths.findAll" in source,
          "Run-level summary files are checked against configured result directories")
    check("flattenedSampleOutputs" in source,
          "run.nf rejects final-result filenames that are not sample-specific")
    check("staticFilenameKeys" in source,
          "run.nf rejects placeholders in run-level output filenames")
    check("meta.output.sample_dir" in source, "Sample output metadata uses sample_dir rather than root_dir")
    check("meta.output.replicate_group_dir" in source,
          "Replicate-group output metadata uses replicate_group_dir")
    check("ch_sample_results_dir" in source and "ch_pooled_results_dir" in source,
          "Workflow channels describe result directories rather than publish implementation details")
    check("params.run_post_processing" in source, "Post-processing parameter uses consistent word separation")
    check("role == 'sample'" in source and "role in ['control', 'sample']" in source,
          "Role vocabulary remains control/sample as requested")

    for forbidden in (
        "normaliseOutputContract",
        "mergeContractSection",
        "outputContract",
        "sampleContractText",
        "contract.schema",
        "runtime.threads",
        "runtime.genome",
        "reference.bowtie2_index",
        "output_layout",
        "output_naming",
        "samples_publish",
        "pooled_publish",
        "idr_publish",
        "final_peak",
    ):
        check(forbidden not in source, f"run.nf does not expose deprecated term '{forbidden}'")

    # Legacy sample-column aliases are intentionally accepted only at the parser boundary.
    for alias in ("'is_tf'", "'skip_trimmed'", "'spikein'", "'pool_replicates'"):
        check(source.count(alias) == 1, f"Legacy alias {alias} is confined to one compatibility lookup")

    for forbidden_path in (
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
        check(forbidden_path not in source, f"run.nf does not hard-code '{forbidden_path}'")
    check(
        'sample_dir.resolve("' not in source and "sample_dir.resolve('" not in source,
        "run.nf resolves sample outputs from metadata rather than directory literals",
    )

    check(".combine(ch_control_files, by: 0)" in source,
          "Samples synchronize with their declared controls by key")
    check(".groupTuple(by: 0)" in source, "Replicate groups are assembled by metadata key")
    check("replicate_number <=>" in source, "Replicates are ordered by replicate_number")
    check(".collect()" in source and "RUN_POST_PROCESSING(" in source,
          "Post-processing retains the all-samples completion barrier")

    # A lightweight delimiter check supplements real Nextflow parser execution.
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
    check("workflow.trace.succeeded().size() == 6" in stub_test, "Stub nf-test expects six tasks")
    check("expected.size() == 97" in stub_test, "Stub nf-test checks the 97-path expected-output manifest")
    check("outputFile.length() == 0" in stub_test, "Stub nf-test requires zero-byte process outputs")
    check("sampleManifest.length() > 0" in stub_test, "Stub nf-test requires a non-empty sample run manifest")
    check('options "-stub-run"' not in actual_test, "Integration nf-test executes process script blocks")
    check("workflow.trace.succeeded().size() == 6" in actual_test, "Integration nf-test expects six tasks")
    check("expected.size() == 105" in actual_test,
          "Integration nf-test checks the 105-path expected-output manifest")
    check("outputFile.length() > 0" in actual_test, "Integration nf-test requires non-empty outputs")
    check("output_directories = [" in stub_test and "output_directories = [" in actual_test,
          "Both nf-tests use explicit output directory overrides")
    check("output_filename_templates = [" in stub_test and "analysis = [" in actual_test,
          "nf-tests use canonical filename-template and analysis sections")
    check("mapping/bam" in stub_test and "mapping/bam" in actual_test,
          "Both nf-tests exercise a custom BAM directory")
    check("testref" in stub_test and "testref" in actual_test,
          "Both nf-tests exercise a custom genome_id")
    check("sample-run-manifest.tsv" in stub_test and "sample-run-manifest.tsv" in actual_test,
          "Both nf-tests use sample-run-manifest terminology")
    for deprecated in ("run_postprocessing", "output_layout", "output_naming", "runtime = [", "contract"):
        check(deprecated not in stub_test.lower(), f"Stub nf-test omits deprecated term '{deprecated}'")
        check(deprecated not in actual_test.lower(), f"Integration nf-test omits deprecated term '{deprecated}'")


def validate_alignment_wrapper() -> None:
    """Exercise align_genome.sh with fake tools and whitespace-containing paths."""

    with tempfile.TemporaryDirectory(prefix="cut-tag-alignment-helper.") as temp_dir:
        temp_path = Path(temp_dir)
        fake_bin = temp_path / "fake bin"
        fake_bin.mkdir()

        fake_bowtie2 = fake_bin / "bowtie2"
        fake_bowtie2.write_text(
            """#!/usr/bin/env bash
set -euo pipefail
printf 'fixture bowtie2 log\\n' >&2
printf '@HD\\tVN:1.6\\n'
printf 'read1\\t99\\tchr1\\t1\\t60\\t50M\\t=\\t51\\t100\\tA\\tI\\n'
printf 'read1\\t147\\tchr1\\t51\\t60\\t50M\\t=\\t1\\t-100\\tA\\tI\\n'
""",
            encoding="utf-8",
        )
        fake_bowtie2.chmod(0o755)

        fake_samtools = fake_bin / "samtools"
        fake_samtools.write_text(
            """#!/usr/bin/env bash
set -euo pipefail

if [[ "$#" -eq 7 && "$1" == view && "$2" == -1 && "$3" == -F &&
      "$4" == 0x04 && "$5" == -b && "$6" == -S && "$7" == /dev/stdin ]]; then
    cat >/dev/null
    printf 'raw-bam\\n'
    exit 0
fi

if [[ "$#" -eq 7 && "$1" == view && "$2" == -b && "$3" == -L &&
      "$4" == "${EXPECTED_BED}" && "$5" == -o &&
      "$7" == "${EXPECTED_OUTPUT_BAM}" ]]; then
    printf 'filtered-bam\\n' > "$6"
    exit 0
fi

if [[ "$#" -eq 4 && "$1" == view && "$2" == -F && "$3" == 0x04 &&
      "$4" == "${EXPECTED_OUTPUT_BAM}" ]]; then
    printf 'read1\\t0\\tchr1\\t1\\t60\\t50M\\t=\\t51\\t100\\tA\\tI\\n'
    printf 'read2\\t0\\tchr1\\t51\\t60\\t50M\\t=\\t1\\t-100\\tA\\tI\\n'
    exit 0
fi

printf 'Unexpected samtools arguments:' >&2
printf ' <%s>' "$@" >&2
printf '\\n' >&2
exit 64
""",
            encoding="utf-8",
        )
        fake_samtools.chmod(0o755)

        input_dir = temp_path / "input files"
        input_dir.mkdir()
        fastq_1 = input_dir / "read 1.fastq.gz"
        fastq_2 = input_dir / "read 2.fastq.gz"
        included_regions = input_dir / "included regions.bed"
        fastq_1.write_text("fixture read 1\n", encoding="utf-8")
        fastq_2.write_text("fixture read 2\n", encoding="utf-8")
        included_regions.write_text("chr1\t0\t1000\n", encoding="utf-8")

        output_dir = temp_path / "output files"
        output_bam = output_dir / "filtered alignment.bam"
        sequence_depth = output_dir / "sequence depth.txt"
        log_file = output_dir / "aligner log.txt"

        environment = os.environ.copy()
        environment["PATH"] = f"{fake_bin}{os.pathsep}{environment['PATH']}"
        environment["EXPECTED_BED"] = str(included_regions)
        environment["EXPECTED_OUTPUT_BAM"] = str(output_bam)

        subprocess.run(
            [
                "bash",
                str(REPO / "script/main/align_genome.sh"),
                "--index-prefix",
                str(input_dir / "index prefix"),
                "--included-regions-bed",
                str(included_regions),
                "--fastq1",
                str(fastq_1),
                "--fastq2",
                str(fastq_2),
                "--output-bam",
                str(output_bam),
                "--sequence-depth",
                str(sequence_depth),
                "--log",
                str(log_file),
                "--threads",
                "3",
            ],
            check=True,
            env=environment,
        )

        check(
            output_bam.read_text(encoding="utf-8") == "filtered-bam\n",
            "Alignment helper requests BAM for the included-region filtering step",
        )
        check(
            sequence_depth.read_text(encoding="utf-8") == "2\n",
            "Alignment helper records unique mapped read names after filtering",
        )
        check(
            log_file.read_text(encoding="utf-8") == "fixture bowtie2 log\n",
            "Alignment helper preserves the explicit aligner log destination",
        )


def validate_scripts() -> None:
    scripts = sorted(set(REPO.glob("script/**/*.sh")) | set(REPO.glob("tests/**/*.sh")))
    check(bool(scripts), "Shell-script inventory is non-empty")
    for script in scripts:
        subprocess.run(["bash", "-n", str(script)], check=True)
    check(True, f"bash -n accepts all {len(scripts)} shell scripts")

    public_wrappers = [
        path
        for path in sorted(REPO.glob("script/**/*.sh"))
        if path.name != "sample_manifest.sh"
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

    with tempfile.TemporaryDirectory(prefix="cut-tag-fragment-helper.") as temp_dir:
        temp_path = Path(temp_dir)
        fake_bin = temp_path / "fake bin"
        fake_bin.mkdir()
        fake_samtools = fake_bin / "samtools"
        fake_samtools.write_text(
            """#!/usr/bin/env bash
set -euo pipefail
[[ "$#" -eq 4 ]]
[[ "$1" == view && "$2" == -F && "$3" == 0x04 ]]
[[ "$4" == "${EXPECTED_BAM}" ]]
printf 'read1\\t0\\tchr1\\t1\\t60\\t50M\\t=\\t1\\t100\\tA\\tI\\n'
printf 'read2\\t0\\tchr1\\t1\\t60\\t50M\\t=\\t1\\t-100\\tA\\tI\\n'
printf 'read3\\t0\\tchr1\\t1\\t60\\t50M\\t=\\t1\\t150\\tA\\tI\\n'
printf 'read4\\t0\\tchr1\\t1\\t60\\t50M\\t=\\t1\\t-150\\tA\\tI\\n'
""",
            encoding="utf-8",
        )
        fake_samtools.chmod(0o755)

        input_bam = temp_path / "input with spaces.bam"
        input_bam.write_text("fixture\n", encoding="utf-8")
        output_file = temp_path / "output with spaces" / "fragment lengths.tsv"
        environment = os.environ.copy()
        environment["PATH"] = f"{fake_bin}{os.pathsep}{environment['PATH']}"
        environment["EXPECTED_BAM"] = str(input_bam)

        subprocess.run(
            [
                "bash",
                str(REPO / "script/post_processing/QC/get_fragmentLen.sh"),
                "--bam",
                str(input_bam),
                "--output",
                str(output_file),
            ],
            check=True,
            env=environment,
        )
        check(
            output_file.read_text(encoding="utf-8") == "100\t1\n150\t1\n",
            "Fragment-length helper handles named paths and paired-fragment counts",
        )

    validate_alignment_wrapper()

    active_sources = [RUN_NF, NEXTFLOW_CONFIG]
    active_sources.extend(sorted(REPO.glob("script/**/*")))
    forbidden_machine_paths = re.compile(r"(?<![A-Za-z0-9_.-])/(?:media|home|mnt|scratch|data)(?:/[^\s\"\']*)?")
    violations: list[str] = []
    for path in active_sources:
        if not path.is_file() or path.suffix not in {".nf", ".config", ".sh", ".R"}:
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
        "output_contract",
        "--contract",
        "contract_require",
        "contract_output_path",
    ):
        check(forbidden not in shell_sources, f"Shell scripts do not embed deprecated value '{forbidden}'")

    run_cut_tag = (REPO / "script/main/run_cut_tag.sh").read_text(encoding="utf-8")
    check("--sample-manifest FILE" in run_cut_tag, "run_cut_tag.sh exposes the sample-manifest interface")
    check("manifest_output_path" in run_cut_tag, "run_cut_tag.sh resolves outputs from the sample run manifest")
    check("reference_assets.bowtie2_index_prefix" in run_cut_tag,
          "run_cut_tag.sh reads an explicit Bowtie2 index prefix")
    check("reference_assets.included_regions_bed" in run_cut_tag,
          "run_cut_tag.sh reads an explicit included-regions BED")
    check("execution.threads" in run_cut_tag, "run_cut_tag.sh reads execution metadata separately")

    named_interfaces = {
        "script/main/run_cut_tag.sh": ("--sample-manifest", "--output-root"),
        "script/main/run_fastqc.sh": ("--fastq", "--output-html"),
        "script/main/align_genome.sh": ("--output-bam", "--included-regions-bed"),
        "script/main/run_trimmomatic.sh": ("--r1-paired", "--adapter-fasta"),
        "script/main/run_picard_duplicates.sh": ("--sorted-bam", "--metrics"),
        "script/main/filter_bam.sh": ("--filtered-bam", "--min-mapq"),
        "script/main/get_CPM.sh": ("--output-bigwig", "--effective-genome-size"),
        "script/main/convert_file.sh": ("--output-bedgraph", "--chromosome-sizes"),
        "script/main/run_macs2.sh": ("--output-peak", "--is-transcription-factor"),
        "script/main/run_seacr.sh": ("--output-peak", "--sample-bedgraph"),
        "script/main/run_homer.sh": ("--control-bam", "--output-peak"),
        "script/main/run_spp.sh": ("--output-peak", "--output-summary"),
        "script/main/run_peak_calling.sh": ("--peak-caller", "--is-transcription-factor"),
        "script/main/run_spike_in.sh": ("--sample-manifest", "--output-root"),
        "script/main/run_rose2.sh": ("--output-dir", "--genome"),
        "script/main/run_coltron.sh": ("--output-dir", "--enhancer-file"),
        "script/main/scaling_factor/align_spike-in_genome.sh": ("--output-bam", "--index-prefix"),
        "script/pooled_sample_processing/pooled_run_macs2.sh": ("--output-peak", "--replicate-bam"),
        "script/pooled_sample_processing/run_idr.sh": ("--output-summary", "--replicate-peak"),
        "script/post_processing/QC/get_fragmentLen.sh": ("--bam", "--output"),
        "script/post_processing/run_QC.sh": ("--sample-manifest-name", "--sample-results-root"),
        "script/post_processing/symlink_final_result.sh": ("--sample-manifest-name", "--final-results-dir"),
    }
    for relative, required_options in named_interfaces.items():
        text = (REPO / relative).read_text(encoding="utf-8")
        check(all(option in text for option in required_options), f"{relative} uses explicit named paths")

    wrapper_by_name: dict[str, Path] = {}
    for relative in named_interfaces:
        wrapper = REPO / relative
        check(wrapper.name not in wrapper_by_name, f"Public wrapper basename is unique: {wrapper.name}")
        wrapper_by_name[wrapper.name] = wrapper

    callers = [
        RUN_NF,
        REPO / "script/main/run_cut_tag.sh",
        REPO / "script/main/run_peak_calling.sh",
        REPO / "script/main/run_spike_in.sh",
        REPO / "script/post_processing/run_QC.sh",
    ]
    checked_calls = 0
    for caller in callers:
        for callee_name, passed_options in shell_call_options(caller):
            if callee_name not in wrapper_by_name:
                continue
            accepted = accepted_shell_options(wrapper_by_name[callee_name])
            unknown = sorted(passed_options.difference(accepted))
            check(not unknown, f"{caller.relative_to(REPO)} passes accepted options to {callee_name}")
            checked_calls += 1
    check(checked_calls >= 20, "Workflow and dispatcher calls were checked against wrapper parsers")

    r_qc = (REPO / "script/post_processing/QC/parse_QC_summary.R").read_text(encoding="utf-8")
    check("hg38" not in r_qc and "GRCh38" not in r_qc, "QC column names are genome-agnostic")

    fixture_scripts = sorted((REPO / "tests/fixtures/actual").glob("**/*.sh"))
    check(all(path.stat().st_mode & 0o111 for path in fixture_scripts),
          "All integration fixture wrappers have execute permission")
    fixture_writer = REPO / "tests/write_fixture_sample_manifest.py"
    check(fixture_writer.stat().st_mode & 0o111, "Fixture sample-manifest writer is executable")

    with tempfile.TemporaryDirectory(prefix="cut-tag-sample-manifest-validation.") as temp_dir:
        sample_manifest = Path(temp_dir) / "sample-run-manifest.tsv"
        subprocess.run(
            [
                sys.executable,
                str(fixture_writer),
                "--output", str(sample_manifest),
                "--sample", "validation_sample",
                "--role", "sample",
                "--replicate-group", "validation_group",
                "--replicate-number", "1",
                "--peak-caller", "macs2",
                "--ref-dir", str(REPO / "debug/stub/ref"),
            ],
            check=True,
        )
        entries = dict(
            line.rstrip("\n").split("\t", 1)
            for line in sample_manifest.read_text(encoding="utf-8").splitlines()
        )
        required_manifest_keys = {
            "manifest.schema_version",
            "sample.id",
            "sample.role",
            "sample.replicate_group",
            "sample.replicate_number",
            "analysis.genome_id",
            "software.aligner",
            "execution.threads",
            "reference_assets.adapter_fasta",
            "reference_assets.bowtie2_index_prefix",
            "reference_assets.included_regions_bed",
            "reference_assets.chromosome_sizes",
            "reference_assets.spike_in_index_prefix",
            "file.filtered_bam",
            "file.macs2_peak",
        }
        check(required_manifest_keys.issubset(entries),
              "Executable fixture uses the production sample-run-manifest schema")
        check(entries["sample.role"] == "sample", "Fixture preserves role: sample semantics")


def validate_terminology() -> None:
    user_facing_paths = [
        NEXTFLOW_CONFIG,
        REPO / "config/run.example.yaml",
        REPO / "config/run.stub.yaml",
        REPO / "config/output.custom.example.yaml",
        REPO / "config/run.example.csv",
        REPO / "config/run.stub.csv",
        REPO / "tests/data/samplesheet.csv",
        REPO / "tests/run_stub.nf.test",
        REPO / "tests/run_actual.nf.test",
    ]
    deprecated_patterns = {
        "contract": re.compile(r"\bcontract\b", re.I),
        "output_layout": re.compile(r"\boutput_layout\b"),
        "output_naming": re.compile(r"\boutput_naming\b"),
        "runtime section": re.compile(r"(?m)^\s*runtime\s*:|\bruntime\s*=\s*\["),
        "samples_publish": re.compile(r"\bsamples_publish\b"),
        "group_dir": re.compile(r"(?<!replicate_)\bgroup_dir\b"),
        "run_postprocessing": re.compile(r"\brun_postprocessing\b"),
        "skip_trimmed": re.compile(r"\bskip_trimmed\b"),
        "is_tf": re.compile(r"\bis_tf\b"),
        "spikein": re.compile(r"\bspikein\b"),
        "pool_replicates": re.compile(r"\bpool_replicates\b"),
    }
    for path in user_facing_paths:
        text = path.read_text(encoding="utf-8")
        for label, pattern in deprecated_patterns.items():
            check(pattern.search(text) is None, f"{path.relative_to(REPO)} omits deprecated term {label}")

    config_text = NEXTFLOW_CONFIG.read_text(encoding="utf-8")
    run_text = RUN_NF.read_text(encoding="utf-8")
    check("role: sample" in (REPO / "config/run.example.yaml").read_text(encoding="utf-8"),
          "User-approved role: sample terminology is retained")
    for bam_key in (
        "raw_bam", "sequence_depth", "sorted_bam", "rmdup_bam", "filtered_bam",
        "filtered_bai", "name_fixed_bam", "cpm_bigwig",
    ):
        check(bam_key in config_text and bam_key in run_text,
              f"User-excluded BAM naming term remains unchanged: {bam_key}")


def main() -> int:
    try:
        validate_repository_hygiene()
        validate_csv()
        validate_yaml_examples()
        validate_expected_output_manifests()
        validate_pipeline_config()
        validate_containers()
        validate_run_nf()
        validate_nf_tests()
        validate_scripts()
        validate_terminology()
    except (ValidationFailure, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"FAIL: {error}", file=sys.stderr)
        return 1
    print("PASS: Stage 3 repository static validation completed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
