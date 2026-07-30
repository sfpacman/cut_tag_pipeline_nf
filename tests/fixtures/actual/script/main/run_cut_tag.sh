#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Fixture run_cut_tag.sh expects the Stage 3 named argument interface' >&2
}

fastq1=''; fastq2=''; output_root=''; sample=''; script_dir=''; common_dir=''; sample_manifest=''
skip_trimming='false'; run_rose2='false'; use_spike_in='false'; peak_caller=''
control_bedgraph=''; control_bam=''; is_transcription_factor='false'
while (( $# > 0 )); do
    case "$1" in
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --output-root) output_root=${2:-}; shift 2 ;;
        --sample) sample=${2:-}; shift 2 ;;
        --script-dir) script_dir=${2:-}; shift 2 ;;
        --common-dir) common_dir=${2:-}; shift 2 ;;
        --sample-manifest) sample_manifest=${2:-}; shift 2 ;;
        --skip-trimming) skip_trimming=${2:-}; shift 2 ;;
        --run-rose2) run_rose2=${2:-}; shift 2 ;;
        --use-spike-in) use_spike_in=${2:-}; shift 2 ;;
        --peak-caller) peak_caller=${2:-}; shift 2 ;;
        --control-bedgraph) control_bedgraph=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --is-transcription-factor) is_transcription_factor=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown fixture argument: $1" >&2; exit 2 ;;
    esac
done

for required in fastq1 fastq2 output_root sample common_dir sample_manifest peak_caller; do
    [[ -n "${!required}" ]] || { echo "Missing fixture argument: ${required}" >&2; exit 2; }
done
[[ -s "${fastq1}" && -s "${fastq2}" ]] || {
    echo "Fixture FASTQ inputs are missing for ${sample}" >&2
    exit 1
}
gzip -t "${fastq1}" "${fastq2}"
# shellcheck source=../../../../../script/common/sample_manifest.sh
source "${common_dir}/sample_manifest.sh"
[[ "$(manifest_require "${sample_manifest}" sample.id)" == "${sample}" ]] || {
    echo "Fixture sample manifest does not belong to ${sample}" >&2
    exit 1
}

control_id=NONE
if [[ -n "${control_bam}" || -n "${control_bedgraph}" ]]; then
    [[ -n "${control_bam}" && -n "${control_bedgraph}" ]] || {
        echo "Treatment ${sample} received an incomplete control pair" >&2
        exit 1
    }
    [[ -s "${control_bam}" && -s "${control_bedgraph}" ]] || {
        echo "Treatment ${sample} received empty control files" >&2
        exit 1
    }
    control_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${control_bam}")
    bedgraph_control_id=$(awk -F= '$1 == "sample" { print $2; exit }' "${control_bedgraph}")
    [[ -n "${control_id}" && "${control_id}" == "${bedgraph_control_id}" ]] || {
        echo "Treatment ${sample} received mismatched control files" >&2
        exit 1
    }
fi

write_marker_key() {
    local key=$1
    local artifact=$2
    local output
    output=$(manifest_output_path "${sample_manifest}" "${output_root}" "${key}")
    mkdir -p "$(dirname "${output}")"
    printf 'sample=%s\nartifact=%s\ncontrol=%s\n' \
        "${sample}" "${artifact}" "${control_id}" > "${output}"
}

for spec in \
    'file.raw_bam:raw_bam' \
    'file.sequence_depth:sequence_depth' \
    'file.sorted_bam:sorted_bam' \
    'file.rmdup_bam:rmdup_bam' \
    'file.filtered_bam:filtered_bam' \
    'file.filtered_bai:filtered_bai' \
    'file.name_fixed_bam:name_fixed_bam' \
    'file.cpm_bigwig:cpm_bigwig' \
    'file.scale_factor:scale_factor' \
    'file.aligner_log:aligner_log' \
    'file.duplicate_metrics:duplicate_metrics' \
    'file.bedgraph:bedgraph' \
    'file.fastqc_r1:fastqc_r1' \
    'file.fastqc_r2:fastqc_r2'; do
    write_marker_key "${spec%%:*}" "${spec#*:}"
done

case "${skip_trimming,,}" in
    false|no|n|0|'')
        for spec in \
            'file.trimmed_r1_paired:trimmed_r1_paired' \
            'file.trimmed_r1_unpaired:trimmed_r1_unpaired' \
            'file.trimmed_r2_paired:trimmed_r2_paired' \
            'file.trimmed_r2_unpaired:trimmed_r2_unpaired'; do
            write_marker_key "${spec%%:*}" "${spec#*:}"
        done
        ;;
    true|yes|y|1) ;;
    *) echo "Invalid skip-trimming value: ${skip_trimming}" >&2; exit 2 ;;
esac

case "${use_spike_in,,}" in
    true|yes|y|1)
        write_marker_key file.spike_bam spike_bam
        write_marker_key file.spike_sequence_depth spike_sequence_depth
        write_marker_key file.spike_aligner_log spike_aligner_log
        ;;
    false|no|n|0|'') ;;
    *) echo "Invalid use_spike_in value: ${use_spike_in}" >&2; exit 2 ;;
esac

case "${peak_caller,,}" in
    macs2)
        peak=$(manifest_output_path "${sample_manifest}" "${output_root}" file.macs2_peak)
        sorted_peak=$(manifest_output_path "${sample_manifest}" "${output_root}" file.macs2_sorted_peak)
        summary=$(manifest_output_path "${sample_manifest}" "${output_root}" file.macs2_summary)
        mkdir -p "$(dirname "${peak}")" "$(dirname "${sorted_peak}")" "$(dirname "${summary}")"
        printf 'chr1\t100\t200\t%s_peak\t1000\t.\t10\t20\t30\t50\n' "${sample}" > "${peak}"
        cp "${peak}" "${sorted_peak}"
        printf 'sample=%s\nartifact=macs2_summary\ncontrol=%s\n' "${sample}" "${control_id}" > "${summary}"
        ;;
    seacr)
        if [[ "${control_id}" == NONE ]]; then
            peak=$(manifest_output_path "${sample_manifest}" "${output_root}" file.seacr_no_control_peak)
        else
            peak=$(manifest_output_path "${sample_manifest}" "${output_root}" file.seacr_control_peak)
        fi
        mkdir -p "$(dirname "${peak}")"
        printf 'chr1\t100\t200\t1\n' > "${peak}"
        ;;
    *) echo "Unsupported fixture peak caller: ${peak_caller}" >&2; exit 2 ;;
esac

printf 'sample\tcontrol\n%s\t%s\n' "${sample}" "${control_id}" \
    > "${output_root}/dependency_check.tsv"
