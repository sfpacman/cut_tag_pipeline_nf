# Stage 3 debug/readability re-audit — P0 and P1 remediation

- Date: 2026-07-31
- Imported bundle head: `ab8393b` (`refactor/clear-terminology`)
- P0 remediation branch: `fix/stage3-p0-debug-readability`
- P1 remediation branch: `fix/stage3-p1-debug-readability`
- P1 implementation commits: `fa63d58`, `98688b1`

## Recovery and scope note

The supplied Git history did not contain the originally named
`STAGE3_DEBUG_READABILITY_REAUDIT.md`; the P0 pass therefore reconstructed the
audit from the repository state at `ab8393b`. That reconstructed file listed P0
closures but did not enumerate P1 findings. The P1 list below is consequently a
repository-derived audit of the post-P0 head (`f6d9c26`), not a claim to
reproduce missing source text.

This pass fixes correctness, diagnostics, and configuration-safety defects
only. It does not add workflow features or begin the deferred nf-core module
migration.

## P0 findings and closure

| ID | Verified failure in the imported snapshot | Risk | Resolution | Status |
|---|---|---|---|---:|
| P0-REF-01 | `ref/bowtie2_idx` was a tracked broken absolute symlink to `/media/Data03/public_data/Genome/bowtie2_idx` | A fresh clone silently inherited a workstation-only reference path and could not perform a biological run | Removed the symlink, added explicit reference placeholders and guidance, and added a repository-wide symlink portability check | **CLOSED** |
| P0-REF-02 | `ref/trimmomatic/adapters/NEBNext-PE.fa` was a tracked broken absolute symlink to `/media/Data03/public_data/Genome/NEBNext-PE.fa` | Trimming depended on an untracked machine-local adapter file while validation reported the tree portable | Removed the symlink, documented the required external adapter asset, and covered it with the same portability check | **CLOSED** |
| P0-ENTRY-01 | The tree exposed several executable-looking but unsupported entry points: a non-compiling debug workflow, its obsolete positional wrapper and missing-input samplesheet, an incomplete WDL, stale location YAML files, and a host-specific launch script | A maintainer could run code that bypassed Stage 3 validation, used stale interfaces, or failed for reasons unrelated to `run.nf` | Removed the dead entry points, retained their history in Git, documented the supported debug/example commands, and asserted that `run.nf` is the sole workflow entry point | **CLOSED** |
| P0-QC-01 | `get_fragmentLen.sh` used unquoted positional arguments, had no strict shell mode, no validation, and no `--help` interface | Paths containing whitespace could be split, upstream `samtools` failures could be masked, and the helper diverged from the named wrapper contract | Added strict shell mode, named `--bam`/`--output` options, required-input checks, output-parent creation, caller/interface validation, and a fake-`samtools` test using paths with spaces | **CLOSED** |

## P1 findings and closure

| ID | Verified failure at the post-P0 head | Risk | Resolution | Status |
|---|---|---|---|---:|
| P1-NUMERIC-01 | `parseInteger()` used Groovy `toInteger()`, while the default human `effective_genome_size` is `2913022398`, above the signed 32-bit maximum (`2147483647`) | The default configuration could fail during workflow initialization before any task was scheduled | Parse integer configuration with `toLong()` and statically assert that the default exercises, and fits within, the signed 64-bit range | **CLOSED** |
| P1-BAM-01 | The included-region filtering command in `align_genome.sh` wrote to a `.bam` path without explicitly requesting BAM output from `samtools view` | Output format depended on implicit tool behavior; a SAM stream with a BAM filename could reach downstream BAM consumers | Added `samtools view -b -L ...` and an executable fake-tool regression test that rejects the call unless `-b` is present | **CLOSED** |
| P1-METADATA-01 | Sample normalization selected the first populated compatibility alias and ignored additional aliases; unrecognized CSV columns or YAML keys were silently ignored | Conflicting columns could silently choose one value, while misspelled fields could fall back to defaults and change an analysis without a clear error | Centralized the accepted field vocabulary, reject unknown keys, and reject more than one populated alias for the same canonical field | **CLOSED** |
| P1-STAGING-01 | `sample_dir_template` only had to contain `{sample}` somewhere. A template such as `{sample}/results` passed validation even though post-processing stages sample directories by basename | Multiple samples could arrive with the same basename (`results`), causing staging collisions or replacement during final aggregation | Require `{sample}` in the final path segment, while still permitting nested layouts such as `cohort/{sample}` | **CLOSED** |
| P1-TOPOLOGY-01 | Rendered output validation detected exact duplicate sample/group files only. It did not detect a configured file that shadows a descendant file or directory, and run-level summary files were not checked against final-result directories | Valid-looking overrides could produce impossible filesystem layouts, fail late, or overwrite a path with a different type | Added one topology validator for sample, replicate-group, and run-level outputs; it rejects duplicate files and files that block descendant files or directories | **CLOSED** |

## Regression controls

