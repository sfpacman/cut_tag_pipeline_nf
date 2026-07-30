# Stage 2 static validation report

Generated: 2026-07-29

The stage-two handoff adds CSV ingestion and two pipeline-level tests while
retaining the YAML interface and the original control/treatment/replicate
dataflow. Detailed test boundaries and commands are in
[`TEST_VALIDATION.md`](TEST_VALIDATION.md).

| Check | Status | Detail |
|---|---:|---|
| CSV parser present | **PASS** | `splitCsv(header: true, strip: true)` normalizes CSV rows through `normaliseSamples()` |
| CSV/YAML exclusivity | **PASS** | Simultaneous `--input` and YAML `samples:` values are rejected |
| CSV suffix validation | **PASS** | `.csv` and `.csv.gz` accepted |
| Relative FASTQ resolution | **PASS** | CSV-relative FASTQs resolve from the samplesheet parent directory |
| Shared metadata validation | **PASS** | IDs, roles, controls, paired FASTQs, peak callers, booleans, and replicate groups validated for both formats |
| Process declarations | **PASS** | `RUN_CONTROL`, `RUN_SAMPLE_WITH_CONTROL`, `RUN_POOLED_MACS2`, `RUN_IDR`, `RUN_POST_PROCESSING` |
| Control synchronization | **PASS** | Treatment and pooled branches use keyed `combine(..., by: 0)` joins |
| Replicate grouping | **PASS** | `groupTuple(by: 0)` plus integer replicate sorting |
| Stub contracts | **PASS** | Five `stub:` blocks create zero-byte expected outputs |
| Stub manifest | **PASS** | 74 unique output paths |
| Non-stub fixture manifest | **PASS** | 53 unique output paths |
| Shell syntax | **PASS** | All repository and fixture `.sh` files pass `bash -n` |
| Fixture integration smoke test | **PASS** | Control provenance, replicate order, IDR input, and post-processing input checks passed |
| Nextflow execution | **NOT RUN** | Nextflow is unavailable in this environment |
| nf-test execution | **NOT RUN** | nf-test is unavailable in this environment |
| Biological toolchain execution | **NOT RUN** | Complete references and locked software environments are not available |

## Reproduce static checks

```bash
./tests/validate_repository.py
./tests/smoke_actual_fixtures.sh
```

## Required runtime checks

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf -profile test_stub -stub-run --outdir test_stub_results
NXF_SYNTAX_PARSER=v2 nextflow run run.nf -profile test_actual --outdir test_actual_results
NXF_SYNTAX_PARSER=v2 nf-test test tests/run_stub.nf.test tests/run_actual.nf.test
```
