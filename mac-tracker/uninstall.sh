#!/bin/bash
# Hapus Mac Tracker dari MacBook.
LABEL="com.mactracker.agent"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Library/Application Support/MacTracker"
echo "Mac Tracker sudah dihapus."
