#!/usr/bin/env bash
# Write the commits on the submodule's `arco` branch back to patches/, one file per commit.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

pinned="$(git ls-tree HEAD ladybird | awk '{print $3}')"
rm -f patches/*.patch
git -C ladybird format-patch -q --no-signature --zero-commit "$pinned"..arco -o "$root/patches"
ls patches
