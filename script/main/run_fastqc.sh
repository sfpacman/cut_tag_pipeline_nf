#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: run_fastqc.sh --fastq FILE --output-html FILE' >&2
}

fastq=''
output_html=''
while (( $# > 0 )); do
    case "$1" in
        --fastq) fastq=${2:-}; shift 2 ;;
        --output-html) output_html=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

[[ -n "${fastq}" && -n "${output_html}" ]] || { usage; exit 2; }
[[ -s "${fastq}" ]] || { echo "FASTQ not found: ${fastq}" >&2; exit 1; }

mkdir -p "$(dirname "${output_html}")"
tmp_dir=$(mktemp -d "$(dirname "${output_html}")/.fastqc.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT

fastqc --outdir "${tmp_dir}" --format fastq "${fastq}"
mapfile -t html_files < <(find "${tmp_dir}" -maxdepth 1 -type f -name '*_fastqc.html' -print)
(( ${#html_files[@]} == 1 )) || {
    echo "FastQC produced ${#html_files[@]} HTML files for ${fastq}; expected one" >&2
    exit 1
}
mv "${html_files[0]}" "${output_html}"
