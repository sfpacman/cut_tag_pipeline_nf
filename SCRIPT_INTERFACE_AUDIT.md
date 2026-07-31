# Stage 3 shell-interface audit

Stage 3 uses this direction of control:

```text
configuration -> run.nf renders exact paths -> sample run manifest / named options
              -> shell wrappers write only the requested outputs
```

`script/common/sample_manifest.sh` is the shared parser for generated
per-sample metadata. Generic helpers such as `safe_relative_path`,
`ensure_parent_dir`, and `is_true` no longer carry manifest-specific names.

## Active sample path

| Script | Interface | Path/reference behavior |
|---|---|---|
| `run_cut_tag.sh` | Named options including `--output-root`, `--sample-manifest`, and control paths | Reads `file.*`, `dir.*`, `reference_assets.*`, `analysis.*`, `software.*`, and `execution.*` values from the sample run manifest |
| `run_fastqc.sh` | FASTQ and explicit HTML output | Does not derive a FastQC directory |
| `run_trimmomatic.sh` | FASTQs, four explicit outputs, `--adapter-fasta`, threads | Adapter FASTA is supplied explicitly |
| `align_genome.sh` | Index prefix, included-regions BED, FASTQs, BAM/depth/log outputs, threads | Contains no genome or machine path; region filtering requests BAM explicitly |
| `run_picard_duplicates.sh` | Input BAM, sorted BAM, deduplicated BAM, metrics | Writes only requested files |
| `filter_bam.sh` | Input/output BAMs, BAI, MAPQ, threads | MAPQ and all destinations are explicit |
| `get_CPM.sh` | BAM, bigWig, effective genome size | Effective genome size is supplied by analysis configuration |
| `convert_file.sh` | BAM, bedGraph, scale-factor file, chromosome sizes | Chromosome sizes are explicit |
| `run_macs2.sh` | Sample/control BAMs, peak/sorted peak/summary, TF flag, genome size | No output directory or genome label is inferred |
| `run_seacr.sh` | Sample/control bedGraphs and exact peak output | No sample-name-based path reconstruction |
| `run_spike_in.sh` | FASTQs, output root, sample run manifest | Reads the spike-in index prefix and output paths from the manifest |

## Optional and retained wrappers

| Script | Interface |
|---|---|
| `run_peak_calling.sh` | Explicit dispatcher for MACS2 or SEACR paths |
| `run_homer.sh` | Sample/control BAMs, explicit peak output, genome value |
| `run_spp.sh` | Sample/control BAMs, explicit peak/summary outputs |
| `run_rose2.sh` | BAM, peak, output directory, genome value |
| `run_coltron.sh` | BAM, enhancer file, output directory/name, genome value |
| `scaling_factor/align_spike-in_genome.sh` | Index prefix, FASTQs, BAM/depth/log outputs, threads |

## Pooled and post-processing wrappers

| Script | Interface |
|---|---|
| `pooled_run_macs2.sh` | Repeated replicate BAM options, control BAM, exact peak/summary outputs, genome size |
| `run_idr.sh` | Repeated replicate peaks, pooled peak, exact peak/summary outputs, threshold |
| `post_processing/QC/get_fragmentLen.sh` | Named `--bam` and `--output` paths with strict shell failure propagation |
| `post_processing/run_QC.sh` | Sample-results root, sample-manifest filename, common/QC script directories |
| `post_processing/symlink_final_result.sh` | Explicit final destinations plus sample-results root and sample-manifest filename |

## Audit invariants

- no tracked source or symlink target contains a machine-specific absolute reference;
- tracked symlinks, when present, must be relative, repository-local, and resolvable;
- `run.nf` is the sole workflow entry point; debug and example paths only document it;
- no active shell script embeds the legacy sample output tree;
- every public wrapper accepts named options and `--help`;
- caller options are checked against each target parser;
- BAM-producing `samtools view` calls request BAM output explicitly;
- all output parent directories are created from explicit destinations; and
- `role: sample` and the existing BAM-stage keys remain unchanged by the
  terminology cleanup.
