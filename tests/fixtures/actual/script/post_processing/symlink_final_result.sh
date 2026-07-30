#!/usr/bin/env bash
set -euo pipefail

common_dir=''; sample_results_root=''; final_results_dir=''; sample_manifest_name=''
bam_dir=''; cpm_dir=''; macs2_peak_dir=''; seacr_peak_dir=''
alignment_log_dir=''; duplicate_metrics_dir=''; fastqc_dir=''; fragment_length_dir=''
qc_summary=''; frip_summary=''
while (( $# > 0 )); do
    case "$1" in
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --sample-results-root) sample_results_root=${2:-}; shift 2 ;;
        --final-results-dir) final_results_dir=${2:-}; shift 2 ;;
        --sample-manifest-name) sample_manifest_name=${2:-}; shift 2 ;;
        --bam-dir) bam_dir=${2:-}; shift 2 ;;
        --cpm-dir) cpm_dir=${2:-}; shift 2 ;;
        --macs2-peak-dir) macs2_peak_dir=${2:-}; shift 2 ;;
        --seacr-peak-dir) seacr_peak_dir=${2:-}; shift 2 ;;
        --alignment-log-dir) alignment_log_dir=${2:-}; shift 2 ;;
        --duplicate-metrics-dir) duplicate_metrics_dir=${2:-}; shift 2 ;;
        --fastqc-dir) fastqc_dir=${2:-}; shift 2 ;;
        --fragment-length-dir) fragment_length_dir=${2:-}; shift 2 ;;
        --qc-summary) qc_summary=${2:-}; shift 2 ;;
        --frip-summary) frip_summary=${2:-}; shift 2 ;;
        *) echo "Unknown final-result fixture argument: $1" >&2; exit 2 ;;
    esac
done
for required in common_dir sample_results_root final_results_dir sample_manifest_name bam_dir cpm_dir \
    macs2_peak_dir seacr_peak_dir alignment_log_dir duplicate_metrics_dir fastqc_dir \
    fragment_length_dir qc_summary frip_summary; do
    [[ -n "${!required}" ]] || exit 2
done
# shellcheck source=../../../../../script/common/sample_manifest.sh
source "${common_dir}/sample_manifest.sh"
mkdir -p "${final_results_dir}" "${bam_dir}" "${cpm_dir}" "${macs2_peak_dir}" \
    "${seacr_peak_dir}" "${alignment_log_dir}" "${duplicate_metrics_dir}" \
    "${fastqc_dir}" "${fragment_length_dir}"

copy_file() {
    local source=$1 destination=$2
    [[ -s "${source}" ]] || { echo "Empty fixture output: ${source}" >&2; exit 1; }
    mkdir -p "$(dirname "${destination}")"
    cp -L "${source}" "${destination}"
}

mapfile -t sample_dirs < <(find "${sample_results_root}" -mindepth 1 -maxdepth 1 -type d -print | sort)
qc_files=(); frip_files=()
integration_summary="${final_results_dir}/integration_summary.tsv"
printf 'sample\tcontrol\n' > "${integration_summary}"
for sample_dir in "${sample_dirs[@]}"; do
    sample_manifest="${sample_dir}/${sample_manifest_name}"
    sample=$(manifest_require "${sample_manifest}" sample.id)
    role=$(manifest_require "${sample_manifest}" sample.role)
    peak_caller=$(manifest_require "${sample_manifest}" sample.peak_caller)
    filtered_bam=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.filtered_bam)
    filtered_bai=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.filtered_bai)
    cpm=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.cpm_bigwig)
    fragment=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.fragment_length)
    fastqc1=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.fastqc_r1)
    fastqc2=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.fastqc_r2)
    aligner_log=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.aligner_log)
    duplicate_log=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.duplicate_metrics)
    sample_qc=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.qc_summary)

    copy_file "${filtered_bam}" "${bam_dir}/$(basename "${filtered_bam}")"
    copy_file "${filtered_bai}" "${bam_dir}/$(basename "${filtered_bai}")"
    copy_file "${cpm}" "${cpm_dir}/$(basename "${cpm}")"
    copy_file "${fragment}" "${fragment_length_dir}/$(basename "${fragment}")"
    copy_file "${fastqc1}" "${fastqc_dir}/$(basename "${fastqc1}")"
    copy_file "${fastqc2}" "${fastqc_dir}/$(basename "${fastqc2}")"
    copy_file "${aligner_log}" "${alignment_log_dir}/$(basename "${aligner_log}")"
    copy_file "${duplicate_log}" "${duplicate_metrics_dir}/$(basename "${duplicate_log}")"

    if [[ "${peak_caller}" == macs2 ]]; then
        peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.macs2_peak)
        peak_dir=${macs2_peak_dir}
    elif [[ "${role}" == control ]]; then
        peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.seacr_no_control_peak)
        peak_dir=${seacr_peak_dir}
    else
        peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.seacr_control_peak)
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
copy_file "${sample_results_root}/postprocess_qc.tsv" "${final_results_dir}/postprocess_qc.tsv"
