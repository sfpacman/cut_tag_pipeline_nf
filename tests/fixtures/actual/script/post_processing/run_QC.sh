#!/usr/bin/env bash
set -euo pipefail

qc_script_dir=''; common_dir=''; sample_results_root=''; sample_manifest_name=''
while (( $# > 0 )); do
    case "$1" in
        --qc-script-dir) qc_script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --sample-results-root) sample_results_root=${2:-}; shift 2 ;;
        --sample-manifest-name) sample_manifest_name=${2:-}; shift 2 ;;
        *) echo "Unknown post-QC fixture argument: $1" >&2; exit 2 ;;
    esac
done
for required in qc_script_dir common_dir sample_results_root sample_manifest_name; do
    [[ -n "${!required}" ]] || exit 2
done
[[ -d "${qc_script_dir}" && -d "${sample_results_root}" ]] || exit 1
# shellcheck source=../../../../../script/common/sample_manifest.sh
source "${common_dir}/sample_manifest.sh"

mapfile -t sample_dirs < <(find "${sample_results_root}" -mindepth 1 -maxdepth 1 -type d -print | sort)
(( ${#sample_dirs[@]} == 3 )) || {
    echo "Expected three sample directories, received ${#sample_dirs[@]}" >&2
    exit 1
}
summary="${sample_results_root}/postprocess_qc.tsv"
printf 'sample\tstatus\n' > "${summary}"
for sample_dir in "${sample_dirs[@]}"; do
    sample_manifest="${sample_dir}/${sample_manifest_name}"
    sample=$(manifest_require "${sample_manifest}" sample.id)
    role=$(manifest_require "${sample_manifest}" sample.role)
    peak_caller=$(manifest_require "${sample_manifest}" sample.peak_caller)
    filtered_bam=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.filtered_bam)
    bedgraph=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.bedgraph)
    fragment=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.fragment_length)
    qc_summary=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.qc_summary)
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
        macs2) peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.macs2_peak) ;;
        seacr)
            if [[ "${role}" == control ]]; then
                peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.seacr_no_control_peak)
            else
                peak=$(manifest_output_path "${sample_manifest}" "${sample_dir}" file.seacr_control_peak)
            fi
            ;;
        *) exit 2 ;;
    esac
    printf '0.75\n' > "${peak}.frip"
    printf '%s\tok\n' "${sample}" >> "${summary}"
done
