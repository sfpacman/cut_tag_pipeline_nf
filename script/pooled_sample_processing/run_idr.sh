#!/usr/bin/env bash
set -euo pipefail

if (( $# < 4 )); then
    echo "Usage: run_idr.sh REP1_PEAK REP2_PEAK POOLED_PEAK OUTPUT_DIR" >&2
    exit 2
fi

rep1_peak=$1
rep2_peak=$2
pooled_peak=$3
output_dir=$4
idr_threshold=0.05

mkdir -p "${output_dir}"
pooled_name=$(basename "${pooled_peak}" .narrowPeak)
peak1_tmp="${output_dir}/$(basename "${rep1_peak}").sorted.tmp"
peak2_tmp="${output_dir}/$(basename "${rep2_peak}").sorted.tmp"
output_peak="${output_dir}/${pooled_name}.idr.narrowPeak"

trap 'rm -f "${peak1_tmp}" "${peak2_tmp}"' EXIT
sort -k8,8nr "${rep1_peak}" > "${peak1_tmp}"
sort -k8,8nr "${rep2_peak}" > "${peak2_tmp}"

idr \
    --samples "${peak1_tmp}" "${peak2_tmp}" \
    --peak-list "${pooled_peak}" \
    --input-file-type narrowPeak \
    --output-file "${output_peak}" \
    --rank signal.value \
    --soft-idr-threshold "${idr_threshold}" \
    --plot \
    --use-best-multisummit-IDR \
    --use-nonoverlapping-peaks \
    2> "${output_dir}/${pooled_name}_IDR_summary.txt"