`tests/validate_repository.py` now verifies all earlier P0 controls and also
checks that:

- integer configuration uses a signed 64-bit parser and the default effective
  genome size remains a boundary fixture above the 32-bit limit;
- the alignment wrapper requests BAM explicitly and preserves paths containing
  spaces, sequence-depth output, and the aligner log;
- CSV/YAML normalization has one explicit accepted-field vocabulary, rejects
  unknown keys, and rejects simultaneously populated aliases;
- the sample identity token is present in the staged directory basename; and
- sample, replicate-group, and run-level rendered outputs all pass through the
  central file-topology validator.

The workflow-level metadata and layout failures require the Nextflow parser to
execute their Groovy branches. Static regression guards are present here;
formal runtime coverage remains a required target-system check until Nextflow
and nf-test are available.

## Verification performed

| Check | Result |
|---|---:|
| `python3 tests/validate_repository.py` | **PASS** |
| `bash tests/smoke_actual_fixtures.sh` | **PASS** — 105 non-empty outputs |
| `git diff --check` | **PASS** |
| Shell syntax through repository validation | **PASS** — 30 scripts |
| Alignment fake-tool regression | **PASS** — explicit BAM mode and whitespace paths |
| Nextflow parser/runtime | **NOT RUN** — `nextflow` is unavailable in this environment |
| nf-test | **NOT RUN** — `nf-test` is unavailable in this environment |
| Biological toolchain | **NOT RUN** — complete references and reproducible process environments are intentionally not bundled |

## Deferred nf-core-oriented work

The P0/P1 passes deliberately do not begin the feature phase. Remaining
architectural work includes splitting `run.nf` and the monolithic sample wrapper
into atomic DSL2 modules/subworkflows, adding schema-driven parameter and
samplesheet validation, attaching containers and software-version reporting,
adding module-level nf-tests, and integrating MultiQC.

## Container implementation follow-up — 2026-08-02

- Branch: `feat/version-pinned-containers`
- Base: `26aa706` (`fix/stage3-p1-debug-readability`)
- Implementation commit: `ae7a8e3`
- Scope: container definition, runtime profiles, static validation, and documentation only

The implementation keeps `run.nf`, the five process bodies, sample/control
dependencies, output paths, and biological options unchanged. One shared image
is used because the retained wrappers still aggregate multiple tools.

| ID | Finding or requirement | Resolution | Status |
|---|---|---|---:|
| CNT-DEF-01 | No version-controlled Singularity/Apptainer definition was present | Added one shared definition with a digest-pinned micromamba base and exact direct package versions in `containers/environment.yml` | **CLOSED — STATIC** |
| CNT-MAP-01 | No process-to-container mapping or execution profiles were present | Added `conf/containers.config`, mapped all five named processes, and added opt-in `singularity` and `apptainer` profiles | **CLOSED — STATIC** |
| CNT-BEHAVIOR-01 | Container integration must not alter the existing workflow or fixture defaults | Left `run.nf` and wrappers unchanged; existing host profiles remain host-based when used alone; static and fixture smoke checks pass | **CLOSED — STATIC/FIXTURE** |
| CNT-PIN-01 | Direct runtime dependencies needed explicit versions | Pinned the base image by OCI digest and every direct Conda package to an exact version; documented that transitive resolution still occurs at build time | **CLOSED — STATIC** |
| CNT-BUILD-01 | The definition must build and pass `%test` under SingularityCE and Apptainer | Neither runtime is installed in the implementation environment; no image was built | **UNVERIFIED** |
| CNT-RUN-01 | The pipeline must execute with both runtime profiles | Nextflow and nf-test are unavailable, so containerized workflow tests were not run | **UNVERIFIED** |
| CNT-BIO-01 | A biological run must confirm tool and reference compatibility | Complete reference assets and a verified image are not available here | **UNVERIFIED** |
| CNT-ROSE2-01 | The optional ROSE2 branch lacks an accepted pinned source | Excluded it from the shared image and documented the required custom-image override | **DEFERRED** |

### Container verification performed

| Check | Result |
|---|---:|
| `python3 -m py_compile tests/validate_repository.py` | **PASS** |
| `python3 tests/validate_repository.py` | **PASS** |
| `bash tests/smoke_actual_fixtures.sh` | **PASS** — 105 non-empty outputs |
| `bash tests/run_tests.sh` | **PASS for available static/fixture checks; SKIP for Nextflow/nf-test** |
| `git diff --check` | **PASS** |
| Conda dependency solve | **NOT RUN / UNVERIFIED** |
| SingularityCE image build and `%test` | **NOT RUN / UNVERIFIED** — runtime unavailable |
| Apptainer image build and `%test` | **NOT RUN / UNVERIFIED** — runtime unavailable |
| Containerized Nextflow execution | **NOT RUN / UNVERIFIED** — Nextflow unavailable |
| Biological execution | **NOT RUN / UNVERIFIED** — image and reference assets unavailable |
