# Stage 3 change log

## P0 debug/readability remediation

The 2026-07-31 P0 pass removes portability and entrypoint hazards before any
new workflow features:

- broken absolute symlinks for the Bowtie2 index and adapter FASTA were removed
  and replaced with documented external-reference placeholders;
- `run.nf` is now the only workflow entry point; stale debug/WDL/location files
  and the workstation-specific legacy launcher were removed;
- debug and example directories now document the supported Stage 3 profiles
  and launch commands;
- `get_fragmentLen.sh` now uses strict shell mode and named `--bam`/`--output`
  options; and
- repository validation now covers symlink targets, all tracked source paths,
  entrypoint uniqueness, wrapper help/interfaces, and an executable
  fragment-length helper fixture.

See [`STAGE3_DEBUG_READABILITY_REAUDIT.md`](STAGE3_DEBUG_READABILITY_REAUDIT.md)
for the recovered audit scope, evidence, and deferred work.

## P1 correctness/readability remediation

The 2026-07-31 P1 pass closes the next repository-derived defects without
adding workflow features:

- integer analysis values now use Groovy `Long`, allowing the default
  `effective_genome_size` of `2913022398`;
- included-region alignment filtering explicitly requests BAM output from
  `samtools view`;
- CSV/YAML sample records reject unknown fields and conflicting populated
  aliases rather than silently ignoring or selecting them;
- `{sample}` must occur in the final segment of `sample_dir_template`, keeping
  basenames unique when post-processing stages completed sample directories;
- rendered sample, replicate-group, and run-level files are checked for exact
  duplicates and file/descendant path conflicts; and
- repository validation contains boundary and executable fake-tool guards for
  these fixes.

Stage 3 moves output/reference assumptions from shell implementations into a
validated Nextflow configuration and records exact per-sample paths in a sample
run manifest.

## Functional changes

- CSV and YAML sample ingestion share one normalization path.
- Output folders and filenames derive from `output_directories` and
  `output_filename_templates`.
- Reference paths derive from `reference_assets` relative to `ref_dir`.
- Genome ID and numeric analysis values derive from `analysis`.
- Sample-directory basenames must contain `{sample}` and replicate-group
  directories must contain `{replicate_group}`.
- Final-result basenames must remain sample-specific; duplicate files and
  blocking file/directory layouts fail before task scheduling.
- `run_cut_tag.sh` and helper scripts use named interfaces and explicit files.
- Pooled MACS2, IDR, QC, and final-result aggregation use rendered paths.
- Machine-specific absolute references and executable-script genome constants
  were removed.
- Stub and non-stub tests use custom output paths to prove abstraction.

## Terminology refinement

The terminology pass replaces overloaded or implementation-specific names:

- resolved settings are called pipeline configuration;
- per-sample TSV metadata is called a sample run manifest;
- test path lists are called expected-output manifests;
- directory settings use `*_dir` and `*_dir_template` suffixes;
- `runtime` is split into `analysis`, `software`, and `execution` metadata;
- reference keys state whether a value is a FASTA, BED, chromosome-size file,
  or Bowtie2 index prefix; and
- the ineffective `final_peak` setting was removed.

Per user direction, `role: sample` remains unchanged because `control` denotes
a negative/blank background control. BAM-stage key names are also unchanged.
See [`TERMINOLOGY.md`](TERMINOLOGY.md).
