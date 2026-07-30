# Stage 3 tests

Stage 3 tests the configurable output contract with deliberately non-default
folders, filenames, genome token, aligner token, and MAPQ value. A passing test
therefore demonstrates that the workflow is not succeeding through the legacy
`alignment/bam`, `peak_calling`, or `hg38` conventions.

## Static validation

```bash
python3 tests/validate_repository.py
```

This validates CSV relationships and compressed FASTQs, regenerates and checks
the output manifests, checks the five-process workflow structure, audits active
scripts for machine-specific and legacy path literals, and runs `bash -n` over
all shell scripts.

## Executable fixture smoke test

```bash
./tests/smoke_actual_fixtures.sh
```

This does not invoke Nextflow. It executes the Stage 3 named shell interfaces
with generated `contract.tsv` files and verifies 105 non-empty outputs. The
checks cover control provenance, numeric replicate order, pooled MACS2 input,
IDR input, post-processing, and rejection of the old output tree.

## `run_stub.nf.test`

This runs the complete workflow in `-stub-run` mode. It expects:

- 1 `RUN_CONTROL` task
- 2 `RUN_SAMPLE_WITH_CONTROL` tasks
- 1 `RUN_POOLED_MACS2` task
- 1 `RUN_IDR` task
- 1 `RUN_POST_PROCESSING` task

The test requires all 97 entries in `expected/stub_outputs.txt` to exist as
zero-byte files. Per-sample contracts are intentionally non-empty and checked
separately.

## `run_actual.nf.test`

This executes the real Nextflow `script:` blocks with deterministic fixture
wrappers in `fixtures/actual/`. It requires all 105 entries in
`expected/actual_outputs.txt` to be non-empty and inspects provenance markers.
This is an orchestration integration test, not biological validation of the
external bioinformatics tools.

## Commands

```bash
# Static checks, executable fixture smoke test, and formal nf-test cases when
# both Nextflow and nf-test are installed.
./tests/run_tests.sh

# Fail rather than skip when the formal runtimes are absent.
REQUIRE_NF_TEST=true ./tests/run_tests.sh

# Individual formal tests.
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_stub.nf.test
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_actual.nf.test
```
