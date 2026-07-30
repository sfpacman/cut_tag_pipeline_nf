#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: run_coltron.sh --enhancer-file FILE --bam FILE --output-dir DIR --name NAME --genome ID' >&2
}

enhancer_file=''; bam=''; output_dir=''; output_name=''; genome=''
while (( $# > 0 )); do
    case "$1" in
        --enhancer-file) enhancer_file=${2:-}; shift 2 ;;
        --bam) bam=${2:-}; shift 2 ;;
        --output-dir) output_dir=${2:-}; shift 2 ;;
        --name) output_name=${2:-}; shift 2 ;;
        --genome) genome=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in enhancer_file bam output_dir output_name genome; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
mkdir -p "${output_dir}"
coltron -e "${enhancer_file}" -b "${bam}" -g "${genome}" -o "${output_dir}" -n "${output_name}"
