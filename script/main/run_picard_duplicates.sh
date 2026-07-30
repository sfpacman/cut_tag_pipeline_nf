#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: run_picard_duplicates.sh --input-bam FILE --sorted-bam FILE --rmdup-bam FILE --metrics FILE' >&2
}

input_bam=''; sorted_bam=''; rmdup_bam=''; metrics=''
while (( $# > 0 )); do
    case "$1" in
        --input-bam) input_bam=${2:-}; shift 2 ;;
        --sorted-bam) sorted_bam=${2:-}; shift 2 ;;
        --rmdup-bam) rmdup_bam=${2:-}; shift 2 ;;
        --metrics) metrics=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in input_bam sorted_bam rmdup_bam metrics; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -s "${input_bam}" ]] || { echo "Input BAM not found: ${input_bam}" >&2; exit 1; }
for output in "${sorted_bam}" "${rmdup_bam}" "${metrics}"; do
    mkdir -p "$(dirname "${output}")"
done

picard SortSam I="${input_bam}" O="${sorted_bam}" SORT_ORDER=coordinate
picard MarkDuplicates I="${sorted_bam}" O="${rmdup_bam}" \
    REMOVE_DUPLICATES=true METRICS_FILE="${metrics}"
