#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_trimmomatic.sh --fastq1 FILE --fastq2 FILE \
  --r1-paired FILE --r1-unpaired FILE --r2-paired FILE --r2-unpaired FILE \
  --adapter-fasta FILE [--threads N]
USAGE
}

fastq1=''; fastq2=''; r1_paired=''; r1_unpaired=''; r2_paired=''; r2_unpaired=''
adapter_fasta=''; threads=1
while (( $# > 0 )); do
    case "$1" in
        --fastq1) fastq1=${2:-}; shift 2 ;;
        --fastq2) fastq2=${2:-}; shift 2 ;;
        --r1-paired) r1_paired=${2:-}; shift 2 ;;
        --r1-unpaired) r1_unpaired=${2:-}; shift 2 ;;
        --r2-paired) r2_paired=${2:-}; shift 2 ;;
        --r2-unpaired) r2_unpaired=${2:-}; shift 2 ;;
        --adapter-fasta) adapter_fasta=${2:-}; shift 2 ;;
        --threads) threads=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in fastq1 fastq2 r1_paired r1_unpaired r2_paired r2_unpaired adapter_fasta; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ "${threads}" =~ ^[1-9][0-9]*$ ]] || { echo 'threads must be a positive integer' >&2; exit 2; }
[[ -s "${fastq1}" && -s "${fastq2}" && -s "${adapter_fasta}" ]] || {
    echo 'Trimmomatic input is missing or empty' >&2
    exit 1
}

for output in "${r1_paired}" "${r1_unpaired}" "${r2_paired}" "${r2_unpaired}"; do
    mkdir -p "$(dirname "${output}")"
done

trimmomatic PE -threads "${threads}" \
    "${fastq1}" "${fastq2}" \
    "${r1_paired}" "${r1_unpaired}" \
    "${r2_paired}" "${r2_unpaired}" \
    "ILLUMINACLIP:${adapter_fasta}:4:30:10" MINLEN:30

[[ -s "${r1_paired}" && -s "${r2_paired}" ]] || {
    echo 'Trimmomatic did not create both paired outputs' >&2
    exit 1
}
