# Stage 3 run examples

Use `run.nf` as the only workflow entry point. Do not invoke
`script/main/run_cut_tag.sh` directly; Nextflow generates the sample run
manifest and supplies the resolved control and output paths that the wrapper
requires.

## CSV samplesheet

Replace the placeholder FASTQ paths in `config/run.example.csv`, then run:

```bash
nextflow run run.nf \
  --input config/run.example.csv \
  --outdir results \
  -resume
```

To add workflow-level output and reference overrides:

```bash
nextflow run run.nf \
  -params-file config/output.custom.example.yaml \
  --input config/run.example.csv \
  --outdir results \
  -resume
```

## YAML samples

Replace the placeholder FASTQ paths in `config/run.example.yaml`, then run:

```bash
nextflow run run.nf \
  -params-file config/run.example.yaml \
  -resume
```

For a runnable development graph that does not execute bioinformatics tools,
use the `test_stub` command documented in `debug/README.md`.
