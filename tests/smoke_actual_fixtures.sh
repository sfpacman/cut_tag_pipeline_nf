#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture_dir="${repo_dir}/tests/fixtures/actual/script"
common_dir="${repo_dir}/script/common"
data_dir="${repo_dir}/tests/data/fastq"
ref_dir="${repo_dir}/debug/stub/ref"
expected_output_manifest="${repo_dir}/tests/expected/actual_outputs.txt"

sample_results_dir='artifacts/sample_runs'
pooled_results_dir='artifacts/pooled_runs'
idr_results_dir='artifacts/idr_runs'
post_processing_dir='reports/postprocess'
post_processing_samples_dir='staged_samples'
final_results_name='deliverables'
sample_manifest_name='sample-run-manifest.tsv'

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/cut-tag-stage3-fixture-smoke.XXXXXX")
cleanup() {
    if [[ "${KEEP_TEST_OUTPUTS:-false}" == true ]]; then
        printf 'Retained fixture smoke-test directory: %s\n' "${tmp_dir}" >&2
    else
        rm -rf "${tmp_dir}"
    fi
}
trap cleanup EXIT

write_sample_manifest() {
    local output=$1 sample=$2 role=$3 replicate_group=$4 replicate_number=$5
    python3 "${repo_dir}/tests/write_fixture_sample_manifest.py" \
        --output "${output}" \
        --sample "${sample}" \
        --role "${role}" \
        --replicate-group "${replicate_group}" \
        --replicate-number "${replicate_number}" \
        --peak-caller macs2 \
        --ref-dir "${ref_dir}"
}

run_sample() {
    local task_dir=$1 sample=$2 role=$3 replicate_group=$4 replicate_number=$5 fastq_1=$6 fastq_2=$7
    local control_bedgraph=${8:-} control_bam=${9:-}
    local sample_root="${task_dir}/sample-${sample}"
    local sample_manifest="${sample_root}/${sample_manifest_name}"

    mkdir -p "${sample_root}"
    write_sample_manifest \
        "${sample_manifest}" "${sample}" "${role}" "${replicate_group}" "${replicate_number}"
    bash "${fixture_dir}/main/run_cut_tag.sh" \
        --fastq1 "${fastq_1}" \
        --fastq2 "${fastq_2}" \
        --output-root "${sample_root}" \
        --sample "${sample}" \
        --script-dir "${fixture_dir}/main" \
        --common-dir "${common_dir}" \
        --sample-manifest "${sample_manifest}" \
        --skip-trimming false \
        --run-rose2 false \
        --use-spike-in false \
        --peak-caller macs2 \
        --control-bedgraph "${control_bedgraph}" \
        --control-bam "${control_bam}" \
        --is-transcription-factor false
}

control_task="${tmp_dir}/work/control"
rep1_task="${tmp_dir}/work/rep1"
rep2_task="${tmp_dir}/work/rep2"
pooled_task="${tmp_dir}/work/pooled"
idr_task="${tmp_dir}/work/idr"
post_task="${tmp_dir}/work/post"
results_dir="${tmp_dir}/results"

run_sample \
    "${control_task}" IgG_rep1 control IgG 1 \
    "${data_dir}/IgG_rep1_R1.fastq.gz" \
    "${data_dir}/IgG_rep1_R2.fastq.gz"

control_root="${control_task}/sample-IgG_rep1"
control_bam="${control_root}/mapping/bam/IgG_rep1.testref.bowtie2.q7.proper.bam"
control_bedgraph="${control_root}/tracks/bedgraph/IgG_rep1.testref.bowtie2.normalized.bedgraph"

run_sample \
    "${rep1_task}" H3K27ac_rep1 sample H3K27ac 1 \
    "${data_dir}/H3K27ac_rep1_R1.fastq.gz" \
    "${data_dir}/H3K27ac_rep1_R2.fastq.gz" \
    "${control_bedgraph}" "${control_bam}"

run_sample \
    "${rep2_task}" H3K27ac_rep2 sample H3K27ac 2 \
    "${data_dir}/H3K27ac_rep2_R1.fastq.gz" \
    "${data_dir}/H3K27ac_rep2_R2.fastq.gz" \
    "${control_bedgraph}" "${control_bam}"

rep1_root="${rep1_task}/sample-H3K27ac_rep1"
rep2_root="${rep2_task}/sample-H3K27ac_rep2"
rep1_bam="${rep1_root}/mapping/bam/H3K27ac_rep1.testref.bowtie2.q7.proper.bam"
rep2_bam="${rep2_root}/mapping/bam/H3K27ac_rep2.testref.bowtie2.q7.proper.bam"
rep1_peak="${rep1_root}/peaks/macs2/H3K27ac_rep1.testref.peaks.narrowPeak"
rep2_peak="${rep2_root}/peaks/macs2/H3K27ac_rep2.testref.peaks.narrowPeak"

pooled_root="${pooled_task}/group-H3K27ac"
pooled_peak="${pooled_root}/H3K27ac.pooled.narrowPeak"
pooled_summary="${pooled_root}/H3K27ac.pooled.macs2.log"
mkdir -p "${pooled_root}"
bash "${fixture_dir}/pooled_sample_processing/pooled_run_macs2.sh" \
    --output-peak "${pooled_peak}" \
    --output-summary "${pooled_summary}" \
    --control-bam "${control_bam}" \
    --genome-size 1000000 \
    --replicate-bam "${rep1_bam}" \
    --replicate-bam "${rep2_bam}"

