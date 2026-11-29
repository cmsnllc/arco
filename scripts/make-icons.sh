#!/usr/bin/env bash
# Regenerate the macOS app icons in overlay/ from assets/icon-source.png.
# Usage: scripts/make-icons.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
src="$root/assets/icon-source.png"
icons="$root/overlay/UI/Icons/macos"

# The arch sits around (1003, 972) in the 2000x2000 artwork. A 1400px square around it zooms in by about 1.43.
crop=1400
center_x=1003
center_y=972

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

sips -c "$crop" "$crop" --cropOffset $((center_y - crop / 2)) $((center_x - crop / 2)) "$src" --out "$tmp/crop.png" >/dev/null

# macOS 26 and later: the Icon Composer icon takes the full-bleed artwork, and the system cuts the rounded square.
mkdir -p "$icons/AppIcon.icon/Assets"
sips -z 1024 1024 "$tmp/crop.png" --out "$icons/AppIcon.icon/Assets/arco.png" >/dev/null

# Earlier releases show the .icns as is, so bake in Apple's icon grid: an 824pt rounded square, corner radius about
# 185pt, centred in 1024pt.
cat > "$tmp/mask.swift" <<'EOF'
import AppKit
let source = NSImage(contentsOfFile: CommandLine.arguments[1])!
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185).addClip()
source.draw(in: body, from: .zero, operation: .copy, fraction: 1)
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
EOF
swift "$tmp/mask.swift" "$tmp/crop.png" "$tmp/masked.png"

mkdir -p "$icons/app_icon.iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$tmp/masked.png" --out "$icons/app_icon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$tmp/masked.png" --out "$icons/app_icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
echo "icons written to $icons"
