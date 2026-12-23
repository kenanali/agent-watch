#!/bin/bash
# Builds everything into build/. Changes nothing outside this folder.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product AgentWatchLink
swift build -c release --product Preview
S="build/Agent Watch.saver"
rm -rf "$S"
mkdir -p "$S/Contents/MacOS" "$S/Contents/Resources"
cp resources/Info.plist "$S/Contents/Info.plist"
[ -f resources/thumbnail.png ] && cp resources/thumbnail.png "$S/Contents/Resources/thumbnail.png"
[ -f resources/thumbnail@2x.png ] && cp "resources/thumbnail@2x.png" "$S/Contents/Resources/thumbnail@2x.png"
swiftc -O -module-name AgentWatch -target "$(uname -m)-apple-macos14.0" -parse-as-library \
  -emit-library -Xlinker -bundle -framework ScreenSaver -framework Metal -framework QuartzCore -framework AppKit \
  Sources/SaverCore/*.swift Sources/Saver/*.swift -o "$S/Contents/MacOS/Agent Watch"
codesign --force --sign - "$S"
cp .build/release/AgentWatchLink build/AgentWatchLink
codesign --force --sign - --identifier ai.littlelegion.agent-watch.link build/AgentWatchLink
codesign --verify --strict "$S"
echo "Built $S and build/AgentWatchLink"
