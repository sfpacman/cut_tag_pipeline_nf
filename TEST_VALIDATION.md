# Stage 2 test and validation report

Generated: 2026-07-29

This report distinguishes tests that were **defined**, checks that were
**executed in this handoff environment**, and checks that still require a machine
with Nextflow and the biological toolchain installed.

## Test definitions added

### 1. Stub logic and output-contract test

File: `tests/run_stub.nf.test`

The test runs `run.nf` with `-stub-run` and the CSV fixture
`tests/data/samplesheet.csv`. It verifies:

- CSV samplesheet parsing;
- one control task;
- two treatment tasks released through the matching control;
- one pooled MACS2 task;
- one IDR task;
- one post-processing task;
- zero failed tasks and six successful tasks in total; and
- all 74 paths in `tests/expected/stub_outputs.txt` exist as zero-byte files.

Every process in `run.nf` has a `stub:` section. The stub test therefore checks
the channel graph and output contract without invoking FastQC, Bowtie2, MACS2,
IDR, deepTools, Picard, Trimmomatic, or R.

### 2. Non-stub orchestration integration test

File: `tests/run_actual.nf.test`

This test does **not** use `-stub-run`. It executes every process `script:` block
with deterministic executable wrappers under `tests/fixtures/actual/`. The
wrappers fail unless the workflow supplies the expected inputs. The test
verifies:

- 1 control + 2 treatment + 1 pooled + 1 IDR + 1 post-processing task;
- all 53 paths in `tests/expected/actual_outputs.txt` are non-empty;
- each treatment receives the BAM and bedGraph from `IgG_rep1`;
- pooled peak calling receives replicate 1 before replicate 2;
- IDR receives both replicate peaks plus the pooled peak; and
- post-processing receives all three completed sample directories.

This is an executable, non-stub integration test of the Nextflow orchestration.
It is not a scientific validation of the retained legacy bioinformatics
programs.

## Checks executed in this environment

| Check | Status | Result |
|---|---:|---|
| CSV fixture structure and relationships | **PASS** | One control, two treatments, valid `control_id`, ordered replicates 1 and 2 |
| CSV-relative FASTQ paths | **PASS** | All six files resolve relative to the samplesheet |
| FASTQ gzip integrity | **PASS** | All six gzip streams are readable |
| Stub output manifest | **PASS** | 74 unique relative paths |
| Non-stub output manifest | **PASS** | 53 unique relative paths |
| `run.nf` static graph checks | **PASS** | Five processes, five stubs, two keyed control combines, replicate grouping and numeric sorting |
| Strict-syntax-oriented static checks | **PASS** | Explicit channel declaration; no unsupported `for` loop in the CSV alias helper; balanced delimiters |
| Shell syntax | **PASS** | `bash -n` accepted every repository and fixture shell script |
| Python helper syntax | **PASS** | Test helper modules compile |
| Executable fixture smoke test | **PASS** | Produced 53 non-empty outputs and preserved control and replicate provenance |
| Archive-independent fixture cleanup | **PASS** | Smoke-test output is created in a temporary directory and removed unless explicitly retained |

Executed commands:

```bash
./tests/validate_repository.py
./tests/smoke_actual_fixtures.sh
find script tests/fixtures tests -type f -name '*.sh' -print0 \
  | xargs -0 -n1 bash -n
python3 -m py_compile tests/assert_manifest.py tests/validate_repository.py
```

The fixture smoke test reported:

```text
PASS: 53 nonempty outputs match tests/expected/actual_outputs.txt
PASS: executable fixture scripts preserve control dependencies and replicate ordering
```

## Runtime checks not executable here

| Check | Status | Reason |
|---|---:|---|
| `nextflow run ... -stub-run` | **NOT RUN** | No Nextflow executable is installed in the handoff container |
| `nf-test test tests/run_stub.nf.test` | **NOT RUN** | No nf-test executable is installed in the handoff container |
| `nf-test test tests/run_actual.nf.test` | **NOT RUN** | No nf-test/Nextflow runtime is installed in the handoff container |
| Biological execution with legacy wrappers | **NOT RUN** | Complete references and reproducible software environments are not present |

The test files are therefore delivered as reviewed test definitions, with
static validation and direct execution of their deterministic fixture wrappers.
They still require one human run with Nextflow/nf-test to confirm parser and
runtime compatibility on the target system.

## Commands for the required human runtime check

From the repository root:

```bash
# Direct Nextflow stub run: blank output contract
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub \
  -stub-run \
  --outdir test_stub_results

# Direct non-stub integration run: deterministic non-empty fixture outputs
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual \
  --outdir test_actual_results

# Both formal nf-test cases
NXF_SYNTAX_PARSER=v2 nf-test test \
  tests/run_stub.nf.test \
  tests/run_actual.nf.test
```

Or use:

```bash
NXF_SYNTAX_PARSER=v2 ./tests/run_tests.sh
```

Expected task cardinality for either workflow test:

```text
RUN_CONTROL                 1
RUN_SAMPLE_WITH_CONTROL     2
RUN_POOLED_MACS2            1
RUN_IDR                     1
RUN_POST_PROCESSING         1
TOTAL                       6
```

## Biological-test boundary

A real-tool regression test should be added only after the migration supplies:

- a complete small reference bundle;
- working adapter and Bowtie2 index paths;
- per-process containers or locked Conda environments;
- test data small enough for CI; and
- biologically meaningful assertions such as BAM validity, peak counts,
  FRiP/QC ranges, and version capture.

Until then, `tests/run_actual.nf.test` is correctly scoped as a non-stub
orchestration integration test rather than a biological truth test.
