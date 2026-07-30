#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_QC.sh --qc-script-dir DIR --common-dir DIR \
  --root-result-dir DIR --contract-name FILE
USAGE
}

qc_script_dir=''; common_dir=''; root_result_dir=''; contract_name=''
while (( $# > 0 )); do
    case "$1" in
        --qc-script-dir) qc_script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --root-result-dir) root_result_dir=${2:-}; shift 2 ;;
        --contract-name) contract_name=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in qc_script_dir common_dir root_result_dir contract_name; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -d "${qc_script_dir}" && -d "${root_result_dir}" ]] || {
    echo 'QC script directory or sample-results directory is missing' >&2
    exit 1
}
# shellcheck source=../common/output_contract.sh
source "${common_dir}/output_contract.sh"

shopt -s nullglob
mapfile -t sample_dirs < <(find "${root_result_dir}" -mindepth 1 -maxdepth 1 -type d -print | sort)
for sample_dir in "${sample_dirs[@]}"; do
    contract="${sample_dir}/${contract_name}"
    [[ -s "${contract}" ]] || {
        echo "Output contract not found for ${sample_dir}: ${contract}" >&2
        exit 1
    }

    sample=$(contract_require "${contract}" 'sample.id')
    role=$(contract_require "${contract}" 'sample.role')
    peak_caller=$(contract_require "${contract}" 'sample.peak_caller')
    raw_bam=$(contract_output_path "${contract}" "${sample_dir}" 'file.raw_bam')
    filtered_bam=$(contract_output_path "${contract}" "${sample_dir}" 'file.filtered_bam')
    duplicate_metrics=$(contract_output_path "${contract}" "${sample_dir}" 'file.duplicate_metrics')
    aligner_log=$(contract_output_path "${contract}" "${sample_dir}" 'file.aligner_log')
    scale_factor=$(contract_output_path "${contract}" "${sample_dir}" 'file.scale_factor')
    fragment_length=$(contract_output_path "${contract}" "${sample_dir}" 'file.fragment_length')
    qc_summary=$(contract_output_path "${contract}" "${sample_dir}" 'file.qc_summary')
    no_peak_frip=$(contract_output_path "${contract}" "${sample_dir}" 'file.no_peak_frip')

    for required_file in "${raw_bam}" "${filtered_bam}" "${duplicate_metrics}" "${aligner_log}" "${scale_factor}"; do
        [[ -s "${required_file}" ]] || {
            echo "Required QC input is missing for ${sample}: ${required_file}" >&2
            exit 1
        }
    done

    contract_ensure_parent "${fragment_length}"
    bash "${qc_script_dir}/get_fragmentLen.sh" "${raw_bam}" "${fragment_length}"

    case "${peak_caller}" in
        macs2)
            peak=$(contract_output_path "${contract}" "${sample_dir}" 'file.macs2_peak')
            ;;
        seacr)
            if [[ "${role}" == 'control' ]]; then
                peak=$(contract_output_path "${contract}" "${sample_dir}" 'file.seacr_no_control_peak')
            else
                peak=$(contract_output_path "${contract}" "${sample_dir}" 'file.seacr_control_peak')
            fi
            ;;
        *)
            echo "Unsupported peak caller in ${contract}: ${peak_caller}" >&2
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
        contract_ensure_parent "${frip_file}"
        printf '0\n' > "${frip_file}"
    fi

    contract_ensure_parent "${qc_summary}"
    Rscript "${qc_script_dir}/parse_QC_summary.R" \
        --frip_path "${frip_file}" \
        --scale_factor "${scale_factor}" \
        --fragmentLen_list_path "${fragment_length}" \
        --picard_log_path "${duplicate_metrics}" \
        --bowtie2_log_path "${aligner_log}" \
        --sample "${sample}" \
        --output_file "${qc_summary}"
done
