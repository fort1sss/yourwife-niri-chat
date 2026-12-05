# yourwife-niri-chat

A mod for **[yourwife-linux-niri](https://github.com/fort1sss/yourwife-linux-niri)** that adds an **Intelligence (chat system)** mode. Your Wife characters become personas you can talk to through **Claude**, **ChatGPT** or **Gemini**. Each persona has her own personality and memory, and changes over time.

[Українською](README.md)

> This is an add-on mod on top of the Your Wife Linux + niri adaptation. Install the adaptation first.

![Chatting with the character](docs/chat.webp)

## Intelligence mode

Turn it on with the switch in the **game Settings**. While it's off, the game is exactly what the adaptation gives you; the switch is the only trace of the mod.

When it's on:

- **Chat window.** Open it by **clicking the character** or with a **hotkey** (default `Mod+Ctrl+M`, changeable in Hotkeys or Settings). Double-click still locks her and dragging still moves her.
- **The "Пам'ять" (Memory) menu entry** has:
  - **Sources (AI).** Connect Claude, ChatGPT or Gemini. DeepSeek, Grok, Mistral and Ollama are listed as coming soon. If you need to sign in, a terminal opens for it. No API keys; it uses your own subscriptions.
  - **Your name**, so the characters know what to call you.
  - **New character.** Pick the source, name, age (18+), one or several models, and a personality: **Tsundere**, **Deredere**, **your own prompt**, or **a base personality you edit**.
  - **Active character.** "Choose character" then lists only her models.
  - **Chat history.** Every conversation, plus what she remembers and how she has changed.
- **Memory.** Every few messages, and when the game closes, the service saves the important moments: what you told her, your plans, shared jokes, promises.
- **Evolving personality.** The prompt only sets her starting personality. She shifts gradually with your relationship, and the shift is saved too. Her limits never change.
- **She knows herself and the game** (every character, even with an empty custom prompt):
  - **her look and emotions**, read from the model files rather than screenshots: preview, texture atlases, `*.cdi3.json` (parameter and part names), `*.exp3.json` (what each emotion changes). The AI describes her appearance once, plus **what each emotion does** (e.g. "Halo Visibility: a halo appears above my head"); both go into her prompt and the log. This runs for all of her models when she is created, and for existing characters at startup, so new Workshop models are picked up too;
  - **her current state**: date and time, model, active emotions, size, hidden, pinned;
  - **a game log**, only for the time she was the active character: game start and exit, model and emotion changes, size, hide/show, pin, chat window open/close. Events between messages arrive with the next message, timestamped.

  So a prompt can say she knows she is a digital model and treats the game closing as sleep.
- **She can change her own emotions.** A separate switch in Settings, shown only in Intelligence mode. When it's on, she can end a reply with a hidden line `⟦емоції: +Blush, -Tongue⟧`. You never see it; the emotions switch on or off on her model straight away, and the log records that she did it herself.
- **She starts the conversation** the first time you open the chat with a new character.

## How it works

| Part | What it does |
|---|---|
| `game/chat/mod.gd` | Intelligence mode in the game: settings switch, menu entry, hotkey, click, chat window, model filter |
| `game/chat/memory.gd` | The Memory, New character and Chat history windows |
| `game/chat/prompts/*.md` | The two base personalities, each with a memory and personality-growth section |
| `bin/yw-chat` | Background service: starts the active persona's AI with the game, relays messages, keeps history, updates memory, opens source sign-in, and places the chat window next to her. It runs only while the game runs: `yw-run` from [yourwife-linux-niri](https://github.com/fort1sss/yourwife-linux-niri) starts and stops it (a link in `~/.config/yourwife/run.d/`); after the game closes it finishes the memory update and exits |
| `niri/yw-chat.kdl` | Window rules |

**How the service talks to each AI:**
- **Claude:** Claude Code (`claude -p`, streamed).
- **ChatGPT:** Codex CLI (`codex exec`).
- **Gemini:** Gemini CLI (`gemini -p`).

All three run without tools or file access. The service adds the memory and recent messages to the prompt every time.

**Where the data lives:** in the mod folder (`…/app_userdata/你的老婆/mods/chat/`). Each persona gets a `personas/<id>/` subfolder with:
- `persona.json`: the persona's settings;
- `history.jsonl`: the conversation;
- `memory.json`: her memory;
- `events.jsonl`: her game log; `state.json`: her current state;
- `appearance.json`: her look and emotion descriptions per model (`look/` holds markers and exported built-in model files).

## Install

```bash
git clone https://github.com/fort1sss/yourwife-niri-chat && cd yourwife-niri-chat
./install.sh
```
Install the AIs you want:
- Claude: `yay -S claude-code`
- ChatGPT: `sudo pacman -S openai-codex`
- Gemini: `sudo pacman -S gemini-cli`

Then:
1. Restart the game (its Steam launch options must be `~/.local/bin/yw-run %command%`, see yourwife-linux-niri).
2. Turn on **Intelligence** in the game settings.
3. In the Memory window, connect a source and create a character.

## Settings

- `YW_CHAT_MODEL=sonnet` (or `opus`, `haiku`) in niri's environment picks the Claude model.
- The service log is at `~/.cache/yw-chat.log`.
- Test commands from the terminal:
  - `yourwife mod chat open chat|memory|new|history` opens a window.
  - `yourwife mod chat send_text Hi` sends a message.

## Roadmap

- More sources: DeepSeek, Grok, Mistral, and local models via Ollama.
- Her voice, emotions and motions reacting to the conversation.

## License

MIT. Your Wife belongs to its developer (HaHaHaGame). This repository contains no game files.
