#!/usr/bin/env bash
# Package the built Arco as a signed and notarized dmg.
# Usage: scripts/package-dmg.sh
#
# Needs: a finished build (LADYBIRD_VERSION=<version> scripts/build.sh), a "Developer ID Application" identity in the
# login keychain, and notarytool credentials saved as the keychain profile below.
# Env: ARCO_SIGN_IDENTITY (default: the first Developer ID Application identity), ARCO_NOTARY_PROFILE (default:
#      arco-notary), ARCO_SKIP_NOTARIZE=1 to stop after signing.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
build="$root/ladybird/Build/release"
out="$root/dist"
stage="$out/stage"
notary_profile="${ARCO_NOTARY_PROFILE:-arco-notary}"

identity="${ARCO_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
[[ -n "$identity" ]] || { echo "no Developer ID Application identity in the keychain" >&2; exit 1; }

version="$(sed -n 's/^LADYBIRD_VERSION:STRING=//p' "$build/CMakeCache.txt")"
[[ -n "$version" ]] || { echo "the build has no LADYBIRD_VERSION; build with LADYBIRD_VERSION=<version> scripts/build.sh" >&2; exit 1; }

echo "== install ($version)"
rm -rf "$out"
cmake --install "$build" --prefix "$stage/prefix" --component ladybird_Runtime >/dev/null
app="$stage/prefix/bundle/Arco.app"
entitlements="$stage/prefix/entitlements"

# The install rules copy <prefix>/lib/*.dylib into the bundle before they install Ladybird's own libraries there, so on
# a fresh prefix the bundle gets only the vcpkg libraries. Copy the rest, keeping the version symlinks.
cp -a "$stage/prefix/lib/"*.dylib "$app/Contents/lib/"

is_macho() { file -b "$1" | grep -q 'Mach-O'; }

echo "== drop rpaths that point outside the bundle"
while IFS= read -r -d '' f; do
    is_macho "$f" || continue
    otool -l "$f" | awk '/cmd LC_RPATH/{getline; getline; print $2}' | while read -r rpath; do
        case "$rpath" in
            @*) ;;
            *) install_name_tool -delete_rpath "$rpath" "$f" 2>/dev/null || true ;;
        esac
    done
done < <(find "$app/Contents" -type f -print0)

sign() { codesign --force --timestamp --options runtime --sign "$identity" "$@"; }

echo "== sign libraries and plugins"
while IFS= read -r -d '' f; do
    is_macho "$f" && sign "$f"
done < <(find "$app/Contents/lib" "$app/Contents/PlugIns" "$app/Contents/Frameworks" -type f -print0 2>/dev/null)

echo "== sign helpers"
for f in "$app/Contents/MacOS"/*; do
    name="$(basename "$f")"
    [[ "$name" == ladybird ]] && continue
    is_macho "$f" || continue
    if [[ -f "$entitlements/$name.release.entitlements" ]]; then
        sign --entitlements "$entitlements/$name.release.entitlements" "$f"
    else
        sign "$f"
    fi
done

echo "== sign the app"
sign --entitlements "$entitlements/ladybird.release.entitlements" "$app"
codesign --verify --deep --strict --verbose=2 "$app"

echo "== make the dmg"
# `hdiutil create -srcfolder` fails with "resource busy" on recent macOS, and `hdiutil makehybrid` turns the
# com.apple.provenance attribute every file carries into detritus that breaks the signature. So: a blank image,
# mounted, filled with ditto (which keeps the signature intact), then compressed.
dmg="$out/Arco-$version.dmg"
rw="$stage/rw.dmg"
size_mb=$(( $(du -sm "$app" | cut -f1) + 64 ))
hdiutil create -quiet -size "${size_mb}m" -fs HFS+ -volname Arco -type UDIF "$rw"
attach="$(hdiutil attach -nobrowse "$rw" | tail -1)"
device="$(echo "$attach" | awk '{print $1}' | sed 's/s[0-9]*$//')"
mount="$(echo "$attach" | awk -F'\t' '{print $NF}')"
ditto "$app" "$mount/Arco.app"
ln -s /Applications "$mount/Applications"
if [[ -f "$build/LICENSES.txt" ]]; then
    cp "$build/LICENSES.txt" "$mount/Third-Party Licenses.txt"
fi
codesign --verify --deep --strict "$mount/Arco.app"
# `hdiutil detach` is unreliable here; diskutil ejects the whole image device.
/usr/sbin/diskutil eject "$device" >/dev/null || { sleep 3; /usr/sbin/diskutil eject force "$device" >/dev/null; }
hdiutil convert -quiet "$rw" -format UDZO -o "$dmg"
rm -f "$rw"
sign "$dmg"

if [[ "${ARCO_SKIP_NOTARIZE:-}" == 1 ]]; then
    echo "signed, not notarized: $dmg"
    exit 0
fi

echo "== notarize"
if ! xcrun notarytool submit "$dmg" --keychain-profile "$notary_profile" --wait --output-format json > "$out/notarize.json"; then
    cat "$out/notarize.json" >&2
    exit 1
fi
cat "$out/notarize.json"
status="$(sed -n 's/.*"status" *: *"\([^"]*\)".*/\1/p' "$out/notarize.json")"
if [[ "$status" != Accepted ]]; then
    id="$(sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p' "$out/notarize.json")"
    xcrun notarytool log "$id" --keychain-profile "$notary_profile" >&2 || true
    exit 1
fi

echo "== staple"
xcrun stapler staple "$dmg"
/usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
echo "done: $dmg"
