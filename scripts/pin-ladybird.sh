#!/usr/bin/env bash
# Pin the ladybird submodule to an upstream commit and stage the new gitlink.
# Usage: scripts/pin-ladybird.sh <commit sha>
# `git add ladybird` does not work for this, since the submodule is `ignore = all`.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

sha="${1:?usage: scripts/pin-ladybird.sh <commit sha>}"
git -C ladybird fetch --depth 1 origin "$sha"
sha="$(git -C ladybird rev-parse FETCH_HEAD)"
git update-index --cacheinfo 160000,"$sha",ladybird
echo "ladybird pinned to $sha (staged); run scripts/apply-patches.sh after committing"
