from dataclasses import dataclass
from enum import Enum, auto

import config
from history import HistoryStore
from ollama_client import LLMError, list_models


class InputKind(Enum):
    PROMPT = auto()
    COMMAND = auto()


@dataclass
class ParsedInput:
    kind: InputKind
    content: str
    command: str | None = None
    args: str | None = None


def parse_input(content: str) -> ParsedInput:
    """!! escapes the command prefix; leading ! runs a bot command."""
    text = content.strip()
    prefix = config.COMMAND_PREFIX

    if prefix and text.startswith(prefix + prefix):
        return ParsedInput(kind=InputKind.PROMPT, content=text[len(prefix) :])

    if prefix and text.startswith(prefix):
        body = text[len(prefix) :].strip()
        parts = body.split(None, 1)
        cmd = parts[0].lower() if parts else ""
        args = parts[1] if len(parts) > 1 else ""
        return ParsedInput(
            kind=InputKind.COMMAND,
            content=text,
            command=cmd,
            args=args,
        )

    return ParsedInput(kind=InputKind.PROMPT, content=text)


async def handle_command(
    parsed: ParsedInput,
    channel_id: int,
    store: HistoryStore,
    latency_ms: float | None = None,
) -> str:
    cmd = parsed.command or ""
    args = (parsed.args or "").strip()

    if cmd == "help":
        p = config.COMMAND_PREFIX
        return (
            f"**Commands** (prefix `{p}`)\n"
            f"`{p}help` — this message\n"
            f"`{p}model <name>` — set llama-swap model for this channel (`qwen4`)\n"
            f"`{p}status` — LLM server connection and models\n"
            f"`{p}ping` — bot latency\n\n"
            f"**Prompts:** Send any message (not starting with `{p}`) to chat.\n"
            f"**Escape:** `{p}{p}your text` sends a prompt that starts with `{p}`.\n"
            f"**Context:** Reply to a message to include that thread's history "
            f"(user messages, bot replies, and attachments along the reply chain).\n"
            f"**Attachments:** Images, video, and text files on a message are sent to the model."
        )

    if cmd == "ping":
        ms = f"{latency_ms:.0f}ms" if latency_ms is not None else "n/a"
        return f"Pong! Latency: {ms}"

    if cmd == "model":
        current = config.resolve_model(channel_id, store.get_channel_model(channel_id))
        if not args:
            return (
                f"Current model for this channel: `{current}`\n"
                f"Usage: `{config.COMMAND_PREFIX}model <name>`"
            )
        store.set_channel_model(channel_id, args)
        return f"Model for this channel set to `{args}`."

    if cmd == "status":
        current = config.resolve_model(channel_id, store.get_channel_model(channel_id))
        try:
            models = await list_models()
            model_list = ", ".join(f"`{m}`" for m in models[:15])
            if len(models) > 15:
                model_list += f" … (+{len(models) - 15} more)"
            return (
                f"LLM server: **online** at `{config.LLM_BASE_URL}`\n"
                f"Channel model: `{current}`\n"
                f"Available models: {model_list or '(none)'}"
            )
        except LLMError as e:
            return f"LLM server: **offline** — {e}\nChannel model: `{current}`"

    return f"Unknown command `{cmd}`. Use `{config.COMMAND_PREFIX}help`."
