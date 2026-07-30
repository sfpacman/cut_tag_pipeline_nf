#!/usr/bin/env bash
set -euo pipefail

bam=$1
out_bw=$2

[[ -e "${bam}.bai" ]] || samtools index "${bam}"

hg38_effective_size=2913022398
bamCoverage \
    --bam "${bam}" \
    --outFileName "${out_bw}" \
    --binSize 50 \
    --normalizeUsing CPM \
    --effectiveGenomeSize "${hg38_effective_size}"
