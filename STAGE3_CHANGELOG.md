# Stage 3 change log

## Git commits

| Commit | Purpose |
|---|---|
| `66a04e0` | Import Stage 2 baseline |
| `6b86160` | Centralize configurable output contracts and refactor shell interfaces |
| `7a79cac` | Move canonical defaults to configuration and make QC labels genome-agnostic |
| `f376beb` | Preserve configured nested publish paths |
| `9d29301` | Add non-default contract tests, fixtures, manifests, and audits |
| `700d8af` | Normalize retained HOMER/SPP wrapper interfaces |
| `f7e30c2` | Enforce unique output identities and correctly publish pooled/IDR files |
| `9fcaea5` | Verify workflow and dispatcher options against each shell wrapper parser |

The documentation and release-manifest commit follows these implementation
commits. The included Git bundle is the authoritative complete history.

## Functional changes

- CSV/YAML sample ingestion is retained.
- Output folders and filenames derive from validated configuration maps.
- Reference paths are relative to `ref_dir` and recorded in each sample
  contract.
- Sample and group filename templates are validated and rendered once.
- Sample roots must contain `{sample}` and group roots must contain `{group}`.
- Final-result basenames must remain sample-specific; rendered sample and group
  output collisions fail before tasks are scheduled.
- `run_cut_tag.sh` and every active or retained main helper use named
  interfaces and explicit files rather than shared path conventions.
- Pooled MACS2, IDR, QC, and final-result aggregation use configured paths.
- Pooled and IDR publication retains distinct peak and summary filenames under
  the configured group directory.
- Machine-specific absolute references and fixed genome constants were removed
  from executable scripts.
- Stub and non-stub tests use a non-default layout to prove abstraction.
