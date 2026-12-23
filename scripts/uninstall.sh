#!/bin/bash
# Stops the GitHub connection and removes the screensaver, its saved data and any saved key. The project folder stays.
set -euo pipefail
LABEL=com.kenanali.github-link
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Library/Screen Savers/GitHub Screensaver.saver"
rm -rf "$HOME/Library/Application Support/GitHub Screensaver"
security delete-generic-password -s "GitHub Screensaver" >/dev/null 2>&1 || true
echo "Removed. If you made a read-only key, delete it on GitHub too: Settings, Developer settings, Personal access tokens."
