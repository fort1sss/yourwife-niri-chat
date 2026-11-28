# your-wife-niri-chat

A mod for **[yourwife-linux-niri](https://github.com/fort1sss/yourwife-linux-niri)**: chat with your Your Wife character through an AI. Claude for now; ChatGPT and Gemini will follow.

[Українською](README.md)

> This is an add-on mod on top of the Your Wife Linux + niri adaptation. Install the adaptation first.

![Chatting with the character](docs/chat.webp)

## Features

- **Chat window** opens with a **click on the character** or a **hotkey**. The hotkey defaults to `Mod+Ctrl+M` and can be changed in her menu (Hotkeys → Chat with the character) or in the game settings. Double-click still locks her and dragging still moves her; only a single click opens the chat.
- **Same theme as her menu**: light, dark or black scheme with your colours.
- **Placed next to her**: on the left, or on the right if there's no room.
- **The AI starts in the background together with the game**, so the first reply doesn't wait for it to start. It stops when the game exits.
- **Replies stream in as they are written**, emoji included.
- **History is kept per character.**
- **She stays in character**: short, warm replies in your language. She has no access to your computer, files or the internet.

## How it works

| Part | What it does |
|---|---|
| `game/chat/mod.gd` | The in-game part: chat window, history, hotkey, click on the character. Loaded by the adaptation's mod hook from `user://mods/chat/mod.gd` |
| `bin/yw-chat` | Background service. It waits for the game and keeps one Claude Code process running. It relays messages and replies, and places the chat window next to her |
| `niri/yw-chat.kdl` | Chat window rule and service autostart |

The Claude Code process is `claude -p --input-format stream-json …` without tools, MCP servers or your project settings. The mod and the service talk through files in the mod folder: `chat_in.jsonl`, `chat_out.jsonl` and `chat_status.json`.

## Requirements

- [yourwife-linux-niri](https://github.com/fort1sss/yourwife-linux-niri) with mod support (2026-11-28 or newer).
- **Claude Code** (`yay -S claude-code`), signed in once with `claude auth login`. It uses your Claude subscription; no API key is needed.

## Install

```bash
git clone https://github.com/fort1sss/your-wife-niri-chat && cd your-wife-niri-chat
./install.sh
```
Then log out of niri and back in to start the service, and restart the game.

## Settings

- `YW_CHAT_MODEL=sonnet` (or `opus`, `haiku`) in niri's environment picks the Claude model.
- Her personality is the `PERSONA` text in `bin/yw-chat`.
- The service log is at `~/.cache/yw-chat.log`.
- Test commands from the terminal:
  - `yourwife key chat` opens the chat;
  - `yourwife mod chat send_text Hi` sends a message.

## Roadmap

- ChatGPT and Gemini as alternatives.
- Her voice, emotions and motions reacting to the conversation.

## License

MIT. Your Wife belongs to its developer (HaHaHaGame). This repository contains no game files.
