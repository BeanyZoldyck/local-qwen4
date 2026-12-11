import os
from pathlib import Path

from dotenv import load_dotenv

load_dotenv(Path(__file__).parent / ".env")


def _require(name: str) -> str:
    value = os.getenv(name)
    if not value:
        raise ValueError(f"Missing required environment variable: {name}")
    return value


def _int(name: str, default: int) -> int:
    raw = os.getenv(name)
    return int(raw) if raw else default


def _channel_ids() -> set[int]:
    raw = os.getenv("ALLOWED_CHANNEL_IDS", "").strip()
    if not raw:
        raw = os.getenv("ALLOWED_CHANNEL_ID", "").strip()
    if not raw:
        raise ValueError("Missing required environment variable: ALLOWED_CHANNEL_IDS")
    return {int(part.strip()) for part in raw.split(",") if part.strip()}


def _channel_models() -> dict[int, str]:
    raw = os.getenv("CHANNEL_MODELS", "").strip()
    mapping: dict[int, str] = {}
    if not raw:
        return mapping
    for part in raw.split(","):
        part = part.strip()
        if not part or ":" not in part:
            continue
        cid, model = part.split(":", 1)
        mapping[int(cid.strip())] = model.strip()
    return mapping


DISCORD_TOKEN = _require("DISCORD_TOKEN")
ALLOWED_CHANNEL_IDS = _channel_ids()
CHANNEL_MODELS = _channel_models()
ALLOWED_CHANNEL_IDS |= set(CHANNEL_MODELS.keys())

_guild = os.getenv("ALLOWED_GUILD_ID", "").strip()
ALLOWED_GUILD_ID = int(_guild) if _guild else None

LLM_BASE_URL = os.getenv("LLM_BASE_URL", "http://127.0.0.1:9292").rstrip("/")
LLM_MODEL = os.getenv("LLM_MODEL", "qwen4")
LLM_API_KEY = os.getenv("LLM_API_KEY", "").strip()

COMMAND_PREFIX = os.getenv("COMMAND_PREFIX", "!")
SYSTEM_PROMPT = os.getenv(
    "SYSTEM_PROMPT",
    "You are a helpful assistant in a Discord channel. Be concise.",
)
MAX_DISCORD_MESSAGE = _int("MAX_DISCORD_MESSAGE", 1900)
MAX_CHAIN_DEPTH = _int("MAX_CHAIN_DEPTH", 20)
MAX_CONTEXT_CHARS = _int("MAX_CONTEXT_CHARS", 12000)
MAX_ATTACHMENT_BYTES = _int("MAX_ATTACHMENT_BYTES", 25 * 1024 * 1024)
THINKING_MESSAGE = os.getenv("THINKING_MESSAGE", "Thinking…")
MEDIA_PATH = Path(os.getenv("MEDIA_PATH", r"D:\models\qwen-media"))

DB_PATH = Path(__file__).parent / "history.db"


def default_model_for_channel(channel_id: int) -> str:
    return CHANNEL_MODELS.get(channel_id) or LLM_MODEL


def resolve_model(channel_id: int, override: str | None) -> str:
    return override or default_model_for_channel(channel_id)
