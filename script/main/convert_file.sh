#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: convert_file.sh --bam FILE --output-bedgraph FILE --scale-factor-file FILE --chromosome-sizes FILE' >&2
}

bam=''; output_bedgraph=''; scale_factor_file=''; chromosome_sizes=''
while (( $# > 0 )); do
    case "$1" in
        --bam) bam=${2:-}; shift 2 ;;
        --output-bedgraph) output_bedgraph=${2:-}; shift 2 ;;
        --scale-factor-file) scale_factor_file=${2:-}; shift 2 ;;
        --chromosome-sizes) chromosome_sizes=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in bam output_bedgraph scale_factor_file chromosome_sizes; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -s "${bam}" && -s "${scale_factor_file}" && -e "${chromosome_sizes}" ]] || {
    echo 'BED conversion input is missing or empty' >&2
    exit 1
}

scale_factor=$(tr -d '[:space:]' < "${scale_factor_file}")
[[ "${scale_factor}" =~ ^[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$ ]] || {
    echo "Invalid scale factor in ${scale_factor_file}: ${scale_factor}" >&2
    exit 1
}

mkdir -p "$(dirname "${output_bedgraph}")"
tmp_dir=$(mktemp -d "$(dirname "${output_bedgraph}")/.bedgraph.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT

bedpe="${tmp_dir}/fragments.bedpe"
clean_bedpe="${tmp_dir}/fragments.clean.bedpe"
fragments="${tmp_dir}/fragments.bed"

bedtools bamtobed -i "${bam}" -bedpe > "${bedpe}"
awk '$1 == $4 && ($6 - $2) < 1000 { print }' "${bedpe}" > "${clean_bedpe}"
awk 'BEGIN { OFS="\t" } { print $1, $2, $6 }' "${clean_bedpe}" \
    | sort -k1,1 -k2,2n -k3,3n > "${fragments}"
bedtools genomecov -bg -scale "${scale_factor}" -i "${fragments}" -g "${chromosome_sizes}" \
    > "${output_bedgraph}"
