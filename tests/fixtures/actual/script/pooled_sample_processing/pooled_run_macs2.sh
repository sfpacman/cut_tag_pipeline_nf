#!/usr/bin/env bash
set -euo pipefail

output_peak=''; output_summary=''; control_bam=''; genome_size=''; replicate_bams=()
while (( $# > 0 )); do
    case "$1" in
        --output-peak) output_peak=${2:-}; shift 2 ;;
        --output-summary) output_summary=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --genome-size) genome_size=${2:-}; shift 2 ;;
        --replicate-bam) replicate_bams+=("${2:-}"); shift 2 ;;
        *) echo "Unknown pooled fixture argument: $1" >&2; exit 2 ;;
    esac
done
[[ -n "${output_peak}" && -n "${output_summary}" && -n "${genome_size}" ]] || exit 2
(( ${#replicate_bams[@]} == 2 )) || { echo 'Expected two replicate BAMs' >&2; exit 1; }
[[ -s "${control_bam}" ]] || { echo 'Control BAM is missing' >&2; exit 1; }
control_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${control_bam}")
mkdir -p "$(dirname "${output_peak}")" "$(dirname "${output_summary}")"
{
    printf 'chr1\t100\t200\tpooled\t1000\t.\t10\t20\t30\t50\n'
    printf '#control=%s\n' "${control_id}"
    index=1
    for bam in "${replicate_bams[@]}"; do
        sample=$(awk -F= '$1 == "sample" { print $2; exit }' "${bam}")
        printf '#replicate_%s=%s\n' "${index}" "${sample}"
        index=$((index + 1))
    done
} > "${output_peak}"
printf 'genome_size=%s\nreplicates=%s\n' "${genome_size}" "${#replicate_bams[@]}" > "${output_summary}"
