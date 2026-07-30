#!/usr/bin/env bash
set -euo pipefail

if (( $# < 2 )); then
    echo "Usage: symlink_final_result.sh ROOT_RESULT_DIR FINAL_RESULT_DIR" >&2
    exit 2
fi

root_result_dir=$1
final_result_dir=$2
shopt -s nullglob

mkdir -p \
    "${final_result_dir}/bam" \
    "${final_result_dir}/cpm" \
    "${final_result_dir}/peak" \
    "${final_result_dir}/QC/bowtie2" \
    "${final_result_dir}/QC/picard" \
    "${final_result_dir}/fastqc" \
    "${final_result_dir}/fragment_length"

copy_file() {
    local source=$1
    local destination=$2
    [[ -s "${source}" ]] || {
        echo "Cannot publish empty fixture output: ${source}" >&2
        exit 1
    }
    mkdir -p "$(dirname "${destination}")"
    cp -L "${source}" "${destination}"
}

sample_dirs=("${root_result_dir}"/*/)
summary="${final_result_dir}/integration_summary.tsv"
printf 'sample\tcontrol\n' > "${summary}"

for sample_dir in "${sample_dirs[@]}"; do
    sample=$(basename "${sample_dir}")
    copy_file \
        "${sample_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam" \
        "${final_result_dir}/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
    copy_file \
        "${sample_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam.bai" \
        "${final_result_dir}/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam.bai"
    copy_file \
        "${sample_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_CPM.bw" \
        "${final_result_dir}/cpm/${sample}_hg38_bowtie2_sorted_CPM.bw"
    copy_file \
        "${sample_dir}/alignment/bam/${sample}_fragmentLen.txt" \
        "${final_result_dir}/fragment_length/${sample}_fragmentLen.txt"
    copy_file \
        "${sample_dir}/fastqc/${sample}_R1_fastqc.html" \
        "${final_result_dir}/fastqc/${sample}_R1_fastqc.html"
    copy_file \
        "${sample_dir}/fastqc/${sample}_R2_fastqc.html" \
        "${final_result_dir}/fastqc/${sample}_R2_fastqc.html"
    copy_file \
        "${sample_dir}/alignment/bam/bowtie2_summary/${sample}_bowtie2.log" \
        "${final_result_dir}/QC/bowtie2/${sample}_bowtie2.log"
    copy_file \
        "${sample_dir}/alignment/bam/picard_summary/${sample}_hg38_bowtie2_picard_rmDup.txt" \
        "${final_result_dir}/QC/picard/${sample}_hg38_bowtie2_picard_rmDup.txt"

    for peak_file in "${sample_dir}"/peak_calling/*/*; do
        peak_type=$(basename "$(dirname "${peak_file}")")
        copy_file "${peak_file}" "${final_result_dir}/peak/${peak_type}/$(basename "${peak_file}")"
    done

    control=$(awk -F'\t' 'NR == 2 { print $2 }' "${sample_dir}/dependency_check.tsv")
    printf '%s\t%s\n' "${sample}" "${control}" >> "${summary}"
done

qc_files=("${root_result_dir}"/*/QC_summary/*_qc_summary.csv)
awk 'FNR == 1 && NR != 1 { next } { print }' "${qc_files[@]}" \
    > "${final_result_dir}/sample_results_QC_summary.csv"
copy_file "${root_result_dir}/postprocess_qc.tsv" "${final_result_dir}/postprocess_qc.tsv"
