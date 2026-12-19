#!/bin/bash
# Assembles dist/Readle.app from a SwiftPM build and signs it for local use.
set -euo pipefail
cd "$(dirname "$0")/.."

configuration="${1:-release}"
bin_path="$(swift build -c "$configuration" --show-bin-path)"
swift build -c "$configuration" --product Readle

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
iconset="$work/Readle.iconset"
swift Scripts/make-icon.swift "$iconset"

app="dist/Readle.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/en.lproj" "$app/Contents/Resources/zh-Hans.lproj"
cp "$bin_path/Readle" "$app/Contents/MacOS/Readle"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Readle.icns"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleExecutable</key>
	<string>Readle</string>
	<key>CFBundleIconFile</key>
	<string>Readle</string>
	<key>CFBundleIdentifier</key>
	<string>dev.readle.Readle</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Readle</string>
	<key>CFBundleDisplayName</key>
	<string>Readle</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>CFBundleLocalizations</key>
	<array>
		<string>zh-Hans</string>
		<string>en</string>
	</array>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.education</string>
	<key>LSMinimumSystemVersion</key>
	<string>26.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>Readle records your voice only to compare it with the sentence you are learning.</string>
	<key>NSSpeechRecognitionUsageDescription</key>
	<string>Readle recognizes the sentence you read aloud so it can compare it with the original.</string>
	<key>ITSAppUsesNonExemptEncryption</key>
	<false/>
</dict>
</plist>
PLIST

cat > "$app/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"NSMicrophoneUsageDescription" = "Readle 只在你跟读时录音，用来和原句对比。";
"NSSpeechRecognitionUsageDescription" = "Readle 识别你读出的句子，用来和原句对比。";
STRINGS

cat > "$app/Contents/PkgInfo" <<'EOF'
APPL????
EOF

codesign --force --sign - "$app"
echo "Built $app"
