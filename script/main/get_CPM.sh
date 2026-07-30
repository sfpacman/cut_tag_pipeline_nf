#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: get_CPM.sh --bam FILE --output-bigwig FILE --effective-genome-size N' >&2
}

bam=''; output_bigwig=''; effective_genome_size=''
while (( $# > 0 )); do
    case "$1" in
        --bam) bam=${2:-}; shift 2 ;;
        --output-bigwig) output_bigwig=${2:-}; shift 2 ;;
        --effective-genome-size) effective_genome_size=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

[[ -n "${bam}" && -n "${output_bigwig}" && -n "${effective_genome_size}" ]] || {
    usage
    exit 2
}
[[ "${effective_genome_size}" =~ ^[1-9][0-9]*$ ]] || {
    echo 'effective-genome-size must be a positive integer' >&2
    exit 2
}
[[ -s "${bam}" ]] || { echo "BAM not found: ${bam}" >&2; exit 1; }

mkdir -p "$(dirname "${output_bigwig}")"
[[ -e "${bam}.bai" ]] || samtools index "${bam}"
bamCoverage \
    --bam "${bam}" \
    --outFileName "${output_bigwig}" \
    --binSize 50 \
    --normalizeUsing CPM \
    --effectiveGenomeSize "${effective_genome_size}"
