#!/usr/bin/env bash
set -euo pipefail

qc_script_dir=''; common_dir=''; root_result_dir=''; contract_name=''
while (( $# > 0 )); do
    case "$1" in
        --qc-script-dir) qc_script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --root-result-dir) root_result_dir=${2:-}; shift 2 ;;
        --contract-name) contract_name=${2:-}; shift 2 ;;
        *) echo "Unknown post-QC fixture argument: $1" >&2; exit 2 ;;
    esac
done
for required in qc_script_dir common_dir root_result_dir contract_name; do
    [[ -n "${!required}" ]] || exit 2
done
[[ -d "${qc_script_dir}" && -d "${root_result_dir}" ]] || exit 1
# shellcheck source=../../../../../script/common/output_contract.sh
source "${common_dir}/output_contract.sh"

mapfile -t sample_dirs < <(find "${root_result_dir}" -mindepth 1 -maxdepth 1 -type d -print | sort)
(( ${#sample_dirs[@]} == 3 )) || {
    echo "Expected three sample directories, received ${#sample_dirs[@]}" >&2
    exit 1
}
summary="${root_result_dir}/postprocess_qc.tsv"
printf 'sample\tstatus\n' > "${summary}"
for sample_dir in "${sample_dirs[@]}"; do
    contract="${sample_dir}/${contract_name}"
    sample=$(contract_require "${contract}" sample.id)
    role=$(contract_require "${contract}" sample.role)
    peak_caller=$(contract_require "${contract}" sample.peak_caller)
    filtered_bam=$(contract_output_path "${contract}" "${sample_dir}" file.filtered_bam)
    bedgraph=$(contract_output_path "${contract}" "${sample_dir}" file.bedgraph)
    fragment=$(contract_output_path "${contract}" "${sample_dir}" file.fragment_length)
    qc_summary=$(contract_output_path "${contract}" "${sample_dir}" file.qc_summary)
    dependency="${sample_dir}/dependency_check.tsv"
    [[ -s "${filtered_bam}" && -s "${bedgraph}" && -s "${dependency}" ]] || {
        echo "Fixture found incomplete sample outputs for ${sample}" >&2
        exit 1
    }
    mkdir -p "$(dirname "${fragment}")" "$(dirname "${qc_summary}")"
    printf 'sample=%s\nartifact=fragment_length\n' "${sample}" > "${fragment}"
    control=$(awk -F'\t' 'NR == 2 { print $2 }' "${dependency}")
    printf 'sample,control,status\n%s,%s,ok\n' "${sample}" "${control}" > "${qc_summary}"

    case "${peak_caller}" in
        macs2) peak=$(contract_output_path "${contract}" "${sample_dir}" file.macs2_peak) ;;
        seacr)
            if [[ "${role}" == control ]]; then
                peak=$(contract_output_path "${contract}" "${sample_dir}" file.seacr_no_control_peak)
            else
                peak=$(contract_output_path "${contract}" "${sample_dir}" file.seacr_control_peak)
            fi
            ;;
        *) exit 2 ;;
    esac
    printf '0.75\n' > "${peak}.frip"
    printf '%s\tok\n' "${sample}" >> "${summary}"
done
