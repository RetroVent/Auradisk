#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_VERSION="${APP_VERSION:-1.0.0}"
ARCHS="${ARCHS:-arm64 x86_64}"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/AuraDisk.app"
INSTALL_BUNDLE="$HOME/Applications/AuraDisk.app"
RELEASE_DIR="$BUILD_DIR/release"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
ICON_GENERATOR="$BUILD_DIR/generate_icon.swift"

PACKAGE_RELEASE=false
INSTALL_LOCAL=true

for arg in "$@"; do
    case "$arg" in
        --package) PACKAGE_RELEASE=true ;;
        --no-install) INSTALL_LOCAL=false ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--package] [--no-install]" >&2
            exit 1
            ;;
    esac
done

resolve_sdk_path() {
    if [[ -n "${SDK_PATH:-}" ]]; then
        echo "$SDK_PATH"
        return
    fi

    local default_sdk resolved_default dev_dir clt_sdks candidate
    default_sdk="$(xcrun --show-sdk-path 2>/dev/null || true)"
    resolved_default="$default_sdk"
    if [[ -n "$default_sdk" && -d "$default_sdk" ]]; then
        resolved_default="$(cd -P "$default_sdk" 2>/dev/null && pwd || echo "$default_sdk")"
    fi
    dev_dir="$(xcode-select -p 2>/dev/null || true)"

    # CommandLineTools macOS 27+ SDK requires Xcode's SwiftUIMacros plugin; prefer 26.x/15.x/14.x SDK when CLT-only.
    if [[ "$dev_dir" == "/Library/Developer/CommandLineTools" && "$resolved_default" == *MacOSX27* ]]; then
        clt_sdks="/Library/Developer/CommandLineTools/SDKs"
        for candidate in "$clt_sdks"/MacOSX26*.sdk "$clt_sdks"/MacOSX15*.sdk "$clt_sdks"/MacOSX14*.sdk; do
            if [[ -d "$candidate" ]]; then
                echo "$candidate"
                return
            fi
        done
    fi

    echo "$default_sdk"
}

RESOLVED_SDK="$(resolve_sdk_path)"
SDK_FLAGS=()
if [[ -n "$RESOLVED_SDK" ]]; then
    SDK_FLAGS=(--sdk "$RESOLVED_SDK")
fi

ARCH_FLAGS=()
for arch in $ARCHS; do
    ARCH_FLAGS+=(--arch "$arch")
done

mkdir -p "$BUILD_DIR"

echo "==> Building AuraDisk v${APP_VERSION} (${ARCHS})..."
[[ -n "$RESOLVED_SDK" ]] && echo "    Using SDK: $RESOLVED_SDK"
cd "$PROJECT_DIR"
swift build -c release "${SDK_FLAGS[@]}" "${ARCH_FLAGS[@]}"

BIN_PATH="$(swift build -c release "${SDK_FLAGS[@]}" "${ARCH_FLAGS[@]}" --show-bin-path)/AuraDisk"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "Error: Release binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Generating custom AuraDisk vector app icon..."
cat > "$ICON_GENERATOR" << 'SWIFT'
import AppKit
import CoreGraphics
import Foundation

let outDir = CommandLine.arguments[1]
let fm = FileManager.default
try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func renderIcon(size: Int, to path: String) throws {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let rect = CGRect(x: 0, y: 0, width: s, height: s)
    let pad = s * 0.08
    let bgRect = rect.insetBy(dx: pad, dy: pad)
    let corner = s * 0.21
    let bgPath = CGPath(roundedRect: bgRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Deep obsidian-slate gradient background
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let bgColors = [
        CGColor(red: 0.09, green: 0.11, blue: 0.16, alpha: 1.0),
        CGColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1.0)
    ] as CFArray
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    }
    ctx.restoreGState()

    // Subtle rim border
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()
    ctx.restoreGState()

    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    let segments: [(start: CGFloat, end: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat)] = [
        (0.05, 1.85, 0.24, 0.58, 0.98),  // Sapphire
        (1.92, 3.25, 0.95, 0.32, 0.52),  // Coral Rose
        (3.32, 4.45, 0.98, 0.62, 0.18),  // Amber
        (4.52, 5.45, 0.20, 0.80, 0.64),  // Emerald
        (5.52, 6.23, 0.62, 0.44, 0.96)   // Iris Violet
    ]

    let outerR = s * 0.34
    let midR = s * 0.22
    let innerR = s * 0.12

    for seg in segments {
        let p1 = CGMutablePath()
        p1.addArc(center: center, radius: outerR, startAngle: seg.start, endAngle: seg.end, clockwise: false)
        p1.addArc(center: center, radius: midR + s * 0.01, startAngle: seg.end, endAngle: seg.start, clockwise: true)
        p1.closeSubpath()
        ctx.setFillColor(CGColor(red: seg.r, green: seg.g, blue: seg.b, alpha: 0.72))
        ctx.addPath(p1)
        ctx.fillPath()

        let p2 = CGMutablePath()
        p2.addArc(center: center, radius: midR, startAngle: seg.start, endAngle: seg.end, clockwise: false)
        p2.addArc(center: center, radius: innerR, startAngle: seg.end, endAngle: seg.start, clockwise: true)
        p2.closeSubpath()
        ctx.setFillColor(CGColor(red: min(1, seg.r + 0.08), green: min(1, seg.g + 0.08), blue: min(1, seg.b + 0.08), alpha: 0.96))
        ctx.addPath(p2)
        ctx.fillPath()
    }

    // Center hub ring
    let hubRect = CGRect(x: center.x - innerR * 0.68, y: center.y - innerR * 0.68, width: innerR * 1.36, height: innerR * 1.36)
    ctx.setFillColor(CGColor(red: 0.96, green: 0.97, blue: 1.0, alpha: 0.95))
    ctx.fillEllipse(in: hubRect)

    guard let image = ctx.makeImage() else { return }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let png = rep.representation(using: .png, properties: [:]) else { return }
    try png.write(to: URL(fileURLWithPath: path))
}

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    try renderIcon(size: px, to: (outDir as NSString).appendingPathComponent(filename))
}
SWIFT

