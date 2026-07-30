# CUT&Tag pipeline — Nextflow DSL2 migration

This repository contains the **Stage 3** DSL2 runner in [`run.nf`](run.nf).
Stage 3 keeps the original control/treatment/replicate execution model and adds
one configurable contract for output directories, filenames, reference paths,
and runtime genome tokens.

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

CSV and YAML records are normalized by the same validation function. A
treatment is released only after the control named by its `control_id` has
produced the required BAM and bedGraph.

## Configurable output contract

Legacy-compatible defaults are declared once in [`nextflow.config`](nextflow.config):

- `output_layout_defaults`
- `output_naming_defaults`
- `reference_defaults`
- `runtime_defaults`

A run can supply partial override maps named `output_layout`, `output_naming`,
`reference`, and `runtime`. `run.nf` merges and validates those maps, renders
all paths once, and writes a non-empty contract file into every sample output
directory. Shell wrappers read exact `file.*` and `reference.*` values from that
contract rather than reconstructing filenames.

For CSV input, combine a samplesheet with an output-configuration parameter
file:

```bash
nextflow run run.nf \
  -params-file config/output.custom.example.yaml \
  --input config/run.example.csv \
  --outdir results
```

See [`RUN_DSL2.md`](RUN_DSL2.md) for the complete path scopes, allowed template
tokens, and dataflow description.

## Tests

```bash
# Static contract audit and executable fixture integration test.
./tests/run_tests.sh

# Require Nextflow and nf-test rather than allowing a documented skip.
REQUIRE_NF_TEST=true ./tests/run_tests.sh
```

The two formal tests are:

```bash
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_stub.nf.test
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_actual.nf.test
```

Both use a deliberately non-default layout (`mapping/bam`, `peaks/macs2`,
`testref`, and custom filenames). The stub test checks 97 zero-byte process
outputs; the non-stub orchestration test checks 105 non-empty outputs and
control/replicate provenance.

## Software and biological-run boundary

The retained shell wrappers call FastQC, Trimmomatic, Bowtie2, samtools,
Picard, deepTools, bedtools, MACS2, SEACR, IDR, R, and optional ROSE2/Coltron
components. The legacy [`conda_env_no_build.yml`](conda_env_no_build.yml) is not
a complete reproducible lock for all of those programs. A biological run also
requires a complete adapter/reference bundle configured through `ref_dir` and
the `reference` map.

Stage 3 validates orchestration and interfaces. The next nf-core-oriented step
is to split the monolithic sample wrapper into atomic modules with containers,
software-version channels, schema validation, nf-test module cases, and
MultiQC integration.

## Background

The original implementation was based on the
[CUT&Tag Data Processing and Analysis Tutorial](https://yezhengstat.github.io/CUTTag_tutorial/index.html).
The previous prototype remains under `debug/`; use `run.nf` for the DSL2
migration.
