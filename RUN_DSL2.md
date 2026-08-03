# Stage 3 DSL2 runner

`run.nf` is the sole supported workflow entry point for the CUT&Tag migration.
It accepts CSV or YAML sample metadata, resolves pipeline configuration, and
writes a sample run manifest containing exact paths for the retained shell
scripts. Supported debug profiles are documented in `debug/README.md`; there
is no second debug workflow.

## 1. Sample input

### CSV

```bash
nextflow run run.nf \
  --input config/run.example.csv \
  --outdir results \
  -resume
```

Relative FASTQ paths are resolved relative to the samplesheet parent. Absolute
paths and URI paths such as `s3://...` are preserved. `.csv` and `.csv.gz` are
accepted.

| Column | Required | Meaning |
|---|---:|---|
| `id` | yes | Unique filesystem-safe sample ID |
| `role` | no | `control` or `sample`; default `sample` |
| `replicate_group` | no | Biological replicate group; default `id` |
| `replicate_number` | no | Positive integer unique within a replicate group |
| `control_id` | `role: sample` only | ID of the negative/background control |
| `fastq_1` | yes | Read 1 FASTQ |
| `fastq_2` | yes | Read 2 FASTQ |
| `peak_caller` | no | `macs2` or `seacr` |
| `is_transcription_factor` | no | Select transcription-factor MACS2 settings |
| `skip_trimming` | no | Skip Trimmomatic and use input FASTQs directly |
| `run_rose2` | no | Run optional ROSE2 branch for SEACR samples |
| `use_spike_in` | no | Run spike-in alignment and scaling |
| `include_in_pooled_peak_calling` | no | Include the sample in pooled MACS2 analysis |

Compatibility aliases remain accepted for earlier samplesheets, including
`group`, `replicate`, `is_tf`, `skip_trimmed`, `spikein`, and
`pool_replicates`. New files should use the canonical columns above. Unknown
columns/keys are rejected, and only one populated alias may be supplied for a
canonical field; for example, do not populate both `id` and `sample`.

A `control` record represents a negative or blank control used to correct
background or non-specific binding. Non-control records remain `role: sample`.

### YAML

```bash
nextflow run run.nf \
  -params-file config/run.example.yaml \
  -resume
```

Do not supply both `--input` and a non-empty YAML `samples:` list.

## 2. Pipeline configuration

Stage 3 separates canonical defaults from run-specific overrides.

| Defaults in `nextflow.config` | Run override map | Purpose |
|---|---|---|
| `output_directory_defaults` | `output_directories` | Result roots and internal directories |
| `output_filename_template_defaults` | `output_filename_templates` | Filename-only templates |
| `reference_asset_defaults` | `reference_assets` | Paths relative to `ref_dir` |
| `analysis_defaults` | `analysis` | Genome ID and numeric analysis parameters |

Override maps can be partial. Unknown keys, empty values, absolute output
paths, traversal segments, unsafe identifiers, duplicate rendered files,
files that shadow another file or directory, missing sample/replicate-group
identity tokens, and unresolved placeholders fail before sample tasks are
scheduled. Integer analysis values use signed 64-bit parsing so the default
human effective-genome size is accepted without 32-bit overflow.

### Output-directory scopes

| Keys | Relative to |
|---|---|
| `sample_results_dir`, `pooled_results_dir`, `idr_results_dir`, `post_processing_dir` | `params.outdir` |
| `sample_dir_template` | `params.outdir/output_directories.sample_results_dir` |
| `replicate_group_dir_template` | pooled or IDR result root |
| sample-level `*_dir` keys | rendered sample directory |
| `post_processing_samples_dir`, `final_results_dir` | rendered post-processing directory |
| final-result `*_dir` keys | rendered final-results directory |

Every directory key ends in `_dir`; directory templates end in `_dir_template`.
The final segment of `sample_dir_template` must contain `{sample}` because
post-processing stages completed sample directories by basename. Thus
`cohort/{sample}` is valid, while `{sample}/results` is rejected. The removed
`final_peak` setting had no effect and is no longer exposed.

### Reference assets

`reference_assets` values are relative to `params.ref_dir`:

```yaml
reference_assets:
  adapter_fasta: trimmomatic/adapters/NEBNext-PE.fa
  bowtie2_index_prefix: bowtie2_idx/GRCh38
  included_regions_bed: genome/GRCh38.primary.bed
  chromosome_sizes: genome/GRCh38.chrom.sizes
  spike_in_index_prefix: bowtie2_idx/ecoli
```

Bowtie2 index values are prefixes, not necessarily standalone files.

The repository does not bundle a complete biological reference package.
Provide `--ref_dir` and any necessary `reference_assets` overrides as described
in [`ref/README.md`](ref/README.md). Tracked workstation-specific symlinks are
rejected by repository validation.

### Filename templates

Templates are filenames only; `/` is rejected. Supported tokens are:

- sample files: `{sample}`, `{genome_id}`, `{aligner}`, `{mapq}`,
  `{alignment_stem}`;
- replicate-group files: `{replicate_group}`;
- `sample_dir_template`: sample-level tokens; and
- `replicate_group_dir_template`: `{replicate_group}`.

