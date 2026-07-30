#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<'USAGE'
Usage: run_homer.sh --sample-bam FILE --control-bam FILE --output-peak FILE
USAGE
}

sample_bam=''; control_bam=''; output_peak=''
while (( $# > 0 )); do
    case "$1" in
        --sample-bam) sample_bam=${2:-}; shift 2 ;;
        --control-bam) control_bam=${2:-}; shift 2 ;;
        --output-peak) output_peak=${2:-}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

for required in sample_bam control_bam output_peak; do
    [[ -n "${!required}" ]] || { echo "Missing ${required}" >&2; usage; exit 2; }
done
[[ -s "${sample_bam}" && -s "${control_bam}" ]] || {
    echo 'HOMER sample or control BAM is missing' >&2
    exit 1
}

mkdir -p "$(dirname "${output_peak}")"
tmp_dir=$(mktemp -d "$(dirname "${output_peak}")/.homer.XXXXXX")
trap 'rm -rf "${tmp_dir}"' EXIT
sample_tag_dir="${tmp_dir}/sample_tag"
control_tag_dir="${tmp_dir}/control_tag"
peak_txt="${tmp_dir}/peak.txt"
peak_bed="${tmp_dir}/peak.bed"

makeTagDirectory "${sample_tag_dir}" "${sample_bam}"
makeTagDirectory "${control_tag_dir}" "${control_bam}"
findPeaks "${sample_tag_dir}" -style factor -i "${control_tag_dir}" > "${peak_txt}"
pos2bed.pl "${peak_txt}" > "${peak_bed}"

awk -F '\t' 'BEGIN { OFS="\t" }
    NR == FNR && /^[^#]/ {
        extension = $0
        sub("^.+?\\t\\+", "", extension)
        annotations[$1] = extension
        next
    }
    { print $0, annotations[$4] }
' "${peak_txt}" "${peak_bed}" \
    | sed 's/ \+//g' > "${output_peak}"

[[ -s "${output_peak}" ]] || {
    echo "HOMER did not create a peak file: ${output_peak}" >&2
    exit 1
}
