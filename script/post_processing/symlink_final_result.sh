#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: symlink_final_result.sh --common-dir DIR --root-result-dir DIR \
  --final-result-dir DIR --contract-name FILE --bam-dir DIR --cpm-dir DIR \
  --macs2-peak-dir DIR --seacr-peak-dir DIR --aligner-qc-dir DIR \
  --duplicate-qc-dir DIR --fastqc-dir DIR --fragment-length-dir DIR \
  --qc-summary FILE --frip-summary FILE
USAGE
}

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
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in common_dir root_result_dir final_result_dir contract_name bam_dir cpm_dir \
    macs2_peak_dir seacr_peak_dir aligner_qc_dir duplicate_qc_dir fastqc_dir \
    fragment_length_dir qc_summary frip_summary; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -d "${root_result_dir}" ]] || { echo "Sample-results directory not found: ${root_result_dir}" >&2; exit 1; }
# shellcheck source=../common/output_contract.sh
source "${common_dir}/output_contract.sh"

mkdir -p "${final_result_dir}" "${bam_dir}" "${cpm_dir}" "${macs2_peak_dir}" \
    "${seacr_peak_dir}" "${aligner_qc_dir}" "${duplicate_qc_dir}" \
    "${fastqc_dir}" "${fragment_length_dir}" "$(dirname "${qc_summary}")" \
    "$(dirname "${frip_summary}")"

copy_or_link() {
    local source=$1
    local destination=$2
    [[ -e "${source}" ]] || {
        echo "Cannot publish missing output: ${source}" >&2
        return 1
    }
    mkdir -p "$(dirname "${destination}")"
    rm -f "${destination}"
    ln "${source}" "${destination}" 2>/dev/null || cp -L "${source}" "${destination}"
}

mapfile -t sample_dirs < <(find "${root_result_dir}" -mindepth 1 -maxdepth 1 -type d -print | sort)
qc_files=()
frip_files=()
for sample_dir in "${sample_dirs[@]}"; do
    contract="${sample_dir}/${contract_name}"
    [[ -s "${contract}" ]] || { echo "Output contract not found: ${contract}" >&2; exit 1; }

    role=$(contract_require "${contract}" 'sample.role')
    peak_caller=$(contract_require "${contract}" 'sample.peak_caller')
    filtered_bam=$(contract_output_path "${contract}" "${sample_dir}" 'file.filtered_bam')
    filtered_bai=$(contract_output_path "${contract}" "${sample_dir}" 'file.filtered_bai')
    cpm_bigwig=$(contract_output_path "${contract}" "${sample_dir}" 'file.cpm_bigwig')
    fragment_length=$(contract_output_path "${contract}" "${sample_dir}" 'file.fragment_length')
    fastqc_r1=$(contract_output_path "${contract}" "${sample_dir}" 'file.fastqc_r1')
    fastqc_r2=$(contract_output_path "${contract}" "${sample_dir}" 'file.fastqc_r2')
    aligner_log=$(contract_output_path "${contract}" "${sample_dir}" 'file.aligner_log')
    duplicate_metrics=$(contract_output_path "${contract}" "${sample_dir}" 'file.duplicate_metrics')
    sample_qc=$(contract_output_path "${contract}" "${sample_dir}" 'file.qc_summary')

    copy_or_link "${filtered_bam}" "${bam_dir}/$(basename "${filtered_bam}")"
    copy_or_link "${filtered_bai}" "${bam_dir}/$(basename "${filtered_bai}")"
    copy_or_link "${cpm_bigwig}" "${cpm_dir}/$(basename "${cpm_bigwig}")"
    copy_or_link "${fragment_length}" "${fragment_length_dir}/$(basename "${fragment_length}")"
    copy_or_link "${fastqc_r1}" "${fastqc_dir}/$(basename "${fastqc_r1}")"
    copy_or_link "${fastqc_r2}" "${fastqc_dir}/$(basename "${fastqc_r2}")"
    copy_or_link "${aligner_log}" "${aligner_qc_dir}/$(basename "${aligner_log}")"
    copy_or_link "${duplicate_metrics}" "${duplicate_qc_dir}/$(basename "${duplicate_metrics}")"

    case "${peak_caller}" in
        macs2)
            peak=$(contract_output_path "${contract}" "${sample_dir}" 'file.macs2_peak')
            peak_destination=${macs2_peak_dir}
            ;;
        seacr)
            if [[ "${role}" == 'control' ]]; then
                peak=$(contract_output_path "${contract}" "${sample_dir}" 'file.seacr_no_control_peak')
            else
                peak=$(contract_output_path "${contract}" "${sample_dir}" 'file.seacr_control_peak')
            fi
            peak_destination=${seacr_peak_dir}
            ;;
        *) echo "Unsupported peak caller: ${peak_caller}" >&2; exit 1 ;;
    esac
    copy_or_link "${peak}" "${peak_destination}/$(basename "${peak}")"

    qc_files+=("${sample_qc}")
    if [[ -s "${peak}.frip" ]]; then
        frip_files+=("${peak}.frip")
    else
        no_peak_frip=$(contract_output_path "${contract}" "${sample_dir}" 'file.no_peak_frip')
        [[ -s "${no_peak_frip}" ]] && frip_files+=("${no_peak_frip}")
    fi
done

(( ${#qc_files[@]} > 0 )) || { echo 'No sample QC summaries were produced' >&2; exit 1; }
awk 'FNR == 1 && NR != 1 { next } { print }' "${qc_files[@]}" > "${qc_summary}"
if (( ${#frip_files[@]} > 0 )); then
    cat "${frip_files[@]}" > "${frip_summary}"
else
    : > "${frip_summary}"
fi
