#!/usr/bin/env bash
set -euo pipefail

if (( $# < 2 )); then
    echo "Usage: run_QC.sh QC_SCRIPT_DIR ROOT_RESULT_DIR" >&2
    exit 2
fi

qc_script_dir=$1
root_result_dir=$2
[[ -d "${qc_script_dir}" && -d "${root_result_dir}" ]] || {
    echo "Post-processing fixture inputs are missing" >&2
    exit 1
}

shopt -s nullglob
sample_dirs=("${root_result_dir}"/*/)
(( ${#sample_dirs[@]} == 3 )) || {
    echo "Expected three completed sample directories, received ${#sample_dirs[@]}" >&2
    exit 1
}

summary="${root_result_dir}/postprocess_qc.tsv"
printf 'sample\tstatus\n' > "${summary}"
for sample_dir in "${sample_dirs[@]}"; do
    sample=$(basename "${sample_dir}")
    filtered_bam="${sample_dir}/alignment/bam/${sample}_hg38_bowtie2_sorted_rmDup_qualityScore_2_sorted.bam"
    bedgraph="${sample_dir}/alignment/bed/${sample}_hg38_bowtie2_fragments_normalized.bedgraph"
    dependency="${sample_dir}/dependency_check.tsv"
    [[ -s "${filtered_bam}" && -s "${bedgraph}" && -s "${dependency}" ]] || {
        echo "Post-processing fixture found incomplete outputs for ${sample}" >&2
        exit 1
    }
    printf '%s\tok\n' "${sample}" >> "${summary}"
done