rm -rf "$ICONSET_DIR"
swift "$ICON_GENERATOR" "$ICONSET_DIR"
rm -f "$ICON_GENERATOR"

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/AuraDisk"
chmod +x "$APP_BUNDLE/Contents/MacOS/AuraDisk"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$APP_BUNDLE/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>AuraDisk</string>
    <key>CFBundleExecutable</key>
    <string>AuraDisk</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.auradisk.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AuraDisk</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Signing AuraDisk.app (ad-hoc)..."
codesign --force --deep --sign - "$APP_BUNDLE"

if [[ "$INSTALL_LOCAL" == true ]]; then
    echo "==> Installing to $INSTALL_BUNDLE..."
    mkdir -p "$HOME/Applications"
    rm -rf "$INSTALL_BUNDLE"
    cp -R "$APP_BUNDLE" "$INSTALL_BUNDLE"
fi

if [[ "$PACKAGE_RELEASE" == true ]]; then
    echo "==> Packaging DMG, ZIP, and SHA-256 checksums..."
    mkdir -p "$RELEASE_DIR"
    ZIP_NAME="AuraDisk-${APP_VERSION}-macOS-universal.zip"
    DMG_NAME="AuraDisk-${APP_VERSION}-macOS-universal.dmg"
    DMG_STAGING="$BUILD_DIR/dmg-staging"

    rm -rf "$DMG_STAGING" "$RELEASE_DIR/$ZIP_NAME" "$RELEASE_DIR/$DMG_NAME"
    mkdir -p "$DMG_STAGING"

    ditto -c -k --keepParent "$APP_BUNDLE" "$RELEASE_DIR/$ZIP_NAME"

    cp -R "$APP_BUNDLE" "$DMG_STAGING/AuraDisk.app"
    ln -s /Applications "$DMG_STAGING/Applications"
    cat > "$DMG_STAGING/READ ME FIRST.txt" << 'README_DMG'
Welcome to AuraDisk!

INSTALL
1. Drag AuraDisk.app into the Applications shortcut next to it.

FIRST LAUNCH (macOS Gatekeeper)
Because AuraDisk is a free, open-source indie app without a paid Apple
Developer ID certificate, macOS may ask for confirmation the first time you open it:
1. Open AuraDisk from Applications (click Done/Cancel if macOS blocks it).
2. Open System Settings -> Privacy & Security.
3. Scroll down to the Security section and click "Open Anyway" next to AuraDisk.

(Or in Terminal: xattr -dr com.apple.quarantine /Applications/AuraDisk.app)

RECOMMENDED: FULL DISK ACCESS
Inside AuraDisk, click "APFS & Access" -> "Open Full Disk Access Settings"
and toggle AuraDisk on so it can inspect Mail, Messages, Safari, and APFS space.
README_DMG

    hdiutil create \
        -volname "AuraDisk ${APP_VERSION}" \
        -srcfolder "$DMG_STAGING" \
        -ov -format UDZO \
        "$RELEASE_DIR/$DMG_NAME"

    rm -rf "$DMG_STAGING"
    (cd "$RELEASE_DIR" && shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt)
    echo "==> Release artifacts created in $RELEASE_DIR:"
    ls -lh "$RELEASE_DIR"
fi

echo "==> Done! Built $APP_BUNDLE"
