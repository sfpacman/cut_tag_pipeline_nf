#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: get_fragmentLen.sh --bam FILE --output FILE
USAGE
}

bam=''
output=''
while (( $# > 0 )); do
    case "$1" in
        --bam) bam=${2:-}; shift 2 ;;
        --output) output=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; usage; exit 2 ;;
    esac
done

for required in bam output; do
    [[ -n "${!required}" ]] || {
        printf 'Missing required option: %s\n' "${required}" >&2
        usage
        exit 2
    }
done

[[ -s "${bam}" ]] || {
    printf 'BAM input is missing or empty: %s\n' "${bam}" >&2
    exit 1
}
mkdir -p "$(dirname "${output}")"

samtools view -F 0x04 "${bam}" \
    | awk -F '\t' 'function abs(x) { return x < 0 ? -x : x } { print abs($9) }' \
    | sort \
    | uniq -c \
    | awk -v OFS='\t' '{ print $2, $1 / 2 }' \
    > "${output}"
