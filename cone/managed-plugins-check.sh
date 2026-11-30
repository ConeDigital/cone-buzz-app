#!/usr/bin/env bash
# The managed plugin policy is compiled into a built app (cone-buzz-infra
# Slice 67, ADR-519): cone/build.env's BUZZ_BUILD_MANAGED_PLUGINS_URL and
# BUZZ_BUILD_MANAGED_PLUGINS_SIGNER must both be in the binary, or the app
# fetches nothing (no URL) or installs nothing by itself (no signer). Each is
# looked for whole, or else as every 8-byte piece of it: the x86_64 compiler
# may store a short literal as 8-byte immediates (Slice 29 defect 237).
#
#   cone/managed-plugins-check.sh <binary> [build.env]
set -euo pipefail

bin="${1:?usage: managed-plugins-check.sh <binary> [build.env]}"
env_file="${2:-$(dirname "$0")/build.env}"
[[ -f "$bin" ]] || { echo "managed-plugins-check: no binary at $bin" >&2; exit 2; }

value() { grep -E "^$1=" "$env_file" | tail -n 1 | cut -d= -f2-; }
url="$(value BUZZ_BUILD_MANAGED_PLUGINS_URL)"
signer="$(value BUZZ_BUILD_MANAGED_PLUGINS_SIGNER)"
[[ "$url" == https://* ]] || { echo "managed-plugins-check: $env_file sets no https BUZZ_BUILD_MANAGED_PLUGINS_URL" >&2; exit 1; }
[[ "$signer" =~ ^[0-9a-f]{64}$ ]] || { echo "managed-plugins-check: $env_file sets no lowercase 64-hex BUZZ_BUILD_MANAGED_PLUGINS_SIGNER" >&2; exit 1; }

text="$(mktemp)"
trap 'rm -f "$text"' EXIT
LC_ALL=C strings -a "$bin" > "$text"

compiled_in() { # <name> <literal>: whole, or every 8-byte piece and the last 8 bytes
  local name="$1" lit="$2" i missing=()
  if grep -qF -- "$lit" "$text"; then echo "managed-plugins-check: $name compiled in, whole"; return 0; fi
  for ((i = 0; i + 8 <= ${#lit}; i += 8)); do
    grep -qF -- "${lit:i:8}" "$text" || missing+=("${lit:i:8}")
  done
  grep -qF -- "${lit: -8}" "$text" || missing+=("${lit: -8}")
  if ((${#missing[@]} == 0)); then echo "managed-plugins-check: $name compiled in, in 8-byte pieces"; return 0; fi
  echo "managed-plugins-check: $name ($lit) is not in $bin (missing: ${missing[*]})" >&2
  return 1
}

bad=0
compiled_in "the policy URL" "$url" || bad=1
compiled_in "the policy signer" "$signer" || bad=1
exit "$bad"
