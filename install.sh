#!/bin/bash
# Installs the yourwife-niri-chat mod for the current user.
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

mkdir -p "$USERDATA/mods/chat/prompts"
install -m644 game/chat/mod.gd game/chat/memory.gd "$USERDATA/mods/chat/"
install -m644 game/chat/prompts/*.md "$USERDATA/mods/chat/prompts/"
echo "mod -> $USERDATA/mods/chat"
install -Dm755 bin/yw-chat "$BIN/yw-chat"
# the service runs only together with the game: yw-run starts everything in run.d with it
RUN_D="${XDG_CONFIG_HOME:-$HOME/.config}/yourwife/run.d"
mkdir -p "$RUN_D"
ln -sf "$BIN/yw-chat" "$RUN_D/yw-chat"
command -v yw-run >/dev/null || [ -x "$BIN/yw-run" ] || echo "!! yw-run not found: update yourwife-linux-niri (the service starts with the game through it)"

NIRI=~/.config/niri
sed "s|@BIN@|$BIN|g" niri/yw-chat.kdl > "$NIRI/yw-chat.kdl"
grep -q 'include "yw-chat.kdl"' "$NIRI/config.kdl" || printf '\ninclude "yw-chat.kdl"\n' >> "$NIRI/config.kdl"
niri validate >/dev/null 2>&1 || { echo "!! niri config is not valid, check $NIRI/yw-chat.kdl"; exit 1; }

echo "AI sources (install the ones you want; sign in from the game: menu → Пам'ять → Підключити джерело):"
for s in "claude:claude-code" "codex:openai-codex" "gemini:gemini-cli"; do
    command -v "${s%%:*}" >/dev/null && echo "   ✓ ${s%%:*}" || echo "   – ${s%%:*}   (sudo pacman -S ${s##*:}  /  yay -S ${s##*:})"
done
echo "Done. Restart the game (Steam launch options must be: $BIN/yw-run %command%)."
echo "Turn it on: game Settings → «Інтелект (Система чатів)»."
