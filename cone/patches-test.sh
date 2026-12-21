#!/usr/bin/env bash
# cone/patches.sh's own test: apply and restore leave the tree as HEAD has it,
# and a restore after a refused apply (a rebrand trap's) never costs a
# developer an edit. Runs in a disposable worktree at HEAD, so this checkout
# is never touched.
#
#   bash cone/patches-test.sh        (from anywhere)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

pass=0 fail=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1" >&2; fail=$((fail + 1)); }

ROOT="$PWD"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/cone-patches-test.XXXXXX")"
git worktree add -q --detach "$tmp" HEAD
trap 'cd "$ROOT"; git worktree remove --force "$tmp" >/dev/null 2>&1 || true; rm -rf "$tmp"; git worktree prune' EXIT
cd "$tmp"

clean() { [[ -z "$(git status --porcelain --untracked-files=all)" ]]; }
tracked="" added=""
while read -r p; do
  if git ls-files --error-unmatch -- "$p" >/dev/null 2>&1; then tracked="${tracked:-$p}"; else added="${added:-$p}"; fi
done < <(cone/patches.sh paths)
[[ -n "$tracked" && -n "$added" ]] || { echo "patches-test: needs a patch that changes a tracked file and adds one" >&2; exit 1; }

# 1. A clean round trip.
if cone/patches.sh apply >/dev/null && ! clean && cone/patches.sh restore >/dev/null && clean; then
  ok "apply then restore leaves the tree as HEAD has it"
else bad "apply then restore leaves the tree as HEAD has it"; git checkout -q -- . ; git clean -fdq; fi

# 2. Nothing applied: restore does nothing.
out="$(cone/patches.sh restore)"
if [[ "$out" == "patches restore: nothing applied" ]] && clean; then ok "restore with nothing applied is a no-op"
else bad "restore with nothing applied is a no-op ($out)"; fi

# 3. A developer's edit in a patched file: apply refuses, and the restore a
# trap runs afterwards (as rebrand.sh's do) leaves the edit.
printf '\n// a developer edit\n' >> "$tracked"
if bash -c 'trap "cone/patches.sh restore >/dev/null" EXIT; cone/patches.sh apply' >/dev/null 2>&1; then
  bad "apply refuses a dirty patched file"
else ok "apply refuses a dirty patched file"; fi
if grep -q 'a developer edit' "$tracked"; then ok "the restore after a refused apply keeps the edit in $tracked"
else bad "the restore after a refused apply keeps the edit in $tracked"; fi
git checkout -q -- "$tracked"

# 4. A developer's own file where a patch would add one: the same.
mkdir -p "$(dirname "$added")" && printf 'mine\n' > "$added"
bash -c 'trap "cone/patches.sh restore >/dev/null" EXIT; cone/patches.sh apply' >/dev/null 2>&1 || true
if [[ "$(cat "$added" 2>/dev/null)" == mine ]]; then ok "the restore after a refused apply keeps an untracked $added"
else bad "the restore after a refused apply keeps an untracked $added"; fi
rm -f "$added"

echo "patches-test: $pass passed, $fail failed"
(( fail == 0 ))
