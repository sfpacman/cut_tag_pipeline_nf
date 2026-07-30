# Stage 3 change log

Stage 3 moves output/reference assumptions from shell implementations into a
validated Nextflow configuration and records exact per-sample paths in a sample
run manifest.

## Functional changes

- CSV and YAML sample ingestion share one normalization path.
- Output folders and filenames derive from `output_directories` and
  `output_filename_templates`.
- Reference paths derive from `reference_assets` relative to `ref_dir`.
- Genome ID and numeric analysis values derive from `analysis`.
- Sample directories must contain `{sample}` and replicate-group directories
  must contain `{replicate_group}`.
- Final-result basenames must remain sample-specific; path collisions fail
  before task scheduling.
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
