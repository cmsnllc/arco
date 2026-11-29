#!/usr/bin/env bash
# Reset the ladybird submodule to the pinned commit, apply patches/ on a local `arco` branch, then copy overlay/ on top.
# Any work on that branch that is not yet in patches/ is lost; run refresh-patches.sh first.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

pinned="$(git ls-tree HEAD ladybird | awk '{print $3}')"
git submodule update --init --depth 1 ladybird
git -C ladybird fetch --depth 1 origin "$pinned" 2>/dev/null || true
# -f drops the overlay's changes to tracked files, which the copy below puts back.
git -C ladybird checkout -q -f -B arco "$pinned"

shopt -s nullglob
patches=("$root"/patches/*.patch)
if ((${#patches[@]})); then
    git -C ladybird -c user.name=arco -c user.email=arco@localhost am -q --3way "${patches[@]}"
fi

# Binary assets (icons) are kept out of the patches and copied over the tree instead. They stay uncommitted, so
# refresh-patches.sh never writes them into a patch.
if [[ -d "$root/overlay" ]]; then
    cp -R "$root/overlay/." "$root/ladybird/"
fi

echo "ladybird: $(git -C ladybird rev-parse --short "$pinned") + ${#patches[@]} patch(es) on branch arco, overlay applied"
