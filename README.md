# CUT&Tag pipeline — Nextflow DSL2 migration

This repository contains the **Stage 3** DSL2 runner in [`run.nf`](run.nf).
It preserves the control/sample/replicate execution model while making output
folders, filename templates, reference assets, and analysis parameters
configuration-driven.

A `control` record represents a negative or blank control used to correct
background or non-specific binding. Non-control records intentionally keep
`role: sample`.

## Input modes

Use either a CSV samplesheet:

```bash
nextflow run run.nf \
  --input config/run.example.csv \
  --outdir results \
  -resume
```

or a YAML parameter file containing `samples:`:

```bash
nextflow run run.nf \
  -params-file config/run.example.yaml \
  -resume
```

CSV and YAML records are normalized by the same validation function. Unknown
sample fields and simultaneously populated compatibility aliases fail before
scheduling. A sample is released only after the control named by its
`control_id` has produced the required BAM and bedGraph.

## Resolved pipeline configuration

Canonical defaults are declared once in [`nextflow.config`](nextflow.config):

- `output_directory_defaults`
- `output_filename_template_defaults`
- `reference_asset_defaults`
- `analysis_defaults`

A run can supply partial override maps named:

- `output_directories`
- `output_filename_templates`
- `reference_assets`
- `analysis`

`run.nf` merges and validates these maps before creating sample tasks. It then
renders exact sample and replicate-group paths, rejects files that would shadow
other rendered files/directories, and preserves a sample-specific basename for
post-processing staging. Integer analysis values are parsed as signed 64-bit
values. The Bowtie2 executable is fixed in Stage 3; `analysis` does not expose a
misleading aligner selector.

For CSV input, combine a samplesheet with a workflow-level parameter file:

```bash
nextflow run run.nf \
  -params-file config/output.custom.example.yaml \
  --input config/run.example.csv \
  --outdir results
```

## Sample run manifest

Each sample output directory contains a generated two-column TSV named
`sample-run-manifest.tsv` by default. It records:

- sample identity, role, replicate group, and replicate number;
- analysis values and execution threads;
- resolved reference-asset paths;
- logical output directories; and
- exact relative output filenames.

The shell wrappers read this manifest instead of rebuilding paths from hidden
folder conventions.

## Singularity and Apptainer

The current five coarse processes share one version-pinned runtime image. Build
the common definition with either runtime from the repository root:

```bash
mkdir -p containers/images
apptainer build containers/images/cut-tag-pipeline-0.3.1dev.sif \
  containers/cut_tag_pipeline.def
```

Use `singularity build` in place of `apptainer build` for SingularityCE. Run
the pipeline with `-profile apptainer` or `-profile singularity`. The image path
can be replaced with `--container_image /absolute/path/to/image.sif`. Detailed
build commands, direct package pins, profile-composition rules, and the ROSE2
boundary are in [`containers/README.md`](containers/README.md).

The definition and profile wiring are covered by static validation. No image
build or containerized Nextflow execution is claimed until those commands run
in an environment containing the selected runtime.

## Tests

```bash
# Static validation plus the executable fixture integration test.
./tests/run_tests.sh

# Require Nextflow and nf-test rather than accepting a documented skip.
REQUIRE_NF_TEST=true ./tests/run_tests.sh
```

The formal workflow tests are:

```bash
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_stub.nf.test
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_actual.nf.test
```

Both use a deliberately custom configuration (`mapping/bam`, `peaks/macs2`,
`testref`, and custom filenames). The stub test verifies 97 zero-byte expected
outputs. The non-stub fixture test verifies 105 non-empty expected outputs and
control/replicate provenance.

## Supported debug and example paths

[`run.nf`](run.nf) is the only workflow entry point. The supported development
profiles and fixture boundary are documented in [`debug/README.md`](debug/README.md);
current CSV/YAML launch examples are in [`example/README.md`](example/README.md).
Obsolete standalone debug, WDL, and host-specific launch paths were removed
during the P0 readability remediation. The subsequent P1 correctness and
configuration-safety closures are recorded in
[`STAGE3_DEBUG_READABILITY_REAUDIT.md`](STAGE3_DEBUG_READABILITY_REAUDIT.md).

## Terminology decisions

The terminology cleanup is documented in [`TERMINOLOGY.md`](TERMINOLOGY.md).
In particular:

- `role: sample` is retained;
- `role: control` means negative/background control;
- existing BAM-stage keys such as `raw_bam`, `rmdup_bam`, and `filtered_bam`
  are intentionally unchanged; and
- “manifest” is used for generated metadata or expected-output path lists,
  while “configuration” is used for user settings.

## Biological-run boundary

The retained wrappers call FastQC, Trimmomatic, Bowtie2, samtools, Picard,
deepTools, bedtools, MACS2, SEACR, IDR, R, and optional ROSE2/Coltron
components. [`containers/cut_tag_pipeline.def`](containers/cut_tag_pipeline.def)
pins the base image and direct packages used by the five active Nextflow
processes. The optional ROSE2 path still requires a custom pinned image. The
legacy [`conda_env_no_build.yml`](conda_env_no_build.yml) remains historical
input rather than the supported container specification.

A biological run also requires a complete adapter/reference bundle configured
through `ref_dir` and `reference_assets`; the repository intentionally contains
only the boundary documentation in [`ref/README.md`](ref/README.md), not
machine-local symlinks.

The next nf-core-oriented step is to split the monolithic sample wrapper into
atomic modules with process-specific containers, software-version channels,
schema validation, nf-test module cases, and MultiQC integration.
