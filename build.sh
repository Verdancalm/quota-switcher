#!/bin/zsh
set -euo pipefail

PROJ="$(cd "$(dirname "$0")" && pwd)"
APP="$PROJ/额度切换.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
ICONSET="$PROJ/AppIcon.iconset"

rm -rf "$APP" "$ICONSET"
mkdir -p "$MACOS" "$RESOURCES" "$ICONSET"

echo "1) Generating 1024x1024 icon..."
swift "$PROJ/make_icon.swift" "$PROJ/icon_1024.png"

for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$PROJ/icon_1024.png" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z $sz2 $sz2 "$PROJ/icon_1024.png" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
python3 - "$ICONSET" "$RESOURCES/AppIcon.icns" <<'PY'
import os, struct, sys
iconset, out_icns = sys.argv[1], sys.argv[2]
mapping = [
    (b'ic07', 'icon_128x128.png'),
    (b'ic08', 'icon_256x256.png'),
    (b'ic09', 'icon_512x512.png'),
    (b'ic10', 'icon_512x512@2x.png'),
    (b'ic11', 'icon_16x16@2x.png'),
    (b'ic12', 'icon_32x32@2x.png'),
    (b'ic13', 'icon_128x128@2x.png'),
    (b'ic14', 'icon_256x256@2x.png'),
]
chunks = []
for code, fname in mapping:
    with open(os.path.join(iconset, fname), 'rb') as f:
        data = f.read()
    chunks.append(code + struct.pack('>I', len(data) + 8) + data)
body = b''.join(chunks)
with open(out_icns, 'wb') as f:
    f.write(b'icns' + struct.pack('>I', len(body) + 8) + body)
PY
rm -rf "$ICONSET" "$PROJ/icon_1024.png"

echo "2) Compiling SwiftUI binary..."
swiftc -O \
  -framework SwiftUI \
  -framework AppKit \
  -framework Foundation \
  "$PROJ/QuotaSwitcher.swift" \
  -o "$MACOS/QuotaSwitcher"

echo "3) Writing Info.plist..."
cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>额度切换</string>
    <key>CFBundleDisplayName</key>
    <string>额度切换</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.quota-switcher</string>
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>QuotaSwitcher</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>用于在终端中打开官方 Gemini CLI 完成登录授权。</string>
</dict>
</plist>
PLIST

echo "4) Ad-hoc codesign..."
codesign --force --deep --sign - "$APP"

echo "Build complete: $APP"
