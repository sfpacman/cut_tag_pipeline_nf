# Stage 3 test and validation report

Generated: 2026-07-31

This report distinguishes checks executed in the handoff environment from
formal Nextflow/nf-test runs that require the target development system.

## Test definitions

### 1. Stub workflow-logic and expected-output test

File: `tests/run_stub.nf.test`

The test uses CSV input, `-stub-run`, and a deliberately custom pipeline
configuration. It verifies:

- 1 control, 2 samples, 1 pooled MACS2, 1 IDR, and 1 post-processing task;
- six successful tasks and zero failed tasks;
- all 97 entries in `tests/expected/stub_outputs.txt` exist and are zero bytes;
- generated sample run manifests exist and are non-empty;
- the filtered-BAM path uses `mapping/bam`, `testref`, Bowtie2, and MAPQ 7; and
- the legacy sample output tree is absent.

### 2. Non-stub orchestration integration test

File: `tests/run_actual.nf.test`

This test executes each Nextflow process `script:` block with deterministic
fixture wrappers. It verifies:

- the same six-task cardinality;
- all 105 entries in `tests/expected/actual_outputs.txt` are non-empty;
- samples receive BAM and bedGraph files from `IgG_rep1`;
- pooled input order is replicate 1 then replicate 2;
- IDR receives both individual peaks and the pooled peak;
- post-processing receives all three sample directories and manifests; and
- final summaries preserve control provenance.

This is an orchestration/interface integration test, not a biological truth
test of external programs.

## Checks executed in this environment

| Check | Status | Result |
|---|---:|---|
| CSV fixture structure | **PASS** | One background control, two `role: sample` records, valid `control_id`, replicate numbers 1 and 2 |
| Sample metadata guard | **PASS** | Accepted aliases are centralized; unknown keys and simultaneously populated aliases fail before extraction |
| CSV-relative FASTQs | **PASS** | All six files resolve relative to the samplesheet |
| FASTQ gzip integrity | **PASS** | All six streams are readable |
| Expected-output generation | **PASS** | 97 stub paths and 105 integration paths; no duplicates or absolute paths |
| Custom output configuration | **PASS** | Expected paths use only `artifacts/` and `reports/` roots |
| Output topology guard | **PASS** | Sample basenames remain stage-safe and sample/group/run files cannot block descendant paths |
| `run.nf` structural audit | **PASS** | Five processes/stubs, keyed control joins, grouping, numeric sorting, strict sample fields, balanced delimiters |
| Configuration-default audit | **PASS** | Defaults centralized in `nextflow.config`; overrides validated in `run.nf` |
| Numeric boundary audit | **PASS** | `effective_genome_size` is parsed as signed 64-bit and the default exceeds the signed 32-bit limit |
| Terminology audit | **PASS** | Canonical configuration and manifest names used; requested role/BAM terms retained |
| Repository portability audit | **PASS** | No absolute/broken tracked symlink and no machine-specific path in tracked source files |
| Workflow entrypoint audit | **PASS** | `run.nf` is the sole tracked workflow entry point; obsolete debug/WDL launchers are absent |
| Reference placeholder audit | **PASS** | Required external Bowtie2 and adapter assets are documented without workstation links |
| Hard-coded path audit | **PASS** | No machine-specific path or legacy layout in active workflow/shell scripts |
| Shell syntax | **PASS** | All 30 shell scripts pass `bash -n` |
| Wrapper call interfaces | **PASS** | Workflow/dispatcher calls pass options recognized by target wrappers |
| Fragment helper execution | **PASS** | Named `--bam`/`--output` paths containing spaces produce expected counts with fake `samtools` |
| Alignment helper execution | **PASS** | Fake Bowtie2/`samtools` fixture requires explicit `samtools view -b` and verifies paths with spaces, depth, and log output |
| Fixture sample-manifest generation | **PASS** | Per-sample TSV manifests use the production key schema |
| Executable fixture smoke test | **PASS** | 105 non-empty outputs and all dependency/provenance checks passed |
| Git tracking | **PASS** | P0 remains on `fix/stage3-p0-debug-readability`; P1 is tracked on `fix/stage3-p1-debug-readability` with focused commits |

Observed fixture result:

```text
PASS: 105 nonempty outputs match tests/expected/actual_outputs.txt
PASS: custom output configuration preserves control dependencies and replicate ordering
```

## Formal runtime checks not executable here

| Check | Status | Reason |
|---|---:|---|
| Direct Nextflow stub run | **NOT RUN** | No `nextflow` executable |
| Direct fixture-backed Nextflow run | **NOT RUN** | No `nextflow` executable |
| `run_stub.nf.test` | **NOT RUN** | No `nf-test`/Nextflow runtime |
| `run_actual.nf.test` | **NOT RUN** | No `nf-test`/Nextflow runtime |
| Real bioinformatics execution | **NOT RUN** | Complete references and reproducible tool environments are unavailable |

## Required target-system commands

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub -stub-run --outdir test_stub_results

NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual --outdir test_actual_results

NXF_SYNTAX_PARSER=v2 nf-test test \
  tests/run_stub.nf.test tests/run_actual.nf.test
```

Expected task cardinality:

```text
RUN_CONTROL                 1
RUN_SAMPLE_WITH_CONTROL     2
RUN_POOLED_MACS2            1
RUN_IDR                     1
RUN_POST_PROCESSING         1
TOTAL                       6
```
