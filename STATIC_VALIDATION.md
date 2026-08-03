# Stage 3 static validation report

Generated: 2026-07-31

| Check | Status | Detail |
|---|---:|---|
| CSV and YAML ingestion | **PASS** | Both normalize through `normaliseSamples()`; simultaneous modes, unknown fields, and conflicting populated aliases are rejected |
| Configuration defaults | **PASS** | Directory, filename-template, reference-asset, and analysis defaults are centralized in `nextflow.config` |
| Numeric configuration | **PASS** | Integer analysis values use signed 64-bit parsing; the default effective genome size is above the 32-bit boundary |
| Partial override merge | **PASS** | Unknown/empty keys are rejected and user overrides are merged with defaults |
| Output-path validation | **PASS** | Output directories are safe relative paths; sample basenames remain unique for staging; filename templates cannot contain `/` |
| Template rendering | **PASS** | Unknown placeholders, missing identity tokens, duplicate files, blocking file/descendant layouts, and non-unique final basenames fail early |
| Sample run manifests | **PASS** | Sample, analysis, software, execution, reference, directory, and exact file metadata are materialized as TSV |
| Role semantics | **PASS** | `control` remains negative/background control and non-control records remain `role: sample` |
| Process declarations | **PASS** | Five processes and five `stub:` blocks |
| Control synchronization | **PASS** | Sample and pooled branches use keyed `combine(..., by: 0)` joins |
| Replicate grouping | **PASS** | `groupTuple(by: 0)` followed by numeric `replicate_number` sorting |
| Configured publishing | **PASS** | Sample, pooled, IDR, and nested post-processing roots retain configured paths |
| Tracked symlink portability | **PASS** | No absolute, repository-external, or broken tracked symlink remains |
| Workflow entrypoint hygiene | **PASS** | `run.nf` is the only tracked `.nf`/`.wdl` entry point; obsolete debug/WDL launchers are absent |
| Hard-coded path audit | **PASS** | No machine-specific absolute path in tracked workflow, configuration, shell, R, YAML, or symlink targets |
| Reference boundary | **PASS** | Unbundled Bowtie2 and adapter assets use documented placeholders rather than workstation links |
| Shell interfaces | **PASS** | Active and retained wrappers use named, explicit input/output options |
| Fragment-length helper | **PASS** | Strict named interface is executable-tested with whitespace-containing paths and deterministic fake `samtools` output |
| Alignment region filter | **PASS** | Executable fake-tool coverage requires explicit BAM mode and validates whitespace-containing inputs/outputs |
| Caller/parser compatibility | **PASS** | Dispatcher options are checked against target wrapper parsers |
| Stub expected-output manifest | **PASS** | 97 unique relative paths under custom roots |
| Integration expected-output manifest | **PASS** | 105 unique relative paths under custom roots |
| Shell syntax | **PASS** | `bash -n` accepts all 30 shell scripts |
| Executable fixture smoke test | **PASS** | 105 non-empty outputs; control, replicate, pooled, IDR, and post-processing provenance preserved |
| Terminology audit | **PASS** | User-facing configs/tests use canonical names; legacy sample aliases are restricted to parser compatibility |
| Nextflow execution | **NOT RUN** | Nextflow executable is unavailable in this environment |
| nf-test execution | **NOT RUN** | nf-test executable is unavailable in this environment |
| Biological toolchain execution | **NOT RUN** | Complete references and locked per-process environments are not present |

## Reproduce available checks

```bash
python3 tests/validate_repository.py
./tests/smoke_actual_fixtures.sh
```

or:

```bash
./tests/run_tests.sh
```

## Required target-system checks

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub -stub-run --outdir test_stub_results

NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual --outdir test_actual_results

NXF_SYNTAX_PARSER=v2 nf-test test \
  tests/run_stub.nf.test tests/run_actual.nf.test
```
