#!/usr/bin/env bash
set -euo pipefail

if (( $# < 4 )); then
    echo "Usage: run_macs2.sh SAMPLE_BAM OUTPUT_PREFIX CONTROL_BAM IS_TF" >&2
    exit 2
fi

sample_bam=$1
output_prefix=$2
control_bam=$3
is_tf=$4
out_dir=$(dirname "${output_prefix}")
sample_name=$(basename "${output_prefix}")
mkdir -p "${out_dir}"

cmd=(
    macs2 callpeak
    -t "${sample_bam}"
    -n "${sample_name}"
    --outdir "${out_dir}"
    -g hs
    -f BAMPE
    --keep-dup all
    -B
    --SPMR
)

if [[ -n "${control_bam}" && "${control_bam}" != 'false' ]]; then
    cmd+=( -c "${control_bam}" )
fi

case "${is_tf,,}" in
    true|yes|y|1)
        cmd+=( -p 1e-3 --nomodel )
        ;;
    false|no|n|0|'')
        cmd+=( -p 1e-10 )
        ;;
    *)
        echo "IS_TF must be true or false; received '${is_tf}'" >&2
        exit 2
        ;;
esac

"${cmd[@]}" 2> "${out_dir}/${sample_name}_macs2_summary.txt"

peak_file="${out_dir}/${sample_name}_peaks.narrowPeak"
[[ -e "${peak_file}" ]] || {
    echo "MACS2 peak file not found: ${peak_file}" >&2
    exit 1
}
sort -k8,8nr "${peak_file}" > "${out_dir}/${sample_name}_sorted_peaks.narrowPeak"
