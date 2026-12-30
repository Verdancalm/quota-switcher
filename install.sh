#!/bin/zsh
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"

echo "==> Building 额度切换.app..."
zsh "$DIR/build.sh"

echo "==> Installing 额度切换.app to ~/Desktop..."
pkill -x QuotaSwitcher 2>/dev/null || true
rm -rf "$HOME/Desktop/额度切换.app"
cp -R "$DIR/额度切换.app" "$HOME/Desktop/额度切换.app"

echo "==> Installing companion Antigravity plugin (gemini-worker)..."
mkdir -p "$HOME/.gemini/config/plugins"
rm -rf "$HOME/.gemini/config/plugins/gemini-worker"
cp -R "$DIR/plugin/gemini-worker" "$HOME/.gemini/config/plugins/gemini-worker"

echo "==> Launching 额度切换.app..."
open "$HOME/Desktop/额度切换.app"
echo "Done!"
