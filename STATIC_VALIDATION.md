# Stage 3 static validation report

Generated: 2026-07-29

Stage 3 makes output layout, filenames, reference-relative paths, and runtime
genome tokens configuration-driven while preserving CSV/YAML sample ingestion
and the control/treatment/replicate dataflow.

| Check | Status | Detail |
|---|---:|---|
| CSV and YAML ingestion | **PASS** | Both normalize through `normaliseSamples()`; simultaneous modes are rejected |
| Contract defaults | **PASS** | Canonical layout, naming, reference, and runtime defaults exist only in `nextflow.config` |
| Partial override merge | **PASS** | `run.nf` rejects unknown/empty keys and merges configured overrides with defaults |
| Output-path validation | **PASS** | Output paths must be safe relative paths; filename templates cannot contain `/` |
| Template rendering | **PASS** | Unknown placeholders, missing sample/group identity tokens, duplicate rendered sample paths, duplicate group outputs, and non-unique final-result basenames fail early |
| Per-sample contracts | **PASS** | Sample metadata, task threads, references, directories, and exact files are materialized as TSV |
| Process declarations | **PASS** | Five processes and five `stub:` blocks |
| Control synchronization | **PASS** | Treatment and pooled branches use keyed `combine(..., by: 0)` joins |
| Replicate grouping | **PASS** | `groupTuple(by: 0)` followed by numeric replicate sorting |
| Configured publishing | **PASS** | Directory outputs retain configured roots; pooled/IDR files retain both configured group roots and distinct basenames; nested post-processing roots are preserved |
| Hard-coded path audit | **PASS** | No machine-specific absolute path or legacy output layout in active workflow/scripts |
| Main-script interfaces | **PASS** | Active and retained optional helpers use named, explicit input/output arguments |
| Call-site compatibility | **PASS** | Options passed by `run.nf`, `run_cut_tag.sh`, and compatibility dispatchers are accepted by each target wrapper parser |
| Stub manifest | **PASS** | 97 unique relative paths under a non-default contract |
| Non-stub manifest | **PASS** | 105 unique relative paths under a non-default contract |
| Shell syntax | **PASS** | `bash -n` accepted all 30 shell scripts |
| Executable fixture smoke test | **PASS** | 105 non-empty outputs; control, replicate, pooled, IDR, and post-processing provenance preserved |
| Nextflow execution | **NOT RUN** | Nextflow executable is unavailable in this environment |
| nf-test execution | **NOT RUN** | nf-test executable is unavailable in this environment |
| Biological toolchain execution | **NOT RUN** | Complete reference bundle and locked per-process environments are not present |

## Reproduce available checks

```bash
python3 tests/validate_repository.py
./tests/smoke_actual_fixtures.sh
```

or:

```bash
./tests/run_tests.sh
```

The combined script runs available checks and prints a documented skip when
Nextflow/nf-test are absent. Set `REQUIRE_NF_TEST=true` to make absence fatal.

## Required human runtime checks

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub -stub-run --outdir test_stub_results

NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual --outdir test_actual_results

NXF_SYNTAX_PARSER=v2 nf-test test \
  tests/run_stub.nf.test tests/run_actual.nf.test
```
