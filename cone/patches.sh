#!/usr/bin/env bash
# Cone's carried patches: app changes Cone needs that upstream does not have
# (cone/README.md, "Carried patches"). Each cone/patches/<name>.patch is a diff
# against the pinned upstream tree, applied to the working copy right before
# a build and taken back after it, the way the in-app rebrand is, so the
# tracked tree outside cone/ stays upstream's and cone-shallow-check holds.
# cone/rebrand.sh apply applies them first and cone/rebrand.sh restore takes
# them back last, so every build, check and measure that rebrands is patched.
#
#   cone/patches.sh apply     every patch, in name order; refuses a dirty path
#                             or a patch that no longer applies, and then
#                             takes back what it applied
#   cone/patches.sh restore   after an apply that succeeded (its marker under
#                             .git/), every path a patch touches back to HEAD
#                             and a file a patch adds removed; otherwise
#                             nothing, so a refused apply never costs an edit
#   cone/patches.sh paths     the paths the patches touch
#   cone/patches.sh check     on a clean tree: apply, restore
#   cone/patches.sh test      on a clean tree: apply, run each patch's
#                             cone/patches/<name>.test.sh, restore
#
# Run from anywhere; `test` needs hermit active (cargo, pnpm) and
# `pnpm install` done. Every failure names a patch or a path.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
DIR=cone/patches

die() { echo "patches: $*" >&2; exit 1; }

# Written by apply once every patch applied, removed by restore: restore acts
# only on a tree apply changed (a trap after a refused apply must not check
# out a developer's edits).
MARKER="$(git rev-parse --git-path cone-patches-applied)"

list() { # the patches, in name order
  local p
  for p in "$DIR"/*.patch; do [[ -f "$p" ]] && printf '%s\n' "$p"; done | LC_ALL=C sort
}

touched() { # <patch>: every path it changes or adds
  git apply --numstat "$1" | cut -f3-
}

added() { # <patch>: the paths it adds
  git apply --summary "$1" | sed -n 's/^ create mode [0-7]* //p'
}

cmd_paths() {
  local p
  while read -r p; do touched "$p"; done < <(list) | LC_ALL=C sort -u
}

refuse_dirty() {
  local dirty paths
  paths="$(cmd_paths)"
  [[ -n "$paths" ]] || return 0
  dirty="$(printf '%s\n' "$paths" | while read -r p; do git status --porcelain --untracked-files=all -- "$p"; done | sed '/^$/d')"
  [[ -z "$dirty" ]] || die "a path a patch touches is not as HEAD has it; commit, stash or run cone/patches.sh restore first:"$'\n'"$dirty"
}

cmd_apply() {
  refuse_dirty
  local p why n=0
  while read -r p; do
    if ! why="$(git apply --whitespace=nowarn "$p" 2>&1)"; then
      put_back
      die "$p no longer applies to this tree (an upstream change touched its lines): carry it forward and regenerate it (cone/README.md, \"Carried patches\")"$'\n'"$why"
    fi
    n=$((n + 1))
  done < <(list)
  : > "$MARKER"
  echo "patches apply: $n applied"
}

cmd_restore() {
  if [[ ! -e "$MARKER" ]]; then
    echo "patches restore: nothing applied"
    return 0
  fi
  put_back
  rm -f "$MARKER"
  echo "patches restore: ok"
}

put_back() { # every touched path to HEAD, every added file removed
  local p rel tracked=()
  while read -r p; do
    while read -r rel; do rm -f -- "$rel"; done < <(added "$p")
  done < <(list)
  while read -r rel; do
    git ls-files --error-unmatch -- "$rel" >/dev/null 2>&1 && tracked+=("$rel")
  done < <(cmd_paths)
  if (( ${#tracked[@]} )); then git checkout --quiet -- "${tracked[@]}"; fi
}

cmd_check() {
  refuse_dirty
  trap 'cmd_restore >/dev/null' EXIT
  cmd_apply
  echo "patches check: ok"
}

cmd_test() {
  refuse_dirty
  trap 'cmd_restore >/dev/null' EXIT
  cmd_apply
  local p test
  while read -r p; do
    test="${p%.patch}.test.sh"
    [[ -f "$test" ]] || die "$p has no $test: every carried patch carries its tests"
    echo "patches test: $test"
    bash "$test"
  done < <(list)
  echo "patches test: ok"
}

case "${1:-}" in
  apply) cmd_apply ;;
  restore) cmd_restore ;;
  paths) cmd_paths ;;
  check) cmd_check ;;
  test) cmd_test ;;
  *) die "usage: cone/patches.sh apply|restore|paths|check|test" ;;
esac
