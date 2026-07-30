#!/usr/bin/env bash
set -euo pipefail

if (( $# < 4 )); then
    echo "Usage: pooled_run_macs2.sh OUTPUT_PREFIX CONTROL_BAM REPLICATE_BAM REPLICATE_BAM [REPLICATE_BAM ...]" >&2
    exit 2
fi

output_prefix=$1
control_bam=$2
shift 2
replicate_bams=("$@")

[[ -s "${control_bam}" ]] || {
    echo "Pooled fixture received no control BAM" >&2
    exit 1
}
(( ${#replicate_bams[@]} >= 2 )) || {
    echo "Pooled fixture requires at least two replicate BAMs" >&2
    exit 1
}

control_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${control_bam}")
[[ -n "${control_id}" ]] || {
    echo "Control BAM marker is missing" >&2
    exit 1
}

replicate_ids=()
for bam in "${replicate_bams[@]}"; do
    [[ -s "${bam}" ]] || {
        echo "Pooled fixture received an empty replicate BAM: ${bam}" >&2
        exit 1
    }
    replicate_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${bam}")
    [[ -n "${replicate_id}" ]] || {
        echo "Replicate BAM marker is missing: ${bam}" >&2
        exit 1
    }
    replicate_ids+=("${replicate_id}")
done

out_dir=$(dirname "${output_prefix}")
group=$(basename "${output_prefix}")
mkdir -p "${out_dir}"
output_peak="${out_dir}/${group}_pooled_sorted_peaks.narrowPeak"
{
    printf '#control=%s\n' "${control_id}"
    index=1
    for replicate_id in "${replicate_ids[@]}"; do
        printf '#replicate_%s=%s\n' "${index}" "${replicate_id}"
        index=$((index + 1))
    done
    printf 'chr1\t100\t250\t%s_pooled\t1000\t.\t20\t40\t60\t75\n' "${group}"
} > "${output_peak}"
