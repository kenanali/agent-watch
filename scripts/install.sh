#!/bin/bash
# Builds, installs the screensaver for this user, and starts the standing GitHub connection.
# Safe to run again after any change. Undo with scripts/uninstall.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
LABEL=ai.littlelegion.agent-watch.link
DATA="$HOME/Library/Application Support/Agent Watch"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
scripts/build.sh
# Two ways in: a read-only key already saved in the Keychain, or the GitHub command-line tool.
if ! security find-generic-password -s "Agent Watch" >/dev/null 2>&1 && ! gh auth status --hostname github.com >/dev/null 2>&1; then
  echo "Not signed in yet. Do one of these, then run this again:"
  echo "  build/AgentWatchLink key    (a read-only key; README.md shows how to make one)"
  echo "  gh auth login           (the GitHub command-line tool)"
  exit 1
fi

mkdir -p "$DATA/bin" "$HOME/Library/Screen Savers" "$HOME/Library/LaunchAgents"
chmod 700 "$DATA"
[ -f "$DATA/config.json" ] || printf '{\n  "rename": {},\n  "hide": []\n}\n' > "$DATA/config.json"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
cp build/AgentWatchLink "$DATA/bin/AgentWatchLink.new" && mv -f "$DATA/bin/AgentWatchLink.new" "$DATA/bin/AgentWatchLink"
cat > "$AGENT" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$DATA/bin/AgentWatchLink</string><string>run</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>ProcessType</key><string>Background</string>
<key>StandardOutPath</key><string>$DATA/link.log</string>
<key>StandardErrorPath</key><string>$DATA/link.log</string>
</dict></plist>
P
plutil -lint -s "$AGENT"
# macOS needs a moment to let go of the old one before the same name can start again.
for i in 1 2 3 4 5; do launchctl bootstrap "gui/$(id -u)" "$AGENT" 2>/dev/null && break; [ "$i" = 5 ] && { echo "Could not start Agent Watch Link"; exit 1; }; sleep 1; done

rm -rf "$HOME/Library/Screen Savers/Agent Watch.saver"
cp -R "build/Agent Watch.saver" "$HOME/Library/Screen Savers/"
echo "Installed. Choose Agent Watch in System Settings, under Screen Saver."
