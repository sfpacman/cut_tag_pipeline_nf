# Stage 3 DSL2 runner

`run.nf` is the orchestration layer for the CUT&Tag migration. Stage 3 accepts
CSV or YAML sample metadata and converts configuration into an explicit output
contract shared by Nextflow and the retained shell scripts.

## 1. Sample input

### CSV

```bash
nextflow run run.nf \
  --input config/run.example.csv \
  --outdir results \
  -resume
```

Relative FASTQ paths in a CSV are resolved relative to the samplesheet parent.
Absolute paths and URI paths such as `s3://...` are preserved. `.csv` and
`.csv.gz` are accepted.

| Column | Required | Meaning |
|---|---:|---|
| `id` | yes | Unique filesystem-safe sample ID |
| `role` | no | `control` or `sample`; default `sample` |
| `group` | no | Biological replicate group; default `id` |
| `replicate` | no | Positive integer unique within a treatment group |
| `control_id` | treatment only | ID of the matching control |
| `fastq_1` | yes | Read 1 FASTQ |
| `fastq_2` | yes | Read 2 FASTQ |
| `peak_caller` | no | `macs2` or `seacr` |
| `is_tf` | no | Sample-level boolean override |
| `skip_trimmed` | no | Skip Trimmomatic and use the raw FASTQs |
| `run_rose2` | no | Run optional ROSE2 branch for SEACR samples |
| `spikein` | no | Run spike-in alignment/scaling |
| `pool_replicates` | no | Include treatment in pooled MACS2 analysis |

Compatibility aliases remain supported: `sample`/`sample_name`, `sample_role`,
`sample_group_name`, `rep`, `control`, `fastq1`/`r1`, `fastq2`/`r2`, and
`peakcaller`.

### YAML

```bash
nextflow run run.nf \
  -params-file config/run.example.yaml \
  -resume
```

Do not supply both `--input` and a non-empty YAML `samples:` list.

## 2. Output and reference configuration

Stage 3 separates canonical defaults from run-specific overrides.

| Canonical map in `nextflow.config` | Run override map | Purpose |
|---|---|---|
| `output_layout_defaults` | `output_layout` | Folder structure and publish roots |
| `output_naming_defaults` | `output_naming` | Filename templates |
| `reference_defaults` | `reference` | Paths relative to `ref_dir` |
| `runtime_defaults` | `runtime` | Genome/aligner tokens and numeric constants |

Override maps can be partial. Unknown keys, empty values, absolute output
paths, traversal segments, unsafe identifiers, duplicate rendered outputs,
missing sample/group identity tokens, and unresolved template placeholders
fail before sample tasks are scheduled.

### Path scopes

All output-layout values are relative; their roots are:

| Key group | Relative to |
|---|---|
| `samples_publish`, `pooled_publish`, `idr_publish`, `postprocess_root` | `params.outdir` |
| `sample_dir` | `params.outdir/output_layout.samples_publish` |
| `group_dir` | pooled or IDR publish root |
| `fastqc`, `trimmed`, `bam`, `bedgraph`, `aligner_summary`, `duplicate_summary`, `macs2`, `seacr`, `rose2`, `qc_summary` | rendered sample directory |
| `postprocess_samples`, `final_results` | rendered post-processing root |
| `final_bam`, `final_cpm`, `final_macs2_peak`, `final_seacr_peak`, `final_aligner_qc`, `final_duplicate_qc`, `final_fastqc`, `final_fragment_length` | rendered final-results directory |

`reference` values are relative to `params.ref_dir`. Bowtie2 index values are
prefixes and do not need to identify a single standalone file.

### Filename templates

Templates are filenames only; `/` is rejected. Supported tokens are:

- sample files: `{sample}`, `{genome}`, `{aligner}`, `{mapq}`,
  `{alignment_stem}`
- replicate-group files: `{group}`
- `sample_dir`: `{sample}`, `{genome}`, `{aligner}`, `{mapq}`
- `group_dir`: `{group}`

Example partial override:

```yaml
output_layout:
  samples_publish: artifacts/sample_runs
  sample_dir: sample-{sample}
  bam: mapping/bam
  bedgraph: tracks/bedgraph
  macs2: peaks/macs2

output_naming:
  contract: contract.tsv
  alignment_stem: "{sample}.{genome}.{aligner}"
  filtered_bam: "{alignment_stem}.q{mapq}.proper.bam"
  bedgraph: "{alignment_stem}.normalized.bedgraph"

runtime:
  genome: GRCh38
  aligner: bowtie2
  min_mapq: 10
```

For CSV input, place these workflow-level fields in a parameter file and add
`--input` on the command line:

```bash
nextflow run run.nf \
  -params-file config/output.custom.example.yaml \
  --input config/run.example.csv
```

## 3. Per-sample contract

Before invoking `run_cut_tag.sh`, each sample process writes the configured
contract file. Representative entries are:

```text
contract.schema        1
sample.id              H3K27ac_rep1
sample.role            sample
runtime.genome         GRCh38
runtime.threads        4
reference.bowtie2_index /work/ref/bowtie2_idx/GRCh38
file.filtered_bam      mapping/bam/H3K27ac_rep1.GRCh38.bowtie2.q10.proper.bam
file.bedgraph          tracks/bedgraph/H3K27ac_rep1.GRCh38.bowtie2.normalized.bedgraph
```

The actual file is two-column TSV. The shared
`script/common/output_contract.sh` parser rejects missing keys and unsafe
relative output paths. `run_cut_tag.sh` and post-processing consume that file;
child scripts receive named, explicit input and output paths.

## 4. Dataflow logic

1. `RUN_CONTROL` runs every control independently.
2. Control output metadata resolves the configured filtered BAM and bedGraph.
3. Treatments are keyed by `control_id` and use
   `.combine(ch_control_files, by: 0)`. A treatment is schedulable only when its
   own FASTQs and matching completed control files are available.
4. Eligible completed MACS2 treatments are grouped by `group`, then sorted by
   numeric `replicate` before pooled peak calling.
5. `RUN_POOLED_MACS2` runs for groups with at least two replicates.
6. `RUN_IDR` runs for groups with exactly two replicates.
7. Control and treatment result directories are collected into one barrier for
   `RUN_POST_PROCESSING`. Pooled/IDR and post-processing remain independent
   downstream branches.

Configured root paths are retained during publishing with `publishDir saveAs`
closures. Sample tasks publish their result directories to the configured
sample roots. Pooled and IDR tasks preserve each individual filename beneath
the configured group root, so a peak and its summary cannot overwrite one
another. Nested values such as `reports/postprocess` are not flattened.

## 5. Tests

```bash
./tests/run_tests.sh
```

The command performs:

1. manifest generation;
2. static CSV/workflow/script validation;
3. a non-Nextflow executable fixture smoke test;
4. both formal nf-test cases when Nextflow and nf-test are installed.

`tests/run_stub.nf.test` expects six tasks and 97 zero-byte process outputs.
Contracts are non-empty and checked separately.

`tests/run_actual.nf.test` executes all process `script:` blocks with fixture
wrappers, expects 105 non-empty outputs, and verifies control provenance,
replicate ordering, pooled inputs, IDR inputs, post-processing inputs, and
absence of the legacy output tree.

## 6. Biological run requirements

Replace example FASTQ paths, configure reference assets, and provide all tools
called by the shell wrappers. Formal module-level biological assertions are
outside Stage 3 because the repository does not yet contain a complete tiny
reference bundle or per-process containers.
