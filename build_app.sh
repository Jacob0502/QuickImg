#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="简图"
EXEC_NAME="QuickImg"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building $EXEC_NAME (release)..."
CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/quickimg-modcache}" \
SWIFTPM_MODULECACHE_OVERRIDE="${SWIFTPM_MODULECACHE_OVERRIDE:-/tmp/quickimg-modcache}" \
swift build --disable-sandbox -c release --package-path "$ROOT_DIR" --scratch-path "$ROOT_DIR/.build"

BINARY_PATH="$ROOT_DIR/.build/release/$EXEC_NAME"
if [[ ! -f "$BINARY_PATH" ]]; then
    echo "Error: release binary not found at $BINARY_PATH" >&2
    exit 1
fi

echo "==> Packaging $BUNDLE_DIR..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "$MACOS_DIR/$EXEC_NAME"
chmod +x "$MACOS_DIR/$EXEC_NAME"

# Generate clean macOS AppIcon.icns directly in pure Swift (works in any environment)
ICON_SRC="$ROOT_DIR/.build/icon_gen.swift"
ICON_BIN="$ROOT_DIR/.build/icon_gen"
rm -rf "$ICON_SRC" "$ICON_BIN"

cat > "$ICON_SRC" <<'SWIFT'
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments[1]
let entries: [(String, Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
var body = Data()

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

for (fourCC, px) in entries {
    let f = CGFloat(px)
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { continue }

    let inset = f * 0.08
    let rect = CGRect(x: inset, y: inset, width: f - inset * 2, height: f - inset * 2)
    let corner = f * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(srgbRed: 0.16, green: 0.45, blue: 0.98, alpha: 1),
        CGColor(srgbRed: 0.34, green: 0.27, blue: 0.92, alpha: 1)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: f), end: CGPoint(x: f, y: 0), options: [])
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
    ctx.setLineWidth(max(f * 0.055, 1.5))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let box = CGRect(x: f * 0.28, y: f * 0.28, width: f * 0.44, height: f * 0.44)
    ctx.stroke(box)

    let strokePath = CGMutablePath()
    strokePath.move(to: CGPoint(x: f * 0.33, y: f * 0.38))
    strokePath.addCurve(
        to: CGPoint(x: f * 0.69, y: f * 0.64),
        control1: CGPoint(x: f * 0.45, y: f * 0.66),
        control2: CGPoint(x: f * 0.56, y: f * 0.36)
    )
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.84, blue: 0.28, alpha: 1.0))
    ctx.setLineWidth(max(f * 0.068, 1.8))
    ctx.addPath(strokePath)
    ctx.strokePath()
    ctx.restoreGState()

    let pngData = NSMutableData()
    if let cgImg = ctx.makeImage(),
       let dest = CGImageDestinationCreateWithData(pngData, UTType.png.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, cgImg, nil)
        if CGImageDestinationFinalize(dest) {
            body.append(contentsOf: fourCC.utf8)
            appendUInt32BE(&body, UInt32(8 + pngData.length))
            body.append(pngData as Data)
        }
    }
}

var icns = Data()
icns.append(contentsOf: "icns".utf8)
appendUInt32BE(&icns, UInt32(8 + body.count))
icns.append(body)
try icns.write(to: URL(fileURLWithPath: outPath))
SWIFT

if swiftc -module-cache-path "${CLANG_MODULE_CACHE_PATH:-/tmp/quickimg-modcache}" "$ICON_SRC" -o "$ICON_BIN" \
   && "$ICON_BIN" "$RESOURCES_DIR/AppIcon.icns"; then
    ICON_PLIST_ENTRY="<key>CFBundleIconFile</key><string>AppIcon</string>"
else
    ICON_PLIST_ENTRY=""
fi
rm -rf "$ICON_SRC" "$ICON_BIN"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXEC_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.quickimg.editor</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    ${ICON_PLIST_ENTRY}
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Image</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.image</string>
                <string>public.png</string>
                <string>public.jpeg</string>
                <string>public.tiff</string>
                <string>public.heic</string>
                <string>org.webmproject.webp</string>
                <string>public.folder</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$BUNDLE_DIR" >/dev/null 2>&1 || true

echo "==> Done! App bundle created at:"
echo "    $BUNDLE_DIR"
echo "Run with: open \"$BUNDLE_DIR\""
