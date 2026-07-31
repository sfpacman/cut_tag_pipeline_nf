# Stage 3 debug/readability re-audit — P0 remediation

- Date: 2026-07-31
- Base bundle head: `ab8393b` (`refactor/clear-terminology`)
- Remediation branch: `fix/stage3-p0-debug-readability`
- P0 implementation commit: `3892699`

## Recovery note

The complete Git bundle supplied for this continuation did not contain a file
named `STAGE3_DEBUG_READABILITY_REAUDIT.md` in its referenced history or as a
dangling object. This file records a repository-derived re-audit of the named
scope and the P0 remediation applied to the bundled `ab8393b` snapshot. It does
not claim to reproduce text that was absent from the bundle.

No new workflow features were started in this pass.

## P0 findings and closure

| ID | Verified failure in the bundled snapshot | Risk | Resolution | Status |
|---|---|---|---|---:|
| P0-REF-01 | `ref/bowtie2_idx` was a tracked broken absolute symlink to `/media/Data03/public_data/Genome/bowtie2_idx` | A fresh clone silently inherited a workstation-only reference path and could not perform a biological run | Removed the symlink, added explicit reference placeholders and guidance, and added a repository-wide symlink portability check | **CLOSED** |
| P0-REF-02 | `ref/trimmomatic/adapters/NEBNext-PE.fa` was a tracked broken absolute symlink to `/media/Data03/public_data/Genome/NEBNext-PE.fa` | Trimming depended on an untracked machine-local adapter file while validation reported the tree portable | Removed the symlink, documented the required external adapter asset, and covered it with the same portability check | **CLOSED** |
| P0-ENTRY-01 | The tree exposed several executable-looking but unsupported entry points: a non-compiling `debug/test_cut_run.nf`, its obsolete positional wrapper and missing-input samplesheet, an incomplete `cut_tag_v1.wdl`, stale location YAML files, and a host-specific launch script | A maintainer could run code that bypassed Stage 3 validation, used stale interfaces, or failed for reasons unrelated to `run.nf` | Removed the dead entry points, retained their history in Git, documented the supported debug/example commands, and asserted that `run.nf` is the sole workflow entry point | **CLOSED** |
| P0-QC-01 | `get_fragmentLen.sh` used unquoted positional arguments, had no strict shell mode, no validation, and no `--help` interface | Paths containing whitespace could be split, upstream `samtools` failures could be masked by the pipeline, and the helper diverged from the named wrapper contract | Added `set -euo pipefail`, `--bam`/`--output`, required-input checks, output-parent creation, caller/interface validation, and a fake-`samtools` executable test using paths with spaces | **CLOSED** |

## Regression controls added

`tests/validate_repository.py` now verifies that:

- tracked symlinks are relative, repository-local, and resolve;
- tracked workflow, configuration, and shell/R sources contain no
  machine-specific absolute paths;
- reference placeholders and their boundary documentation exist;
- removed Stage 2/debug entry points do not return;
- `run.nf` is the only tracked `.nf` or `.wdl` workflow entry point;
- all public wrappers, including `get_fragmentLen.sh`, are executable and
  accept `--help`;
- callers pass only options accepted by their target wrappers; and
- the fragment-length helper handles named paths containing spaces and
  produces the expected paired-fragment counts.

## Verification performed

| Check | Result |
|---|---:|
| `python3 tests/validate_repository.py` | **PASS** |
| `bash tests/smoke_actual_fixtures.sh` | **PASS** — 105 non-empty outputs |
| Shell syntax through repository validation | **PASS** — 30 scripts |
| Nextflow parser/runtime | **NOT RUN** — `nextflow` is unavailable in this environment |
| nf-test | **NOT RUN** — `nf-test` is unavailable in this environment |
| Biological toolchain | **NOT RUN** — complete references and reproducible process environments are intentionally not bundled |

## Deferred work

The P0 pass deliberately does not begin the next feature phase. The known
nf-core-oriented work remains: split `run.nf` and the monolithic sample wrapper
into atomic DSL2 modules/subworkflows, add schema-driven parameter and
samplesheet validation, attach containers and software-version reporting, add
module-level nf-tests, and integrate MultiQC.
