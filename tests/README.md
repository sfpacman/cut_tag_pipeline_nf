# Tests

The repository contains two nf-test pipeline tests for `run.nf`.

## `run_stub.nf.test`

Purpose: validate CSV parsing, channel logic, task cardinality, output paths, and
stub contracts without bioinformatics software.

Expected task count:

- 1 `RUN_CONTROL`
- 2 `RUN_SAMPLE_WITH_CONTROL`
- 1 `RUN_POOLED_MACS2`
- 1 `RUN_IDR`
- 1 `RUN_POST_PROCESSING`

The test reads `expected/stub_outputs.txt` and requires all 74 listed files to
exist with size zero.

## `run_actual.nf.test`

Purpose: execute the real Nextflow `script:` sections rather than the `stub:`
sections. Lightweight fixture wrappers under `fixtures/actual/` replace the
external bioinformatics programs and produce deterministic non-empty outputs.
They fail if control dependencies, replicate ordering, pooled inputs, IDR
inputs, or post-processing inputs are incorrect.

The test reads `expected/actual_outputs.txt` and requires all 53 listed files to
exist and be non-empty. It also checks provenance markers inside selected files.

This is an orchestration integration test, not biological validation of the
legacy toolchain.

## Commands

```bash
# Both nf-test cases
./tests/run_tests.sh

# One case
nf-test test tests/run_stub.nf.test
nf-test test tests/run_actual.nf.test

# Fixture scripts without Nextflow/nf-test
./tests/smoke_actual_fixtures.sh
```

`nf-test.config` enables trace collection so each pipeline test can assert the
number of succeeded and failed tasks.
