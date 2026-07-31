#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_QC.sh --qc-script-dir DIR --common-dir DIR \
  --sample-results-root DIR --sample-manifest-name FILE
USAGE
}

qc_script_dir=''; common_dir=''; sample_results_root=''; sample_manifest_name=''
while (( $# > 0 )); do
    case "$1" in
        --qc-script-dir) qc_script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --sample-results-root) sample_results_root=${2:-}; shift 2 ;;
        --sample-manifest-name) sample_manifest_name=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in qc_script_dir common_dir sample_results_root sample_manifest_name; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -d "${qc_script_dir}" && -d "${sample_results_root}" ]] || {
    echo 'QC script directory or sample-results directory is missing' >&2
    exit 1
}
# shellcheck source=../common/sample_manifest.sh
source "${common_dir}/sample_manifest.sh"

shopt -s nullglob
mapfile -t sample_dirs < <(find "${sample_results_root}" -mindepth 1 -maxdepth 1 -type d -print | sort)
for sample_dir in "${sample_dirs[@]}"; do
    sample_manifest="${sample_dir}/${sample_manifest_name}"
    [[ -s "${sample_manifest}" ]] || {
        echo "Sample manifest not found for ${sample_dir}: ${sample_manifest}" >&2
        exit 1
    }

    sample=$(manifest_require "${sample_manifest}" 'sample.id')
    role=$(manifest_require "${sample_manifest}" 'sample.role')
    peak_caller=$(manifest_require "${sample_manifest}" 'sample.peak_caller')
    raw_bam=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.raw_bam')
    filtered_bam=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.filtered_bam')
    duplicate_metrics=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.duplicate_metrics')
    aligner_log=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.aligner_log')
    scale_factor=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.scale_factor')
    fragment_length=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.fragment_length')
    qc_summary=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.qc_summary')
    no_peak_frip=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.no_peak_frip')

    for required_file in "${raw_bam}" "${filtered_bam}" "${duplicate_metrics}" "${aligner_log}" "${scale_factor}"; do
        [[ -s "${required_file}" ]] || {
            echo "Required QC input is missing for ${sample}: ${required_file}" >&2
            exit 1
        }
    done

    ensure_parent_dir "${fragment_length}"
    bash "${qc_script_dir}/get_fragmentLen.sh" \
        --bam "${raw_bam}" \
        --output "${fragment_length}"

    case "${peak_caller}" in
        macs2)
            peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.macs2_peak')
            ;;
        seacr)
            if [[ "${role}" == 'control' ]]; then
                peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.seacr_no_control_peak')
            else
                peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" 'file.seacr_control_peak')
            fi
            ;;
        *)
            echo "Unsupported peak caller in ${sample_manifest}: ${peak_caller}" >&2
            exit 1
            ;;
    esac

    if [[ -s "${peak}" ]]; then
        frip_file="${peak}.frip"
        Rscript "${qc_script_dir}/cal_frip.R" \
            --bam "${filtered_bam}" \
            --peak "${peak}" \
            --out "${frip_file}"
    else
        frip_file=${no_peak_frip}
        ensure_parent_dir "${frip_file}"
        printf '0\n' > "${frip_file}"
    fi

    ensure_parent_dir "${qc_summary}"
    Rscript "${qc_script_dir}/parse_QC_summary.R" \
        --frip_path "${frip_file}" \
        --scale_factor "${scale_factor}" \
        --fragmentLen_list_path "${fragment_length}" \
        --picard_log_path "${duplicate_metrics}" \
        --bowtie2_log_path "${aligner_log}" \
        --sample "${sample}" \
        --output_file "${qc_summary}"
done
