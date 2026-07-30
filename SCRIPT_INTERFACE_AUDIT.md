# Stage 3 script-interface audit

Generated: 2026-07-29

## Audit objective

The Stage 2 workflow and scripts independently reconstructed output paths from
sample names, `hg38`, `bowtie2`, and fixed directory fragments. Stage 3 changes
the ownership model:

```text
configuration -> run.nf renders exact paths -> sample contract / named options
              -> shell scripts write only to supplied outputs
```

`script/common/output_contract.sh` is the only shared contract parser. It
requires keys, validates relative output paths, creates parent directories, and
normalizes booleans.

## Main sample-processing scripts

| Script | Stage 3 interface | Path/reference behavior |
|---|---|---|
| `run_cut_tag.sh` | Named options including `--output-root`, `--contract`, and control paths | Reads all `file.*`, `dir.*`, `reference.*`, and runtime values from the TSV contract |
| `run_fastqc.sh` | `--fastq`, `--output-html` | Runs FastQC in a temporary directory and moves the single HTML report to the exact output |
| `run_trimmomatic.sh` | Explicit raw reads, four trimmed outputs, adapters, threads | Does not derive a trimmed-read directory or adapter location |
| `align_genome.sh` | Explicit index prefix, target BED, FASTQs, BAM, depth, log, threads | No genome name, index path, BAM name, or log directory is embedded |
| `run_picard_duplicates.sh` | Explicit input BAM, sorted BAM, deduplicated BAM, metrics | No sample/output naming logic |
| `get_CPM.sh` | Explicit BAM, bigWig, effective genome size | Effective genome size is supplied by the contract |
| `filter_bam.sh` | Explicit input/output BAMs, BAI, MAPQ, threads | No fixed MAPQ suffix or BAM directory |
| `convert_file.sh` | Explicit BAM, bedGraph, scale-factor file, chromosome sizes | No fixed genome or bedGraph naming |
| `run_macs2.sh` | Explicit treatment/control BAMs, peak files, summary, genome size, TF mode | MACS2 temporary names remain internal and are copied to configured outputs |
| `run_seacr.sh` | Explicit sample/control bedGraphs and output peak | SEACR temporary prefix remains internal |
| `run_homer.sh` | Explicit sample/control BAMs and output peak | HOMER tag directories and intermediate peak files remain temporary and are removed on exit |
| `run_spp.sh` | Explicit sample/control BAMs, output peak, plot, summary, threads, FDR, and maximum peaks | SPP writes a temporary gzipped narrowPeak and the wrapper materializes the exact configured compressed or uncompressed destination |
| `run_rose2.sh` | Explicit BAM, peak, output directory, genome | Optional branch receives its directory and genome token |
| `run_coltron.sh` | Explicit enhancer file, BAM, output directory, name, genome | Retained optional wrapper; no machine path |
| `run_peak_calling.sh` | Named dispatcher arguments | Retained compatibility dispatcher; delegates exact outputs to MACS2/SEACR wrappers |
| `run_spike_in.sh` | Named FASTQs, index prefix, BAM/depth/log outputs, threads | Retained compatibility wrapper; no `/media/...` E. coli index |
| `scaling_factor/align_spike-in_genome.sh` | Explicit index prefix, FASTQs, BAM/depth/log outputs, threads | No hard-coded spike-in reference or output schema |

## Replicate and post-processing scripts

| Script | Stage 3 interface | Contract behavior |
|---|---|---|
| `pooled_run_macs2.sh` | Repeated `--replicate-bam`, explicit control, peak, summary, genome size | Replicate order is supplied by the sorted Nextflow channel |
| `run_idr.sh` | Two repeated `--replicate-peak` values plus pooled/output paths and threshold | No group-directory or output-name reconstruction |
| `post_processing/run_QC.sh` | Sample-results root, contract filename, common/QC script directories | Reads each sample contract to find BAM, peak, logs, scale factor, fragment/QC outputs |
| `post_processing/symlink_final_result.sh` | Explicit final destinations plus sample-results root and contract filename | Copies/links exact contract outputs into configured final directories |

## Repository audit results

- No active `.sh`, `.R`, or `run.nf` source contains `/media/`, `/home/`, or
  another machine-specific data path.
- No active shell script embeds the legacy `alignment/bam`, `alignment/bed`,
  `trimmed_reads`, `peak_calling/macs2`, or
  `post_processing/sample_results` layout.
- `run.nf` contains no `hg38`, `GRCh38`, legacy output directory, or literal
  sample-output reconstruction. Legacy-compatible values exist only in the
  canonical default maps in `nextflow.config`.
- Sample and group roots must contain `{sample}` and `{group}` respectively;
  final-result filenames must remain sample-specific, and duplicate rendered
  sample/group paths are rejected before tasks are scheduled.
- Directory outputs and individual pooled/IDR files use separate `publishDir
  saveAs` policies, preventing multi-file group outputs from being collapsed
  onto one destination.
- The QC output column names are genome-agnostic.
- All 30 shell scripts in `script/` and `tests/` pass `bash -n`.
- Twenty-one wrapper calls made by `run.nf`, `run_cut_tag.sh`,
  `run_peak_calling.sh`, and `run_spike_in.sh` are checked against the named
  options accepted by the target script.

## Deliberately retained boundaries

Tool-specific temporary filenames are still local implementation details inside
individual wrappers. They are not published contracts. The wrappers remain
monolithic and do not yet provide nf-core module `versions.yml` outputs,
containers, or isolated module tests; those are subsequent migration work.
