# Reference assets

This repository does **not** bundle a complete reference package for biological
CUT&Tag analysis. The relative paths in `nextflow.config` preserve the expected
Stage 3 layout, but users must provide real assets with `--ref_dir` and, when
needed, `reference_assets` overrides.

Required assets are:

- a Trimmomatic adapter FASTA;
- a Bowtie2 genome index prefix;
- a BED file defining included genomic regions;
- a chromosome-sizes file; and
- a Bowtie2 spike-in index prefix when spike-in normalization is enabled.

The tracked directories below are documentation placeholders only. Do not
replace them with absolute symlinks to workstation or cluster paths; those
links are not portable and become broken in clones. The `test_stub` and
`test_actual` profiles use `debug/stub/ref` instead of these biological
references.
