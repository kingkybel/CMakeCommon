#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <defaults-file> <output-file>" >&2
  exit 2
fi

defaults_file=$1
output_file=$2
declare -A versions=()

read_version_file() {
  local file=$1
  local override=${2:-false}
  local key value
  declare -A seen=()

  while IFS='=' read -r key value || [[ -n "$key$value" ]]; do
    [[ -z "$key" || "$key" == \#* ]] && continue

    [[ "$key" =~ ^[A-Z][A-Z0-9_]*_VERSION$ ]] || {
      echo "Unsupported version variable in $file: $key" >&2
      return 1
    }
    if [[ "$key" == GCC_VERSION ]]; then
      [[ "$value" =~ ^[0-9]+$ ]] || { echo "Invalid $key in $file: $value" >&2; return 1; }
    else
      [[ "$value" =~ ^[0-9]+(\.[0-9]+)*$ ]] || {
        echo "Invalid $key in $file: $value" >&2
        return 1
      }
    fi

    if [[ -v "seen[$key]" ]]; then
      echo "Duplicate version variable in $file: $key" >&2
      return 1
    fi
    seen["$key"]=1
    if [[ "$override" == true || ! -v "versions[$key]" ]]; then
      versions["$key"]=$value
    fi
  done < "$file"
}

if [[ ! -f "$defaults_file" ]]; then
  echo "Version defaults file not found: $defaults_file" >&2
  exit 1
fi
read_version_file "$defaults_file"

if [[ -f version.txt ]]; then
  read_version_file version.txt true
fi

for key in GCC_VERSION CMAKE_VERSION; do
  if [[ -z "${versions[$key]:-}" ]]; then
    echo "Missing version variable: $key" >&2
    exit 1
  fi
done

for key in "${!versions[@]}"; do
  printf '%s=%s\n' "$key" "${versions[$key]}" >> "$output_file"
done
