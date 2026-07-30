#!/usr/bin/env bash

# Shared parser for the two-column sample run manifests emitted by run.nf.
# Source this file; do not execute it directly.

manifest_error() {
    printf 'sample manifest error: %s\n' "$*" >&2
    return 1
}

manifest_get() {
    local manifest_file=$1
    local key=$2

    [[ -f "${manifest_file}" ]] || {
        manifest_error "file not found: ${manifest_file}"
        return 1
    }

    awk -F '\t' -v wanted="${key}" '
        $1 == wanted {
            sub(/^[^\t]*\t/, "")
            print
            found = 1
            exit
        }
        END {
            if (!found) {
                exit 1
            }
        }
    ' "${manifest_file}"
}

manifest_require() {
    local manifest_file=$1
    local key=$2
    local value

    value=$(manifest_get "${manifest_file}" "${key}") || {
        manifest_error "missing key '${key}' in ${manifest_file}"
        return 1
    }
    [[ -n "${value}" ]] || {
        manifest_error "key '${key}' is empty in ${manifest_file}"
        return 1
    }
    printf '%s\n' "${value}"
}

safe_relative_path() {
    local output_root=$1
    local relative_path=$2

    [[ -n "${relative_path}" ]] || {
        manifest_error 'relative path is empty'
        return 1
    }
    [[ "${relative_path}" != /* ]] || {
        manifest_error "path must be relative: ${relative_path}"
        return 1
    }
    case "/${relative_path}/" in
        */../*|*/./*)
            manifest_error "path contains a traversal segment: ${relative_path}"
            return 1
            ;;
    esac
    [[ "${relative_path}" != *$'\t'* && "${relative_path}" != *$'\n'* ]] || {
        manifest_error "path contains a tab or newline: ${relative_path}"
        return 1
    }

    printf '%s/%s\n' "${output_root%/}" "${relative_path}"
}

manifest_output_path() {
    local manifest_file=$1
    local output_root=$2
    local key=$3
    local relative_path

    relative_path=$(manifest_require "${manifest_file}" "${key}") || return 1
    safe_relative_path "${output_root}" "${relative_path}"
}

ensure_parent_dir() {
    local output_file=$1
    mkdir -p "$(dirname "${output_file}")"
}

is_true() {
    case "${1,,}" in
        true|yes|y|1) return 0 ;;
        false|no|n|0|'') return 1 ;;
        *)
            printf "Expected a boolean value, received '%s'\n" "$1" >&2
            return 2
            ;;
    esac
}
