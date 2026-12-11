from __future__ import annotations

import base64
import mimetypes
import re
from pathlib import Path
from typing import Any
import aiohttp
import discord

import config

IMAGE_EXTS = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp"}
VIDEO_EXTS = {".mp4", ".webm", ".mov", ".mkv", ".avi"}
TEXT_EXTS = {
    ".txt",
    ".md",
    ".json",
    ".csv",
    ".py",
    ".js",
    ".ts",
    ".tsx",
    ".jsx",
    ".html",
    ".css",
    ".yml",
    ".yaml",
    ".toml",
    ".xml",
    ".log",
    ".ini",
    ".cfg",
    ".c",
    ".h",
    ".cpp",
    ".rs",
    ".go",
    ".java",
    ".kt",
    ".rb",
    ".php",
    ".sql",
    ".sh",
    ".ps1",
    ".bat",
}

_SAFE_NAME = re.compile(r"[^A-Za-z0-9._-]+")
MAX_TEXT_CHARS = 50_000


def _ext(name: str) -> str:
    return Path(name).suffix.lower()


def _guess_mime(name: str, fallback: str) -> str:
    mime, _ = mimetypes.guess_type(name)
    return mime or fallback


def _sanitize(name: str) -> str:
    cleaned = _SAFE_NAME.sub("_", Path(name).name).strip("._") or "file"
    return cleaned[:80]


async def _download(att: discord.Attachment, session: aiohttp.ClientSession) -> bytes:
    if att.size and att.size > config.MAX_ATTACHMENT_BYTES:
        raise ValueError(
            f"{att.filename} is {att.size} bytes (limit {config.MAX_ATTACHMENT_BYTES})"
        )
    async with session.get(att.url) as resp:
        if resp.status != 200:
            raise ValueError(f"download {att.filename} failed: HTTP {resp.status}")
        data = await resp.read()
    if len(data) > config.MAX_ATTACHMENT_BYTES:
        raise ValueError(
            f"{att.filename} is {len(data)} bytes (limit {config.MAX_ATTACHMENT_BYTES})"
        )
    return data


async def parts_for_message(
    message: discord.Message,
    prompt_text: str,
    session: aiohttp.ClientSession,
) -> str | list[dict[str, Any]]:
    text_chunks: list[str] = []
    if prompt_text.strip():
        text_chunks.append(prompt_text.strip())

    media_parts: list[dict[str, Any]] = []
    config.MEDIA_PATH.mkdir(parents=True, exist_ok=True)

    for att in message.attachments:
        ext = _ext(att.filename)
        try:
            data = await _download(att, session)
        except Exception as e:
            text_chunks.append(f"[attachment {att.filename}: failed to download ({e})]")
            continue

        if ext in IMAGE_EXTS:
            mime = _guess_mime(att.filename, "image/jpeg")
            b64 = base64.b64encode(data).decode("ascii")
            media_parts.append(
                {
                    "type": "image_url",
                    "image_url": {"url": f"data:{mime};base64,{b64}"},
                }
            )
            continue

        if ext in VIDEO_EXTS:
            dest_name = f"discord-{message.id}-{_sanitize(att.filename)}"
            dest = config.MEDIA_PATH / dest_name
            dest.write_bytes(data)
            # llama-server --media-path only allows files in that directory;
            # file://<filename> matches infer-video.ps1.
            media_parts.append(
                {
                    "type": "input_video",
                    "input_video": {"url": f"file://{dest_name}"},
                }
            )
            continue

        if ext in TEXT_EXTS or (att.content_type or "").startswith("text/"):
            try:
                body = data.decode("utf-8")
            except UnicodeDecodeError:
                body = data.decode("utf-8", errors="replace")
            if len(body) > MAX_TEXT_CHARS:
                body = body[:MAX_TEXT_CHARS] + "\n…[truncated]"
            text_chunks.append(f"[attachment {att.filename}]\n{body}")
            continue

        text_chunks.append(f"[attachment: {att.filename}, skipped]")

    text = "\n\n".join(text_chunks).strip()
    if not media_parts:
        return text or "(empty message)"

    parts: list[dict[str, Any]] = []
    if text:
        parts.append({"type": "text", "text": text})
    parts.extend(media_parts)
    return parts
