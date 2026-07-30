#!/usr/bin/env bash
set -euo pipefail

if (( $# < 3 )); then
    echo "Usage: pooled_run_macs2.sh OUTPUT_PREFIX CONTROL_BAM REPLICATE_BAM [REPLICATE_BAM ...]" >&2
    exit 2
fi

output_prefix=$1
control_bam=$2
shift 2
sample_bams=("$@")

out_dir=$(dirname "${output_prefix}")
sample_name=$(basename "${output_prefix}")
pooled_name="${sample_name}_pooled"
mkdir -p "${out_dir}"

cmd=(
    macs2 callpeak
    -t "${sample_bams[@]}"
    -n "${pooled_name}"
    --outdir "${out_dir}"
    -g hs
    -p 1e-3
    --nomodel
    -f BAMPE
    --keep-dup all
    -B
    --SPMR
)

if [[ -n "${control_bam}" && "${control_bam}" != 'false' ]]; then
    cmd+=( -c "${control_bam}" )
fi

"${cmd[@]}" 2> "${out_dir}/${pooled_name}_macs2_summary.txt"

peak_file="${out_dir}/${pooled_name}_peaks.narrowPeak"
[[ -e "${peak_file}" ]] || {
    echo "Pooled MACS2 peak file not found: ${peak_file}" >&2
    exit 1
}
sort -k8,8nr "${peak_file}" > "${out_dir}/${pooled_name}_sorted_peaks.narrowPeak"