Bowtie2 is fixed in Stage 3. `{aligner}` is therefore a generated software
label, not a user-selectable analysis option.

Example partial override:

```yaml
output_directories:
  sample_results_dir: artifacts/sample_runs
  sample_dir_template: "sample-{sample}"
  bam_dir: mapping/bam
  bedgraph_dir: tracks/bedgraph
  macs2_dir: peaks/macs2

output_filename_templates:
  sample_manifest: sample-run-manifest.tsv
  alignment_stem: "{sample}.{genome_id}.{aligner}"
  filtered_bam: "{alignment_stem}.q{mapq}.proper.bam"
  bedgraph: "{alignment_stem}.normalized.bedgraph"

analysis:
  genome_id: GRCh38
  min_mapq: 10
```

For CSV input:

```bash
nextflow run run.nf \
  -params-file config/output.custom.example.yaml \
  --input config/run.example.csv
```

## 3. Sample run manifest

Before invoking `run_cut_tag.sh`, each sample process writes the configured
sample run manifest. Representative entries are:

```text
manifest.schema_version                 1
sample.id                               H3K27ac_rep1
sample.role                             sample
sample.replicate_group                  H3K27ac
sample.replicate_number                 1
analysis.genome_id                      GRCh38
software.aligner                        bowtie2
execution.threads                       4
reference_assets.bowtie2_index_prefix  /work/ref/bowtie2_idx/GRCh38
file.filtered_bam                       mapping/bam/H3K27ac_rep1.GRCh38.bowtie2.q10.proper.bam
file.bedgraph                           tracks/bedgraph/H3K27ac_rep1.GRCh38.bowtie2.normalized.bedgraph
```

The file is two-column TSV. `script/common/sample_manifest.sh` rejects missing
keys and unsafe relative output paths. `run_cut_tag.sh` and post-processing
consume the manifest; child wrappers receive explicit named input/output paths.

## 4. Dataflow logic

1. `RUN_CONTROL` runs each negative/background control independently.
2. Control metadata resolves the configured filtered BAM and bedGraph.
3. `role: sample` records are keyed by `control_id` and combined with
   `ch_control_files` using `.combine(..., by: 0)`. A sample becomes schedulable
   only when its FASTQs and matching control files are available.
4. Eligible completed MACS2 samples are grouped by `replicate_group` and sorted
   numerically by `replicate_number`.
5. `RUN_POOLED_MACS2` runs for groups with at least two replicates.
6. `RUN_IDR` runs for groups with exactly two replicates.
7. Control and sample result directories are collected into a completion
   barrier for `RUN_POST_PROCESSING`. Pooled/IDR and post-processing remain
   independent downstream branches.

Configured root paths are preserved with `publishDir saveAs` closures. Pooled
and IDR tasks preserve each output basename beneath the configured
replicate-group directory.

## 5. Singularity and Apptainer execution

All five Stage 3 processes currently use the shared image configured in
`conf/containers.config`. The default is the project-local absolute path
`containers/images/cut-tag-pipeline-0.3.1dev.sif`. Build it from the repository
root with one of the following commands:

```bash
mkdir -p containers/images
apptainer build containers/images/cut-tag-pipeline-0.3.1dev.sif \
  containers/cut_tag_pipeline.def
```

```bash
mkdir -p containers/images
singularity build containers/images/cut-tag-pipeline-0.3.1dev.sif \
  containers/cut_tag_pipeline.def
```

Then select the matching Nextflow profile:

```bash
nextflow run run.nf \
  -profile apptainer \
  --input config/run.example.csv \
  --ref_dir /absolute/path/to/reference_bundle \
  --outdir results
```

Use `-profile singularity` for SingularityCE. Override the image without editing
the configuration by passing `--container_image /absolute/path/to/image.sif`.
When combining a fixture and a runtime profile, put the runtime profile last,
for example `-profile test_actual,apptainer`. The fixture-only profiles disable
all container engines when used alone, preserving their previous host-based
behavior.

The optional `run_rose2=true` path is outside the supplied image and requires a
custom pinned image. See `containers/README.md`. Definition syntax and profile
wiring are statically checked; image build, `%test`, containerized Nextflow, and
biological execution remain unverified until run on a host with the required
runtime and reference assets.

## 6. Tests

```bash
./tests/run_tests.sh
```

The command performs:

1. expected-output manifest generation;
2. static CSV/workflow/script validation;
3. a direct executable fixture smoke test; and
4. both formal nf-test cases when Nextflow and nf-test are installed.

`tests/run_stub.nf.test` expects six tasks and 97 zero-byte process outputs.
Generated sample run manifests are non-empty and checked separately.

`tests/run_actual.nf.test` executes all process `script:` blocks with fixture
wrappers, expects 105 non-empty outputs, and verifies control provenance,
replicate order, pooled analysis, IDR, and post-processing.

Formal commands:

```bash
NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_stub -stub-run --outdir test_stub_results

NXF_SYNTAX_PARSER=v2 nextflow run run.nf \
  -profile test_actual --outdir test_actual_results

NXF_SYNTAX_PARSER=v2 nf-test test \
  tests/run_stub.nf.test tests/run_actual.nf.test
```
