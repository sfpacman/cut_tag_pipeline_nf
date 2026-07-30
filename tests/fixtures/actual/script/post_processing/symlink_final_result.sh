#!/usr/bin/env bash
set -euo pipefail

common_dir=''; root_result_dir=''; final_result_dir=''; contract_name=''
bam_dir=''; cpm_dir=''; macs2_peak_dir=''; seacr_peak_dir=''
aligner_qc_dir=''; duplicate_qc_dir=''; fastqc_dir=''; fragment_length_dir=''
qc_summary=''; frip_summary=''
while (( $# > 0 )); do
    case "$1" in
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --root-result-dir) root_result_dir=${2:-}; shift 2 ;;
        --final-result-dir) final_result_dir=${2:-}; shift 2 ;;
        --contract-name) contract_name=${2:-}; shift 2 ;;
        --bam-dir) bam_dir=${2:-}; shift 2 ;;
        --cpm-dir) cpm_dir=${2:-}; shift 2 ;;
        --macs2-peak-dir) macs2_peak_dir=${2:-}; shift 2 ;;
        --seacr-peak-dir) seacr_peak_dir=${2:-}; shift 2 ;;
        --aligner-qc-dir) aligner_qc_dir=${2:-}; shift 2 ;;
        --duplicate-qc-dir) duplicate_qc_dir=${2:-}; shift 2 ;;
        --fastqc-dir) fastqc_dir=${2:-}; shift 2 ;;
        --fragment-length-dir) fragment_length_dir=${2:-}; shift 2 ;;
        --qc-summary) qc_summary=${2:-}; shift 2 ;;
        --frip-summary) frip_summary=${2:-}; shift 2 ;;
        *) echo "Unknown final-result fixture argument: $1" >&2; exit 2 ;;
    esac
done
for required in common_dir root_result_dir final_result_dir contract_name bam_dir cpm_dir \
    macs2_peak_dir seacr_peak_dir aligner_qc_dir duplicate_qc_dir fastqc_dir \
    fragment_length_dir qc_summary frip_summary; do
    [[ -n "${!required}" ]] || exit 2
done
# shellcheck source=../../../../../script/common/output_contract.sh
source "${common_dir}/output_contract.sh"
mkdir -p "${final_result_dir}" "${bam_dir}" "${cpm_dir}" "${macs2_peak_dir}" \
    "${seacr_peak_dir}" "${aligner_qc_dir}" "${duplicate_qc_dir}" \
    "${fastqc_dir}" "${fragment_length_dir}"

copy_file() {
    local source=$1 destination=$2
    [[ -s "${source}" ]] || { echo "Empty fixture output: ${source}" >&2; exit 1; }
    mkdir -p "$(dirname "${destination}")"
    cp -L "${source}" "${destination}"
}

mapfile -t sample_dirs < <(find "${root_result_dir}" -mindepth 1 -maxdepth 1 -type d -print | sort)
qc_files=(); frip_files=()
integration_summary="${final_result_dir}/integration_summary.tsv"
printf 'sample\tcontrol\n' > "${integration_summary}"
for sample_dir in "${sample_dirs[@]}"; do
    contract="${sample_dir}/${contract_name}"
    sample=$(contract_require "${contract}" sample.id)
    role=$(contract_require "${contract}" sample.role)
    peak_caller=$(contract_require "${contract}" sample.peak_caller)
    filtered_bam=$(contract_output_path "${contract}" "${sample_dir}" file.filtered_bam)
    filtered_bai=$(contract_output_path "${contract}" "${sample_dir}" file.filtered_bai)
    cpm=$(contract_output_path "${contract}" "${sample_dir}" file.cpm_bigwig)
    fragment=$(contract_output_path "${contract}" "${sample_dir}" file.fragment_length)
    fastqc1=$(contract_output_path "${contract}" "${sample_dir}" file.fastqc_r1)
    fastqc2=$(contract_output_path "${contract}" "${sample_dir}" file.fastqc_r2)
    aligner_log=$(contract_output_path "${contract}" "${sample_dir}" file.aligner_log)
    duplicate_log=$(contract_output_path "${contract}" "${sample_dir}" file.duplicate_metrics)
    sample_qc=$(contract_output_path "${contract}" "${sample_dir}" file.qc_summary)

    copy_file "${filtered_bam}" "${bam_dir}/$(basename "${filtered_bam}")"
    copy_file "${filtered_bai}" "${bam_dir}/$(basename "${filtered_bai}")"
    copy_file "${cpm}" "${cpm_dir}/$(basename "${cpm}")"
    copy_file "${fragment}" "${fragment_length_dir}/$(basename "${fragment}")"
    copy_file "${fastqc1}" "${fastqc_dir}/$(basename "${fastqc1}")"
    copy_file "${fastqc2}" "${fastqc_dir}/$(basename "${fastqc2}")"
    copy_file "${aligner_log}" "${aligner_qc_dir}/$(basename "${aligner_log}")"
    copy_file "${duplicate_log}" "${duplicate_qc_dir}/$(basename "${duplicate_log}")"

    if [[ "${peak_caller}" == macs2 ]]; then
        peak=$(contract_output_path "${contract}" "${sample_dir}" file.macs2_peak)
        peak_dir=${macs2_peak_dir}
    elif [[ "${role}" == control ]]; then
        peak=$(contract_output_path "${contract}" "${sample_dir}" file.seacr_no_control_peak)
        peak_dir=${seacr_peak_dir}
    else
        peak=$(contract_output_path "${contract}" "${sample_dir}" file.seacr_control_peak)
        peak_dir=${seacr_peak_dir}
    fi
    copy_file "${peak}" "${peak_dir}/$(basename "${peak}")"
    qc_files+=("${sample_qc}")
    frip_files+=("${peak}.frip")
    control=$(awk -F'\t' 'NR == 2 { print $2 }' "${sample_dir}/dependency_check.tsv")
    printf '%s\t%s\n' "${sample}" "${control}" >> "${integration_summary}"
done

awk 'FNR == 1 && NR != 1 { next } { print }' "${qc_files[@]}" > "${qc_summary}"
cat "${frip_files[@]}" > "${frip_summary}"
copy_file "${root_result_dir}/postprocess_qc.tsv" "${final_result_dir}/postprocess_qc.tsv"
