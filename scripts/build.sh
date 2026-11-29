#!/usr/bin/env bash
# Build the patched Ladybird on macOS with nix, without installing anything system-wide.
# Usage: scripts/build.sh [ladybird.py subcommand, default: build]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out() { nix build --no-link --print-out-paths "$1" | head -1; }

# vcpkg's autotools ports need these m4 macros; nix shell does not set ACLOCAL_PATH.
export ACLOCAL_PATH="$(out 'nixpkgs#autoconf-archive')/share/aclocal:$(out 'nixpkgs#libtool^out')/share/aclocal:$(out 'nixpkgs#pkg-config-unwrapped^out')/share/aclocal:$(out 'nixpkgs#gettext^out')/share/aclocal"

# python.org Python lacks a CA bundle.
export SSL_CERT_FILE=/etc/ssl/cert.pem

# Only libtoolize from GNU libtool: GNU `libtool` must not shadow /usr/bin/libtool (skia uses `libtool -static`).
ltbin="$(mktemp -d)"
trap 'rm -rf "$ltbin"' EXIT
ln -s "$(out 'nixpkgs#libtool^out')/bin/libtoolize" "$ltbin/libtoolize"

# Rust must match ladybird/rust-toolchain.toml. CMakeCache records the toolchain's store path, so keep it alive with a
# GC root.
rust_version="$(sed -n 's/^channel = "\(.*\)"/\1/p' "$root/ladybird/rust-toolchain.toml")"
rust="$root/.gcroots/rust-$rust_version"
mkdir -p "$root/.gcroots"
nix build --out-link "$rust" "github:oxalica/rust-overlay#rust_${rust_version//./_}"

cd "$root/ladybird"
nix shell \
  nixpkgs#ninja nixpkgs#ccache nixpkgs#nasm nixpkgs#autoconf nixpkgs#autoconf-archive \
  nixpkgs#automake nixpkgs#pkg-config nixpkgs#gnumake nixpkgs#gettext \
  --command sh -c "export PATH=\"$(readlink -f "$rust")/bin:\$PATH:$ltbin\"; ./Meta/ladybird.py ${1:-build}"
