# Discord + llama.cpp Bot

A Discord bot that sends channel prompts to a local [llama-swap](https://github.com/mostlygeek/llama-swap) proxy in front of [llama.cpp](https://github.com/ggml-org/llama.cpp) `llama-server`. Supports reply-thread chats (including bot replies), Discord attachments, and a Thinking… placeholder that is edited with the final answer.

## Features

- Prompts in allowed channels go to llama-swap (`POST /v1/chat/completions`)
- Allowed channels use llama-swap model **`qwen4`** (Qwen4-35B-A3B UD-IQ3_XXS)
- Extra channels can be mapped with `CHANNEL_MODELS` without code changes
- Command prefix (default `!`) — `!help`, `!model`, `!status`, `!ping`
- Escape with `!!` — e.g. `!!explain !syntax` is sent as a normal prompt
- **Reply context** — replying walks the Discord reply chain and includes stored user/assistant pairs
- **Attachments** — images (vision), video (saved under `--media-path`), and text files are included
- **Thinking** — bot posts `Thinking…` then edits that message with the model output

## Prerequisites

- Windows PC (or Linux) with Python 3.10+
- `llama-server.exe` at `C:\Users\chuka\llama\llama-server.exe`
- GGUF weights: `D:\models\Qwen4-35B-A3B-GGUF\` (UD-IQ3_XXS + `mmproj-BF16.gguf`)
- A Discord account and a private server (guild)

---

## Part 1 — Discord application

1. Open [Discord Developer Portal](https://discord.com/developers/applications) → **New Application** → name it.
2. **Bot** tab → **Reset Token** → copy the token (put this in `.env`).
3. **Privileged Gateway Intents** → enable **Message Content Intent**.
4. **OAuth2 → URL Generator**:
   - Scopes: `bot`
   - Bot permissions: `View Channels`, `Send Messages`, `Read Message History`, `Attach Files`
5. Open the generated invite URL and add the bot to your private server.
6. Enable **Developer Mode**, then right-click `#llm-fast` → **Copy Channel ID** (expected: `1551409844555088002`).

---

## Part 2 — llama-swap

1. Start the proxy (downloads/config live under `C:\Users\chuka\llama`):

```powershell
powershell -File C:\Users\chuka\llama\start-llama-swap.ps1
```

It listens on `http://127.0.0.1:9292` and will start `llama-server` for:

| Model ID | Weights |
|----------|---------|
| `qwen4` | `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\` (Qwen4 35B-A3B IQ3 abliterated) |

Unload Ollama or a lone `llama-server` on `:8080` first if VRAM is full. The first request after a swap can take a while while the GGUF loads.

2. Check models:

```powershell
curl http://127.0.0.1:9292/v1/models
```

---

## Part 3 — Bot setup

```powershell
cd C:\Users\chuka\discord-ollama-bot
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
copy .env.example .env
```

Edit `.env`:

```env
DISCORD_TOKEN=your_bot_token_here
ALLOWED_CHANNEL_IDS=1551409844555088002
LLM_BASE_URL=http://127.0.0.1:9292
LLM_MODEL=qwen4
CHANNEL_MODELS=1551409844555088002:qwen4
```

Add more channels later as `ALLOWED_CHANNEL_IDS=id1,id2` and `CHANNEL_MODELS=id1:qwen4,id2:qwen4`.

Optional: `ALLOWED_GUILD_ID`, `COMMAND_PREFIX`, `SYSTEM_PROMPT`, `MAX_CHAIN_DEPTH`, `MAX_CONTEXT_CHARS`, `MEDIA_PATH`.

Run (with llama-swap already up):

```powershell
python bot.py
```

---

## Part 4 — Usage

| Input | Behavior |
|-------|----------|
| `What is 2+2?` | Sent to llama-swap; bot posts Thinking… then edits with the answer |
| Reply to bot/user with `multiply by 3` | Includes reply-chain history |
| Image / video / text file attached | Included in the model request |
| `!help` | Bot command |
| `!model qwen4` | Switch llama-swap model for this channel |
| `!status` | LLM health and model list |
| `!ping` | Gateway latency |
| `!!starts with !` | Escaped — full text goes to the model |

---

## Part 5 — Run 24/7 (Windows)

**Option A:** Leave a terminal open running `python bot.py` (and llama-swap).

**Option B — Task Scheduler:** start `run-bot.bat` at logon; also start `start-llama-swap.ps1`.

---

## Part 6 — Security

- Never commit `.env` or share your Discord token.
- Restrict the bot with `ALLOWED_CHANNEL_IDS` (and optionally `ALLOWED_GUILD_ID`).
- Keep llama-swap on `127.0.0.1`. Do not expose it to the public internet without authentication.

---

## Project layout

| File | Purpose |
|------|---------|
| `bot.py` | Discord client and message handler |
| `config.py` | Environment configuration |
| `history.py` | SQLite exchanges + reply-chain builder |
| `attachments.py` | Discord file download → model input |
| `ollama_client.py` | OpenAI-compatible HTTP client (llama-swap) |
| `commands.py` | Command prefix parsing and handlers |
| `history.db` | Created at runtime (gitignored) |
| `C:\Users\chuka\llama\llama-swap.yaml` | llama-swap model commands |
| `C:\Users\chuka\llama\start-llama-swap.ps1` | Start llama-swap |
