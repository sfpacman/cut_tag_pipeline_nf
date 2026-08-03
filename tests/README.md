# Stage 3 tests

Stage 3 tests configurable output directories, filename templates, reference
assets, analysis settings, and sample run manifests with deliberately custom
values.

## Test 1: stub workflow logic

```bash
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_stub.nf.test
```

The test enables `-stub-run`, expects six successful tasks, and verifies 97
zero-byte outputs listed in `tests/expected/stub_outputs.txt`. Generated
`sample-run-manifest.tsv` files are non-empty and checked separately.

## Test 2: executable orchestration fixture

```bash
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_actual.nf.test
```

The test executes every process `script:` block with deterministic fixture
wrappers and verifies 105 non-empty outputs. It checks:

- samples receive their declared negative/background control files;
- pooled BAM inputs are ordered by `replicate_number`;
- IDR receives two replicate peaks and the pooled peak; and
- post-processing receives all completed sample directories.

This is an orchestration test, not biological validation of external tools.

## Local validation without Nextflow

`tests/validate_repository.py` guards both remediation boundaries. P0 coverage
checks portable symlinks, one workflow entry point, machine-independent source
paths, named wrapper interfaces, and the fragment-length helper. P1 coverage
checks 64-bit integer parsing, strict CSV/YAML field and alias handling,
stage-safe sample-directory basenames, rendered file topology, and an
executable alignment fixture that requires explicit BAM output while using
paths with spaces. Container coverage checks the immutable base-image digest,
exact direct package pins, definition sections, all five process selectors,
Singularity/Apptainer profiles, host-only fixture defaults, and explicit
unverified-build documentation. It does not build a SIF image.

```bash
python3 tests/generate_expected_output_manifests.py
python3 tests/validate_repository.py
./tests/smoke_actual_fixtures.sh
```

Or run all available checks:

```bash
./tests/run_tests.sh
```

Set `REQUIRE_NF_TEST=true` to fail when Nextflow or nf-test is unavailable.
