#!/bin/bash
# Installs the your-wife-niri-chat mod for the current user.
# Needs yourwife-linux-niri (https://github.com/fort1sss/yourwife-linux-niri) with the mod hooks.
set -e
cd "$(dirname "$(readlink -f "$0")")"
BIN="$HOME/.local/bin"
LIB="${STEAM_LIBRARY:-$HOME/.local/share/Steam}"
USERDATA="$LIB/steamapps/compatdata/3339420/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/你的老婆"

if ! grep -q "register_hotkey" "$USERDATA/linux_key.gd" 2>/dev/null; then
    echo "!! yourwife-linux-niri with mod support is not installed (or is too old)."
    echo "   Install/update it first: https://github.com/fort1sss/yourwife-linux-niri"
    exit 1
fi

install -Dm644 game/chat/mod.gd "$USERDATA/mods/chat/mod.gd"
echo "mod -> $USERDATA/mods/chat"
install -Dm755 bin/yw-chat "$BIN/yw-chat"

NIRI=~/.config/niri
sed "s|@BIN@|$BIN|g" niri/yw-chat.kdl > "$NIRI/yw-chat.kdl"
grep -q 'include "yw-chat.kdl"' "$NIRI/config.kdl" || printf '\ninclude "yw-chat.kdl"\n' >> "$NIRI/config.kdl"
niri validate >/dev/null 2>&1 || { echo "!! niri config is not valid, check $NIRI/yw-chat.kdl"; exit 1; }

if ! command -v claude >/dev/null; then
    echo "!! Claude Code is not installed:  yay -S claude-code   (or the official installer)"
elif ! claude auth status >/dev/null 2>&1; then
    echo "!! Sign in to Claude once:  claude auth login"
fi
echo "Done. Log out of niri and back in (or run: setsid yw-chat &), then restart the game."
echo "Open the chat: click the character, or Mod+Ctrl+M (change it in the menu → Hotkeys)."
