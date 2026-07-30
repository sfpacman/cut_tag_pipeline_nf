# Stage 2 DSL2 runner

`run.nf` is the orchestration layer for the CUT&Tag migration. It accepts either:

1. a CSV samplesheet through `--input`; or
2. a YAML parameter file containing a `samples:` list through `-params-file`.

The two input modes are mutually exclusive. Both are normalized by the same
`normaliseSamples()` function before channels are constructed, so controls,
treatments, replicate groups, and output naming follow one validation contract.

## Run with a CSV samplesheet

Copy `config/run.example.csv`, replace the FASTQ paths, and run:

```bash
nextflow run run.nf \
  --input config/run.csv \
  --outdir results \
  -resume
```

Relative FASTQ paths in a CSV are resolved relative to the samplesheet's parent
directory. Absolute paths and URI-style paths such as `s3://...` are preserved.
Both `.csv` and `.csv.gz` samplesheets are accepted.

The canonical columns are:

| Column | Required | Meaning |
|---|---:|---|
| `id` | yes | Unique filesystem-safe sample ID |
| `role` | no | `control` or `sample`; defaults to `sample` |
| `group` | no | Biological group used to collect treatment replicates; defaults to `id` |
| `replicate` | no | Positive integer unique within a treatment group; defaults to `1` |
| `control_id` | treatment only | `id` of the control used by this treatment |
| `fastq_1` | yes | Read 1 FASTQ |
| `fastq_2` | yes | Read 2 FASTQ |
| `peak_caller` | no | `macs2` or `seacr`; defaults to the pipeline-level value |
| `is_tf` | no | Sample-level boolean override |
| `skip_trimmed` | no | Sample-level boolean override |
| `run_rose2` | no | Sample-level boolean override |
| `spikein` | no | Sample-level boolean override |
| `pool_replicates` | no | Include this treatment in pooled analysis |

Accepted compatibility aliases are `sample` or `sample_name` for `id`,
`sample_role` for `role`, `sample_group_name` for `group`, `rep` for
`replicate`, `control` for `control_id`, `fastq1` or `r1` for `fastq_1`,
`fastq2` or `r2` for `fastq_2`, and `peakcaller` for `peak_caller`.

Blank optional CSV cells inherit the corresponding pipeline default. Boolean
values accept `true/false`, `yes/no`, `y/n`, and `1/0`.

## Run with YAML

The original YAML interface remains available:

```bash
nextflow run run.nf \
  -params-file config/run.example.yaml \
  -resume
```

Do not also supply `--input` when the YAML contains a `samples:` list.

## Dataflow logic

1. Every control runs independently through `RUN_CONTROL`.
2. Each treatment is keyed by `control_id` and combined with the completed
   control BAM and bedGraph. The treatment task is schedulable only after those
   matching control files exist.
3. Completed MACS2 treatments with `pool_replicates: true` are grouped by
   `group`, sorted by the numeric `replicate` field, and pooled when at least two
   members exist.
4. IDR runs only for groups with exactly two replicates because the retained
   wrapper accepts two replicate peak files.
5. `collect()` creates the all-samples barrier used by root-level QC and result
   organization. Post-processing and pooled/IDR analysis are otherwise separate
   downstream branches.

## Test 1: stub logic and output contract

This test parses the CSV fixture, executes the complete workflow in Nextflow
stub mode, checks the six expected tasks, and verifies 74 zero-byte placeholder
files.

With nf-test:

```bash
nf-test test tests/run_stub.nf.test
```

Or run the profile directly for inspection:

```bash
nextflow run run.nf \
  -profile test_stub \
  -stub-run \
  --outdir stub_results
```

The expected relative paths are listed in
`tests/expected/stub_outputs.txt`. Every process has a `stub:` block, so the
logic test does not invoke the bioinformatics tools.

## Test 2: non-stub orchestration integration test

This test does not use `-stub-run`. It executes every process `script:` block
against deterministic executable fixture wrappers. The wrappers write non-empty
marker files and assert:

- treatment BAM/bedGraph inputs came from the declared control;
- pooled BAM inputs contain both replicates in numeric replicate order;
- IDR receives the two individual peaks and the pooled peak;
- post-processing receives all three completed sample directories.

Run with nf-test:

```bash
nf-test test tests/run_actual.nf.test
```

Run both tests:

```bash
tests/run_tests.sh
```

A tool-independent smoke test of the same executable fixture wrappers is also
provided:

```bash
tests/smoke_actual_fixtures.sh
```

The integration test validates orchestration and file contracts; it is not a
scientific validation of FastQC, Bowtie2, MACS2, IDR, deepTools, or the R QC
code. A real-tool test requires complete references and reproducible per-process
software environments.

## Configure a biological run

Replace the FASTQ paths in `config/run.example.csv` or
`config/run.example.yaml`, provide complete references, and run with an
environment that supplies all commands used by the retained shell wrappers.
The archived `conda_env_no_build.yml` is a legacy export and is not a complete
software lock for this runner. The next nf-core migration stage should replace
these monolithic wrappers with atomic modules, containers, versions channels,
a schema, and MultiQC integration.
