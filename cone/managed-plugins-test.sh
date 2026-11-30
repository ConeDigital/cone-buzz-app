#!/usr/bin/env bash
# The test of cone/managed-plugins-check.sh against made-up binaries: each
# case names what it kills. Run by `just cone-managed-plugins-test` and on
# every pull request.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
check="$here/managed-plugins-check.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

url=https://buzz.cone.digital/desktop/plugins/managed-plugins.json
signer=28076bcfb3b15cf292eed468a8d435b9620bd1f8a2c2d42265c3367c84b90416
printf 'BUZZ_DEFAULT_COMMUNITY_URL=wss://x\nBUZZ_BUILD_MANAGED_PLUGINS_URL=%s\nBUZZ_BUILD_MANAGED_PLUGINS_SIGNER=%s\n' "$url" "$signer" > "$work/build.env"

fail=0
expect() { # <want 0|1> <case> <binary> [env]
  local want="$1" name="$2" bin="$3" env="${4:-$work/build.env}" got=0
  "$check" "$bin" "$env" > "$work/out" 2>&1 || got=1
  if [[ "$got" == "$want" ]]; then echo "ok   $name"; else echo "FAIL $name (exit $got, want $want)"; sed 's/^/     /' "$work/out"; fail=1; fi
}
blob() { # <file> <strings…>: a binary with each string between NUL bytes
  local f="$1"; shift
  { printf '\0\1\2junk\0'; for s in "$@"; do printf '%s\0\3\0' "$s"; done; } > "$f"
}
pieces() { # <literal>: its 8-byte pieces and its last 8 bytes, one per argument
  local lit="$1" i
  for ((i = 0; i + 8 <= ${#lit}; i += 8)); do printf '%s\n' "${lit:i:8}"; done
  printf '%s\n' "${lit: -8}"
}

blob "$work/whole" "$url" "$signer";                       expect 0 "both whole" "$work/whole"
up=(); while IFS= read -r l; do up+=("$l"); done < <(pieces "$url")   # bash 3.2: no mapfile
sp=(); while IFS= read -r l; do sp+=("$l"); done < <(pieces "$signer")
blob "$work/pieces" "${up[@]}" "${sp[@]}";                 expect 0 "both in 8-byte pieces (x86_64)" "$work/pieces"
blob "$work/nourl" "$signer";                              expect 1 "kills: the URL left out of the build" "$work/nourl"
blob "$work/nosigner" "$url";                              expect 1 "kills: the signer left out of the build" "$work/nosigner"
blob "$work/other" "$url" "${signer/2807/2808}";           expect 1 "kills: another signer compiled in" "$work/other"
blob "$work/onepiece" "${up[@]:1}" "$signer";              expect 1 "kills: a piece of the URL missing" "$work/onepiece"
grep -v SIGNER "$work/build.env" > "$work/nosigner.env";   expect 1 "kills: build.env without the signer" "$work/whole" "$work/nosigner.env"
sed 's/=28076/=X8076/' "$work/build.env" > "$work/bad.env"; expect 1 "kills: a signer that is not 64 lowercase hex" "$work/whole" "$work/bad.env"
expect 1 "kills: a missing binary" "$work/absent"

exit "$fail"
