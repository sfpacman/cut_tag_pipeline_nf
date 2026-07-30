# Stage 3 test and validation report

Generated: 2026-07-29

This report distinguishes checks executed in the handoff environment from the
formal Nextflow/nf-test runs that still require the target development system.

## Test definitions

### 1. Stub workflow-logic and output-contract test

File: `tests/run_stub.nf.test`

The test uses CSV input, `-stub-run`, and a deliberately non-default contract.
It verifies:

- 1 control, 2 treatments, 1 pooled MACS2, 1 IDR, and 1 post-processing task;
- six successful tasks and zero failed tasks;
- all 97 entries in `tests/expected/stub_outputs.txt` exist and are zero bytes;
- generated sample contracts exist and are non-empty;
- the filtered-BAM contract path contains the custom `mapping/bam` directory,
  `testref` genome, `bt2` aligner, and MAPQ 7 name; and
- the legacy sample output tree is absent.

### 2. Non-stub orchestration integration test

File: `tests/run_actual.nf.test`

This test executes every Nextflow process `script:` block with deterministic
fixture wrappers. It verifies:

- the same six-task cardinality;
- all 105 entries in `tests/expected/actual_outputs.txt` are non-empty;
- treatments receive the BAM and bedGraph from `IgG_rep1`;
- pooled input order is replicate 1 then replicate 2;
- IDR receives both individual peaks and the pooled peak;
- post-processing receives all three sample directories and their contracts;
- final summaries preserve control provenance; and
- nested custom publish roots are used instead of legacy paths.

This is an orchestration/interface integration test, not a biological truth
test of external programs.

## Checks executed in this environment

| Check | Status | Result |
|---|---:|---|
| CSV fixture structure | **PASS** | One control, two treatments, valid `control_id`, replicates 1 and 2 |
| CSV-relative FASTQs | **PASS** | All six files resolve relative to the samplesheet |
| FASTQ gzip integrity | **PASS** | All six streams are readable |
| Manifest generation | **PASS** | 97 stub paths and 105 integration paths; no duplicates or absolute paths |
| Non-default contract | **PASS** | Manifests use only `artifacts/` and `reports/` roots |
| `run.nf` structural audit | **PASS** | Five processes/stubs, keyed control joins, grouping, numeric sorting, balanced delimiters |
| Contract-default audit | **PASS** | Defaults centralized in `nextflow.config`; overrides validated in `run.nf` |
| Hard-coded path audit | **PASS** | No machine-specific path or legacy layout in active workflow/shell scripts |
| Shell syntax | **PASS** | All 30 shell scripts pass `bash -n` |
| Wrapper call interfaces | **PASS** | 21 workflow/dispatcher call sites pass only options recognized by their target wrapper parser |
| Fixture contract generation | **PASS** | Exact per-sample TSV contracts generated for custom paths |
| Executable fixture smoke test | **PASS** | 105 non-empty outputs and all dependency/provenance checks passed |
| Git tracking | **PASS** | Baseline, core refactor, default centralization, tests, optional-wrapper normalization, and final output-contract fixes are recorded as separate commits |

Executed aggregate command:

```bash
./tests/run_tests.sh
```

Observed terminal result:

```text
PASS: 105 nonempty outputs match tests/expected/actual_outputs.txt
PASS: custom output contracts preserve control dependencies and replicate ordering
SKIP: formal workflow tests require: nextflow nf-test
```

## Formal runtime checks not executable here

| Check | Status | Reason |
|---|---:|---|
| Direct Nextflow stub run | **NOT RUN** | No `nextflow` executable |
| Direct fixture-backed Nextflow run | **NOT RUN** | No `nextflow` executable |
| `run_stub.nf.test` | **NOT RUN** | No `nf-test`/Nextflow runtime |
| `run_actual.nf.test` | **NOT RUN** | No `nf-test`/Nextflow runtime |
| Real bioinformatics execution | **NOT RUN** | Complete references and reproducible tool environments are unavailable |

An attempted Nextflow installation was also unavailable because outbound DNS
was not available in the container. This does not affect the committed source,
static audit, or direct executable fixture test, but it prevents claiming parser
or Nextflow runtime validation.

## Required target-system commands

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub \
  -stub-run \
  --outdir test_stub_results

NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual \
  --outdir test_actual_results

NXF_SYNTAX_PARSER=v2 nf-test test \
  tests/run_stub.nf.test \
  tests/run_actual.nf.test
```

Expected task cardinality for either formal workflow case:

```text
RUN_CONTROL                 1
RUN_SAMPLE_WITH_CONTROL     2
RUN_POOLED_MACS2            1
RUN_IDR                     1
RUN_POST_PROCESSING         1
TOTAL                       6
```

## Biological validation boundary

A biological regression suite should follow after the migration provides a
tiny complete reference bundle, locked module environments/containers, BAM and
peak validity checks, bounded QC/FRiP expectations, and software-version
capture.
