#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fixture_dir="${repo_dir}/tests/fixtures/actual/script"
common_dir="${repo_dir}/script/common"
data_dir="${repo_dir}/tests/data/fastq"
ref_dir="${repo_dir}/debug/stub/ref"
manifest="${repo_dir}/tests/expected/actual_outputs.txt"

samples_publish='artifacts/sample_runs'
pooled_publish='artifacts/pooled_runs'
idr_publish='artifacts/idr_runs'
post_root='reports/postprocess'
sample_cache='staged_samples'
final_name='deliverables'
contract_name='contract.tsv'

tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/cut-tag-stage3-fixture-smoke.XXXXXX")
cleanup() {
    if [[ "${KEEP_TEST_OUTPUTS:-false}" == true ]]; then
        printf 'Retained fixture smoke-test directory: %s\n' "${tmp_dir}" >&2
    else
        rm -rf "${tmp_dir}"
    fi
}
trap cleanup EXIT

write_contract() {
    local output=$1 sample=$2 role=$3 group=$4 replicate=$5
    python3 "${repo_dir}/tests/write_fixture_contract.py" \
        --output "${output}" \
        --sample "${sample}" \
        --role "${role}" \
        --group "${group}" \
        --replicate "${replicate}" \
        --peak-caller macs2 \
        --ref-dir "${ref_dir}"
}

run_sample() {
    local task_dir=$1 sample=$2 role=$3 group=$4 replicate=$5 fastq_1=$6 fastq_2=$7
    local control_bedgraph=${8:-} control_bam=${9:-}
    local sample_root="${task_dir}/sample-${sample}"
    local contract="${sample_root}/${contract_name}"

    mkdir -p "${sample_root}"
    write_contract "${contract}" "${sample}" "${role}" "${group}" "${replicate}"
    bash "${fixture_dir}/main/run_cut_tag.sh" \
        --fastq1 "${fastq_1}" \
        --fastq2 "${fastq_2}" \
        --output-root "${sample_root}" \
        --sample "${sample}" \
        --script-dir "${fixture_dir}/main" \
        --common-dir "${common_dir}" \
        --contract "${contract}" \
        --skip-trimmed false \
        --run-rose2 false \
        --spikein false \
        --peak-caller macs2 \
        --control-bedgraph "${control_bedgraph}" \
        --control-bam "${control_bam}" \
        --is-tf false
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
control_bam="${control_root}/mapping/bam/IgG_rep1.testref.bt2.q7.proper.bam"
control_bedgraph="${control_root}/tracks/bedgraph/IgG_rep1.testref.bt2.normalized.bedgraph"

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
rep1_bam="${rep1_root}/mapping/bam/H3K27ac_rep1.testref.bt2.q7.proper.bam"
rep2_bam="${rep2_root}/mapping/bam/H3K27ac_rep2.testref.bt2.q7.proper.bam"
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

postprocess_root="${post_task}/${post_root}"
sample_results="${postprocess_root}/${sample_cache}"
final_results="${postprocess_root}/${final_name}"
mkdir -p "${sample_results}"
cp -a "${control_root}" "${sample_results}/"
cp -a "${rep1_root}" "${sample_results}/"
cp -a "${rep2_root}" "${sample_results}/"

bash "${fixture_dir}/post_processing/run_QC.sh" \
    --qc-script-dir "${fixture_dir}/post_processing/QC" \
    --common-dir "${common_dir}" \
    --root-result-dir "${sample_results}" \
    --contract-name "${contract_name}"

bash "${fixture_dir}/post_processing/symlink_final_result.sh" \
    --common-dir "${common_dir}" \
    --root-result-dir "${sample_results}" \
    --final-result-dir "${final_results}" \
    --contract-name "${contract_name}" \
    --bam-dir "${final_results}/files/bam" \
    --cpm-dir "${final_results}/files/cpm" \
    --macs2-peak-dir "${final_results}/files/peaks/macs2" \
    --seacr-peak-dir "${final_results}/files/peaks/seacr" \
    --aligner-qc-dir "${final_results}/quality/alignment" \
    --duplicate-qc-dir "${final_results}/quality/duplicates" \
    --fastqc-dir "${final_results}/quality/fastqc" \
    --fragment-length-dir "${final_results}/quality/fragments" \
    --qc-summary "${final_results}/combined_qc.csv" \
    --frip-summary "${final_results}/combined_frip.txt"

printf 'sample\trole\tgroup\treplicate\n' > "${postprocess_root}/run_samples.tsv"
printf 'IgG_rep1\tcontrol\tIgG\t1\n' >> "${postprocess_root}/run_samples.tsv"
printf 'H3K27ac_rep1\tsample\tH3K27ac\t1\n' >> "${postprocess_root}/run_samples.tsv"
printf 'H3K27ac_rep2\tsample\tH3K27ac\t2\n' >> "${postprocess_root}/run_samples.tsv"

mkdir -p \
    "${results_dir}/${samples_publish}" \
    "${results_dir}/${pooled_publish}" \
    "${results_dir}/${idr_publish}" \
    "${results_dir}/reports"
cp -a "${control_root}" "${results_dir}/${samples_publish}/"
cp -a "${rep1_root}" "${results_dir}/${samples_publish}/"
cp -a "${rep2_root}" "${results_dir}/${samples_publish}/"
cp -a "${pooled_root}" "${results_dir}/${pooled_publish}/"
cp -a "${idr_root}" "${results_dir}/${idr_publish}/"
cp -a "${postprocess_root}" "${results_dir}/reports/"

python3 "${repo_dir}/tests/assert_manifest.py" "${results_dir}" "${manifest}" nonempty

grep -Fq $'IgG_rep1\tNONE' \
    "${results_dir}/${samples_publish}/sample-IgG_rep1/dependency_check.tsv"
grep -Fq $'H3K27ac_rep1\tIgG_rep1' \
    "${results_dir}/${samples_publish}/sample-H3K27ac_rep1/dependency_check.tsv"
grep -Fq $'H3K27ac_rep2\tIgG_rep1' \
    "${results_dir}/${samples_publish}/sample-H3K27ac_rep2/dependency_check.tsv"
grep -Fq '#control=IgG_rep1' \
    "${results_dir}/${pooled_publish}/group-H3K27ac/H3K27ac.pooled.narrowPeak"
grep -Fq '#replicate_1=H3K27ac_rep1' \
    "${results_dir}/${pooled_publish}/group-H3K27ac/H3K27ac.pooled.narrowPeak"
grep -Fq '#replicate_2=H3K27ac_rep2' \
    "${results_dir}/${pooled_publish}/group-H3K27ac/H3K27ac.pooled.narrowPeak"
grep -Fq '#idr=passed' \
    "${results_dir}/${idr_publish}/group-H3K27ac/H3K27ac.idr.narrowPeak"
[[ ! -e "${results_dir}/samples/H3K27ac_rep1/alignment/bam" ]]

printf 'PASS: custom output contracts preserve control dependencies and replicate ordering\n'
