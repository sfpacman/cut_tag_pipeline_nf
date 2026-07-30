#!/usr/bin/env bash
set -euo pipefail

if (( $# < 2 )); then
    echo "Usage: symlink_final_result.sh ROOT_RESULT_DIR FINAL_RESULT_DIR" >&2
    exit 2
fi

root_result_folder=$(realpath "$1")
final_result_folder=$2
root_result_folder_name=$(basename "${root_result_folder}")
shopt -s nullglob

mkdir -p \
    "${final_result_folder}/bam" \
    "${final_result_folder}/cpm" \
    "${final_result_folder}/peak" \
    "${final_result_folder}/QC/bowtie2" \
    "${final_result_folder}/QC/picard" \
    "${final_result_folder}/fastqc" \
    "${final_result_folder}/fragment_length"

copy_or_link() {
    local source=$1
    local destination=$2
    mkdir -p "$(dirname "${destination}")"
    rm -f "${destination}"
    ln "${source}" "${destination}" 2>/dev/null || cp -L "${source}" "${destination}"
}

for bam in "${root_result_folder}"/*/alignment/bam/*_qualityScore_2_sorted.bam; do
    copy_or_link "${bam}" "${final_result_folder}/bam/$(basename "${bam}")"
    if [[ -e "${bam}.bai" ]]; then
        copy_or_link "${bam}.bai" "${final_result_folder}/bam/$(basename "${bam}").bai"
    fi
done

for fragment_file in "${root_result_folder}"/*/alignment/bam/*_fragmentLen.txt; do
    copy_or_link "${fragment_file}" "${final_result_folder}/fragment_length/$(basename "${fragment_file}")"
done

for bigwig in "${root_result_folder}"/*/alignment/bam/*_CPM.bw; do
    copy_or_link "${bigwig}" "${final_result_folder}/cpm/$(basename "${bigwig}")"
done

for peak_folder in "${root_result_folder}"/*/peak_calling/*; do
    [[ -d "${peak_folder}" ]] || continue
    peak_type=$(basename "${peak_folder}")
    for peak in "${peak_folder}"/*; do
        [[ -f "${peak}" ]] || continue
        [[ "$(basename "${peak}")" == *_summary.txt ]] && continue
        copy_or_link "${peak}" "${final_result_folder}/peak/${peak_type}/$(basename "${peak}")"
    done
done

for fastqc_html in "${root_result_folder}"/*/fastqc/*.html; do
    copy_or_link "${fastqc_html}" "${final_result_folder}/fastqc/$(basename "${fastqc_html}")"
done

for bowtie_log in "${root_result_folder}"/*/alignment/bam/bowtie2_summary/*_bowtie2.log; do
    copy_or_link "${bowtie_log}" "${final_result_folder}/QC/bowtie2/$(basename "${bowtie_log}")"
done

for picard_log in "${root_result_folder}"/*/alignment/bam/picard_summary/*_picard*.txt; do
    copy_or_link "${picard_log}" "${final_result_folder}/QC/picard/$(basename "${picard_log}")"
done

qc_csvs=("${root_result_folder}"/*/QC_summary/*.csv)
if (( ${#qc_csvs[@]} > 0 )); then
    awk 'FNR == 1 && NR != 1 { next } { print }' "${qc_csvs[@]}" \
        > "${final_result_folder}/${root_result_folder_name}_QC_summary.csv"
fi

frip_files=("${root_result_folder}"/*/peak_calling/*/*.frip)
if (( ${#frip_files[@]} > 0 )); then
    cat "${frip_files[@]}" \
        > "${final_result_folder}/${root_result_folder_name}_frip_score_summary.txt"
fi
