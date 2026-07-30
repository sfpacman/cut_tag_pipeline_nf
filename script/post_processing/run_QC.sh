#!/usr/bin/env bash
set -euo pipefail

if (( $# < 2 )); then
    echo "Usage: run_QC.sh QC_SCRIPT_DIR ROOT_RESULT_DIR" >&2
    exit 2
fi

qc_script_dir=$1
root_result_folder=$2
shopt -s nullglob

sample_folders=("${root_result_folder}"/*/)
for folder in "${sample_folders[@]}"; do
    sample=$(basename "${folder}")
    [[ "${sample}" == final_result* || "${sample}" == multiqc_data ]] && continue

    raw_bams=("${folder}"/alignment/bam/*_hg38_bowtie2.bam)
    filtered_bams=("${folder}"/alignment/bam/*_qualityScore_2_sorted.bam)
    picard_logs=("${folder}"/alignment/bam/picard_summary/*_picard_rmDup.txt)
    bowtie_logs=("${folder}"/alignment/bam/bowtie2_summary/*_bowtie2.log)
    scale_factors=("${folder}"/alignment/bam/*.scaleFactor)

    if (( ${#raw_bams[@]} == 0 || ${#filtered_bams[@]} == 0 || ${#picard_logs[@]} == 0 || ${#bowtie_logs[@]} == 0 || ${#scale_factors[@]} == 0 )); then
        echo "Skipping QC for ${sample}: one or more required alignment outputs are missing" >&2
        continue
    fi

    raw_bam=${raw_bams[0]}
    filtered_bam=${filtered_bams[0]}
    fragment_file="${folder}/alignment/bam/${sample}_fragmentLen.txt"
    bash "${qc_script_dir}/get_fragmentLen.sh" "${raw_bam}" "${fragment_file}"

    mkdir -p "${folder}/QC_summary"
    output_file="${folder}/QC_summary/${sample}_qc_summary.csv"

    peak_files=(
        "${folder}"/peak_calling/macs2/*_peaks.narrowPeak
        "${folder}"/peak_calling/SEACR/*.stringent.bed
    )

    frip_files=()
    for peak in "${peak_files[@]}"; do
        [[ -s "${peak}" ]] || continue
        frip_file="${peak}.frip"
        Rscript "${qc_script_dir}/cal_frip.R" \
            --bam "${filtered_bam}" \
            --peak "${peak}" \
            --out "${frip_file}"
        frip_files+=("${frip_file}")
    done

    # The legacy summary is one row per sample, so use the first deterministic
    # peak set. Per-peak FRiP files remain available in peak_calling/.
    if (( ${#frip_files[@]} == 0 )); then
        frip_file="${folder}/QC_summary/${sample}.no_peak.frip"
        printf '0\n' > "${frip_file}"
    else
        IFS=$'\n' frip_files=($(printf '%s\n' "${frip_files[@]}" | sort))
        unset IFS
        frip_file=${frip_files[0]}
    fi

    Rscript "${qc_script_dir}/parse_QC_summary.R" \
        --frip_path "${frip_file}" \
        --scale_factor "${scale_factors[0]}" \
        --fragmentLen_list_path "${fragment_file}" \
        --picard_log_path "${picard_logs[0]}" \
        --bowtie2_log_path "${bowtie_logs[0]}" \
        --sample "${sample}" \
        --output_file "${output_file}"
done