idr_root="${idr_task}/group-H3K27ac"
idr_peak="${idr_root}/H3K27ac.idr.narrowPeak"
idr_summary="${idr_root}/H3K27ac.idr.log"
mkdir -p "${idr_root}"
bash "${fixture_dir}/pooled_sample_processing/run_idr.sh" \
    --replicate-peak "${rep1_peak}" \
    --replicate-peak "${rep2_peak}" \
    --pooled-peak "${pooled_peak}" \
    --output-peak "${idr_peak}" \
    --output-summary "${idr_summary}" \
    --threshold 0.1

post_processing_root="${post_task}/${post_processing_dir}"
post_processing_samples="${post_processing_root}/${post_processing_samples_dir}"
final_results="${post_processing_root}/${final_results_name}"
mkdir -p "${post_processing_samples}"
cp -a "${control_root}" "${post_processing_samples}/"
cp -a "${rep1_root}" "${post_processing_samples}/"
cp -a "${rep2_root}" "${post_processing_samples}/"

bash "${fixture_dir}/post_processing/run_QC.sh" \
    --qc-script-dir "${fixture_dir}/post_processing/QC" \
    --common-dir "${common_dir}" \
    --sample-results-root "${post_processing_samples}" \
    --sample-manifest-name "${sample_manifest_name}"

bash "${fixture_dir}/post_processing/symlink_final_result.sh" \
    --common-dir "${common_dir}" \
    --sample-results-root "${post_processing_samples}" \
    --final-results-dir "${final_results}" \
    --sample-manifest-name "${sample_manifest_name}" \
    --bam-dir "${final_results}/files/bam" \
    --cpm-dir "${final_results}/files/cpm" \
    --macs2-peak-dir "${final_results}/files/peaks/macs2" \
    --seacr-peak-dir "${final_results}/files/peaks/seacr" \
    --alignment-log-dir "${final_results}/quality/alignment" \
    --duplicate-metrics-dir "${final_results}/quality/duplicates" \
    --fastqc-dir "${final_results}/quality/fastqc" \
    --fragment-length-dir "${final_results}/quality/fragments" \
    --qc-summary "${final_results}/combined_qc.csv" \
    --frip-summary "${final_results}/combined_frip.txt"

printf 'sample\trole\treplicate_group\treplicate_number\n' > "${post_processing_root}/run_samples.tsv"
printf 'IgG_rep1\tcontrol\tIgG\t1\n' >> "${post_processing_root}/run_samples.tsv"
printf 'H3K27ac_rep1\tsample\tH3K27ac\t1\n' >> "${post_processing_root}/run_samples.tsv"
printf 'H3K27ac_rep2\tsample\tH3K27ac\t2\n' >> "${post_processing_root}/run_samples.tsv"

mkdir -p \
    "${results_dir}/${sample_results_dir}" \
    "${results_dir}/${pooled_results_dir}" \
    "${results_dir}/${idr_results_dir}" \
    "${results_dir}/reports"
cp -a "${control_root}" "${results_dir}/${sample_results_dir}/"
cp -a "${rep1_root}" "${results_dir}/${sample_results_dir}/"
cp -a "${rep2_root}" "${results_dir}/${sample_results_dir}/"
cp -a "${pooled_root}" "${results_dir}/${pooled_results_dir}/"
cp -a "${idr_root}" "${results_dir}/${idr_results_dir}/"
cp -a "${post_processing_root}" "${results_dir}/reports/"

python3 "${repo_dir}/tests/assert_expected_outputs.py" \
    "${results_dir}" "${expected_output_manifest}" nonempty

grep -Fq $'IgG_rep1\tNONE' \
    "${results_dir}/${sample_results_dir}/sample-IgG_rep1/dependency_check.tsv"
grep -Fq $'H3K27ac_rep1\tIgG_rep1' \
    "${results_dir}/${sample_results_dir}/sample-H3K27ac_rep1/dependency_check.tsv"
grep -Fq $'H3K27ac_rep2\tIgG_rep1' \
    "${results_dir}/${sample_results_dir}/sample-H3K27ac_rep2/dependency_check.tsv"
grep -Fq '#control=IgG_rep1' \
    "${results_dir}/${pooled_results_dir}/group-H3K27ac/H3K27ac.pooled.narrowPeak"
grep -Fq '#replicate_1=H3K27ac_rep1' \
    "${results_dir}/${pooled_results_dir}/group-H3K27ac/H3K27ac.pooled.narrowPeak"
grep -Fq '#replicate_2=H3K27ac_rep2' \
    "${results_dir}/${pooled_results_dir}/group-H3K27ac/H3K27ac.pooled.narrowPeak"
grep -Fq '#idr=passed' \
    "${results_dir}/${idr_results_dir}/group-H3K27ac/H3K27ac.idr.narrowPeak"
[[ ! -e "${results_dir}/samples/H3K27ac_rep1/alignment/bam" ]]

printf 'PASS: custom output configuration preserves control dependencies and replicate ordering\n'
