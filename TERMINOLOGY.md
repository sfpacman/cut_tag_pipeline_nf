# Stage 3 terminology

Stage 3 uses distinct terms for settings, generated metadata, test
expectations, and workflow behavior.

| Concept | Canonical term |
|---|---|
| Merged defaults and user overrides | resolved pipeline configuration |
| Per-sample generated two-column TSV | sample run manifest |
| Test file listing expected output paths | expected-output manifest |
| Guaranteed behavior of a process or wrapper | interface behavior |

## Renamed user-facing settings

| Earlier name | Current name |
|---|---|
| `output_layout_defaults` | `output_directory_defaults` |
| `output_layout` | `output_directories` |
| `output_naming_defaults` | `output_filename_template_defaults` |
| `output_naming` | `output_filename_templates` |
| `reference_defaults` | `reference_asset_defaults` |
| `reference` | `reference_assets` |
| `runtime_defaults` | `analysis_defaults` |
| `runtime` | `analysis` |
| `samples_publish` | `sample_results_dir` |
| `pooled_publish` | `pooled_results_dir` |
| `idr_publish` | `idr_results_dir` |
| `sample_dir` | `sample_dir_template` |
| `group_dir` | `replicate_group_dir_template` |
| `group` | `replicate_group` |
| `replicate` | `replicate_number` |
| `is_tf` | `is_transcription_factor` |
| `skip_trimmed` | `skip_trimming` |
| `spikein` | `use_spike_in` |
| `pool_replicates` | `include_in_pooled_peak_calling` |
| `run_postprocessing` | `run_post_processing` |

Legacy sample-column aliases remain accepted at the parsing boundary so old
CSV/YAML metadata can be migrated gradually. New examples and generated
metadata use only the canonical names.

## Sample run manifest names

| Earlier name | Current name |
|---|---|
| `output-contract.tsv` | `sample-run-manifest.tsv` |
| `--contract` | `--sample-manifest` |
| `--contract-name` | `--sample-manifest-name` |
| `output_contract.sh` | `sample_manifest.sh` |
| `contract_get` | `manifest_get` |
| `contract_require` | `manifest_require` |
| `contract_output_path` | `manifest_output_path` |

Generated keys now distinguish concerns:

```text
manifest.schema_version
sample.replicate_group
sample.replicate_number
analysis.genome_id
software.aligner
execution.threads
reference_assets.bowtie2_index_prefix
```

## Deliberately retained terms

`role: sample` remains the canonical value for non-control records. A
`control` is a negative or blank sample used for background/non-specific
binding correction, so replacing `sample` with `treatment` would not reflect
the intended experiment metadata.

The existing BAM-stage keys are also retained, including:

```text
raw_bam
sequence_depth
sorted_bam
rmdup_bam
filtered_bam
filtered_bai
name_fixed_bam
cpm_bigwig
```
