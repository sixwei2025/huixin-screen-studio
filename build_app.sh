#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="汇芯录屏"
BIN_NAME="HuixinScreenStudio"
BUNDLE_ID="com.huixin.screencraft"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"

cd "$PROJECT_DIR"

echo "==> [1/4] 编译 Release 原生二进制..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${BIN_NAME}"
if [ ! -f "$BIN_PATH" ]; then
    echo "错误：未找到编译产物 $BIN_PATH"
    exit 1
fi

echo "==> [2/4] 组装 ${APP_NAME}.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${BIN_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${BIN_NAME}"

# 生成应用图标 (.icns)
ICONSET_DIR="$DIST_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

python3 - "$ICONSET_DIR" <<'PY'
import sys, os, subprocess
from pathlib import Path

iconset = Path(sys.argv[1])
svg = """<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0%" stop-color="#D91636"/>
      <stop offset="100%" stop-color="#6B0A1B"/>
    </linearGradient>
    <linearGradient id="ring" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#FFFFFF" stop-opacity="0.96"/>
      <stop offset="100%" stop-color="#FFE4E8" stop-opacity="0.88"/>
    </linearGradient>
  </defs>
  <rect x="64" y="64" width="896" height="896" rx="220" fill="url(#bg)"/>
  <circle cx="512" cy="512" r="250" fill="none" stroke="url(#ring)" stroke-width="56"/>
  <circle cx="512" cy="512" r="126" fill="#FFFFFF"/>
</svg>"""
svg_path = iconset / "icon.svg"
svg_path.write_text(svg, encoding="utf-8")

# 用 qlmanage 或 rsvg-convert 渲染 1024 PNG，若无则跳过
png1024 = iconset / "base_1024.png"
rendered = False
for cmd in [
    ["rsvg-convert", "-w", "1024", "-h", "1024", str(svg_path), "-o", str(png1024)],
    ["qlmanage", "-t", "-s", "1024", "-o", str(iconset), str(svg_path)],
]:
    try:
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if not png1024.exists() and (iconset / "icon.svg.png").exists():
            (iconset / "icon.svg.png").rename(png1024)
        if png1024.exists():
            rendered = True
            break
    except Exception:
        pass

if rendered:
    sizes = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for name, sz in sizes:
        subprocess.run(["sips", "-z", str(sz), str(sz), str(png1024), "--out", str(iconset / name)],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
svg_path.unlink(missing_ok=True)
png1024.unlink(missing_ok=True)
PY

if [ -f "$ICONSET_DIR/icon_512x512.png" ]; then
    iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" || true
fi
rm -rf "$ICONSET_DIR"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${BIN_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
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
    <key>NSCameraUsageDescription</key>
    <string>汇芯录屏需要访问摄像头以提供高清露脸画中画录制。</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>汇芯录屏需要访问麦克风以录制讲解人声。</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>汇芯录屏需要屏幕录制权限以采集高清屏幕画面与系统音频。</string>
</dict>
</plist>
EOF

echo "==> [3/4] 代码签名..."
DEV_SIGN_HASH="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/{print $2; exit}')"
if [ -n "${DEV_SIGN_HASH:-}" ]; then
    echo "    使用本机 Apple Development 证书签名（后续更新权限不失效）"
    codesign --force --deep --sign "$DEV_SIGN_HASH" "$APP_BUNDLE"
else
    echo "    未检测到开发者证书，使用本地 Ad-hoc 签名"
    codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "==> [4/4] 安装到 /Applications/${APP_NAME}.app（并清理 dist 避免双副本冲突）..."
rm -rf "/Applications/${APP_NAME}.app"
mv "$APP_BUNDLE" "/Applications/${APP_NAME}.app"

echo "✅ 打包完成：/Applications/${APP_NAME}.app"
