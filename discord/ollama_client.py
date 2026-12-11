import re
from typing import Any

import aiohttp

import config

_THINK_BLOCK = re.compile(r"<think>.*?</think>", re.DOTALL | re.IGNORECASE)

ChatContent = str | list[dict[str, Any]]
ChatMessage = dict[str, Any]


class LLMError(Exception):
    pass


def _headers() -> dict[str, str]:
    headers = {"Content-Type": "application/json"}
    if config.LLM_API_KEY:
        headers["Authorization"] = f"Bearer {config.LLM_API_KEY}"
    return headers


def _assistant_text(message: dict[str, Any]) -> str:
    content = message.get("content")
    if isinstance(content, list):
        parts: list[str] = []
        for item in content:
            if isinstance(item, dict) and item.get("type") == "text":
                parts.append(str(item.get("text") or ""))
            elif isinstance(item, str):
                parts.append(item)
        content = "".join(parts)
    elif not isinstance(content, str):
        content = ""
    return _THINK_BLOCK.sub("", str(content)).strip()


async def chat(
    messages: list[ChatMessage],
    model: str | None = None,
) -> str:
    payload: dict[str, Any] = {
        "model": model or config.LLM_MODEL,
        "messages": messages,
        "stream": False,
    }
    url = f"{config.LLM_BASE_URL}/v1/chat/completions"

    try:
        async with aiohttp.ClientSession() as session:
            async with session.post(
                url,
                json=payload,
                headers=_headers(),
                timeout=aiohttp.ClientTimeout(total=900),
            ) as resp:
                if resp.status != 200:
                    text = await resp.text()
                    raise LLMError(f"LLM server returned {resp.status}: {text[:500]}")
                data = await resp.json()
    except aiohttp.ClientError as e:
        raise LLMError(f"Cannot reach LLM server at {config.LLM_BASE_URL}: {e}") from e

    choices = data.get("choices") or []
    if not choices:
        raise LLMError("LLM server returned no choices.")
    message = choices[0].get("message") or {}
    content = _assistant_text(message)
    if not content:
        raise LLMError("LLM server returned an empty response.")
    return content


async def list_models() -> list[str]:
    url = f"{config.LLM_BASE_URL}/v1/models"
    try:
        async with aiohttp.ClientSession() as session:
            async with session.get(
                url,
                headers=_headers(),
                timeout=aiohttp.ClientTimeout(total=30),
            ) as resp:
                if resp.status != 200:
                    raise LLMError(f"LLM models returned {resp.status}")
                data = await resp.json()
    except aiohttp.ClientError as e:
        raise LLMError(f"Cannot reach LLM server at {config.LLM_BASE_URL}: {e}") from e

    models = data.get("data") or []
    names: list[str] = []
    for item in models:
        name = item.get("id") or item.get("name")
        if name:
            names.append(str(name))
    return names


def chunk_message(text: str, max_len: int | None = None) -> list[str]:
    limit = max_len or config.MAX_DISCORD_MESSAGE
    if len(text) <= limit:
        return [text]

    chunks: list[str] = []
    remaining = text
    while remaining:
        if len(remaining) <= limit:
            chunks.append(remaining)
            break
        split_at = remaining.rfind("\n", 0, limit)
        if split_at < limit // 2:
            split_at = limit
        chunks.append(remaining[:split_at])
        remaining = remaining[split_at:].lstrip("\n")
    return chunks
