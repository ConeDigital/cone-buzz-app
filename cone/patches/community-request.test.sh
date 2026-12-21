#!/usr/bin/env bash
# The tests community-request.patch carries, run on the patched tree by
# `cone/patches.sh test` (from the repository root, hermit active, `pnpm
# install` done). Targeted, not the workspace suite: the plugin manager's
# grant and update-review tests, the app crate's command, signing and
# permission tests, and the renderer's host and access-review tests.
set -euo pipefail

# The app crate embeds ../dist at compile time; a test build needs only that
# it exists (dist/ is ignored).
[[ -f dist/index.html ]] || { mkdir -p dist && printf '<!doctype html>\n' > dist/index.html; }

cargo test --locked -p buzzodz-plugins --lib -- community
cargo test --locked -p Buzz --lib -- \
  host_request::community \
  every_registered_command_is_listed_and_allowed \
  native_command_permissions_isolate_webviews
pnpm exec vitest run src/features/host/service.test.ts src/app/PluginAccessReview.test.tsx \
  src/bundled/community-marketplace/community.test.tsx
