#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo 'Usage: run_rose2.sh --bam FILE --peak FILE --output-dir DIR --genome ID' >&2
}

bam=''; peak=''; output_dir=''; genome=''
while (( $# > 0 )); do
    case "$1" in
        --bam) bam=${2:-}; shift 2 ;;
        --peak) peak=${2:-}; shift 2 ;;
        --output-dir) output_dir=${2:-}; shift 2 ;;
        --genome) genome=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in bam peak output_dir genome; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -s "${bam}" && -s "${peak}" ]] || { echo 'ROSE2 input is missing or empty' >&2; exit 1; }

rose_main=${ROSE2_MAIN:-}
rose_mapper=${ROSE2_GENE_MAPPER:-}
if [[ -z "${rose_main}" ]]; then
    rose_main=$(command -v ROSE_main.py || true)
fi
if [[ -z "${rose_mapper}" ]]; then
    rose_mapper=$(command -v ROSE_geneMapper.py || true)
fi
[[ -n "${rose_main}" ]] || {
    echo 'ROSE_main.py was not found; set ROSE2_MAIN or add it to PATH' >&2
    exit 1
}

mkdir -p "${output_dir}"
gff="${output_dir}/$(basename "${peak}").gff"
awk -v OFS='\t' '{print $1,$6,"SEACR_Peak",$2,$3,$4,".",$6}' "${peak}" > "${gff}"
sed -i '/^chr[[:alnum:]]\+_[^[:space:]]\+[[:space:]]/d;s/:/_/g;s/-/_/g;/^chrM/d' "${gff}"

python "${rose_main}" -g "${genome}" -i "${gff}" -r "${bam}" -o "${output_dir}" -s 12500 -t 2500

if [[ -n "${rose_mapper}" ]]; then
    mapfile -t rank_tables < <(find "${output_dir}" -maxdepth 1 -type f -name '*_AllStitched.table.txt' -print | sort)
    for rank_table in "${rank_tables[@]}"; do
        python "${rose_mapper}" -g "${genome}" -i "${rank_table}"
    done
fi
