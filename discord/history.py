from typing import Any

import aiohttp
import sqlite3
import time

import discord

import config
from attachments import parts_for_message

ChatContent = str | list[dict[str, Any]]
ChatMessage = dict[str, Any]

_SCHEMA = """
CREATE TABLE IF NOT EXISTS exchanges (
    user_message_id TEXT PRIMARY KEY,
    bot_message_id TEXT NOT NULL UNIQUE,
    user_content TEXT NOT NULL,
    assistant_content TEXT NOT NULL,
    channel_id TEXT NOT NULL,
    created_at REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_exchanges_bot ON exchanges(bot_message_id);
CREATE TABLE IF NOT EXISTS channel_settings (
    channel_id TEXT PRIMARY KEY,
    model TEXT NOT NULL
);
"""


class HistoryStore:
    def __init__(self, db_path: str | None = None) -> None:
        self._path = db_path or str(config.DB_PATH)
        self._conn = sqlite3.connect(self._path)
        self._conn.row_factory = sqlite3.Row
        self._conn.executescript(_SCHEMA)
        self._conn.commit()

    def close(self) -> None:
        self._conn.close()

    def save_exchange(
        self,
        user_message_id: int,
        bot_message_id: int,
        user_content: str,
        assistant_content: str,
        channel_id: int,
    ) -> None:
        self._conn.execute(
            """
            INSERT OR REPLACE INTO exchanges
                (user_message_id, bot_message_id, user_content, assistant_content, channel_id, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (
                str(user_message_id),
                str(bot_message_id),
                user_content,
                assistant_content,
                str(channel_id),
                time.time(),
            ),
        )
        self._conn.commit()

    def get_by_user_id(self, message_id: int) -> sqlite3.Row | None:
        return self._conn.execute(
            "SELECT * FROM exchanges WHERE user_message_id = ?",
            (str(message_id),),
        ).fetchone()

    def get_by_bot_id(self, message_id: int) -> sqlite3.Row | None:
        return self._conn.execute(
            "SELECT * FROM exchanges WHERE bot_message_id = ?",
            (str(message_id),),
        ).fetchone()

    def get_channel_model(self, channel_id: int) -> str | None:
        row = self._conn.execute(
            "SELECT model FROM channel_settings WHERE channel_id = ?",
            (str(channel_id),),
        ).fetchone()
        return row["model"] if row else None

    def set_channel_model(self, channel_id: int, model: str) -> None:
        self._conn.execute(
            """
            INSERT INTO channel_settings (channel_id, model) VALUES (?, ?)
            ON CONFLICT(channel_id) DO UPDATE SET model = excluded.model
            """,
            (str(channel_id), model),
        )
        self._conn.commit()


async def collect_reply_chain(message: discord.Message) -> list[discord.Message]:
    """Walk reply references from newest to oldest, capped by MAX_CHAIN_DEPTH."""
    chain: list[discord.Message] = [message]
    current = message

    while len(chain) < config.MAX_CHAIN_DEPTH:
        ref = current.reference
        if ref is None or ref.message_id is None:
            break

        parent: discord.Message | None = None
        if isinstance(ref.resolved, discord.Message):
            parent = ref.resolved
        else:
            try:
                parent = await current.channel.fetch_message(ref.message_id)
            except discord.NotFound:
                break

        if parent.id in {m.id for m in chain}:
            break
        chain.append(parent)
        current = parent

    chain.reverse()
    return chain


def _find_in_chain(chain: list[discord.Message], message_id: int) -> discord.Message | None:
    for msg in chain:
        if msg.id == message_id:
            return msg
    return None


async def _user_content_from_row(
    row: sqlite3.Row,
    chain: list[discord.Message],
    channel: discord.abc.Messageable,
    session: aiohttp.ClientSession,
) -> ChatContent:
    user_id = int(row["user_message_id"])
    user_msg = _find_in_chain(chain, user_id)
    if user_msg is None:
        try:
            user_msg = await channel.fetch_message(user_id)
        except discord.HTTPException:
            user_msg = None
    if user_msg is not None:
        return await parts_for_message(user_msg, user_msg.content or "", session)
    return row["user_content"]


async def _message_to_turn(
    msg: discord.Message,
    bot_user_id: int,
    session: aiohttp.ClientSession,
) -> ChatMessage | None:
    has_attachments = bool(msg.attachments)
    content = (msg.content or "").strip()
    if not content and not has_attachments:
        return None
    if msg.author.id == bot_user_id:
        if not content:
            return None
        return {"role": "assistant", "content": content}
    parts = await parts_for_message(msg, content, session)
    return {"role": "user", "content": parts}


async def build_llm_messages(
    chain: list[discord.Message],
    store: HistoryStore,
    bot_user_id: int,
    current_content: str,
    system_prompt: str,
    session: aiohttp.ClientSession,
) -> list[ChatMessage]:
    """
    Build chat messages from a reply chain. Skips the last message in chain
    (the current prompt) and appends it explicitly at the end.
    """
    messages: list[ChatMessage] = []
    if system_prompt.strip():
        messages.append({"role": "system", "content": system_prompt.strip()})

    seen_pairs: set[str] = set()
    processed_ids: set[int] = set()
    channel = chain[-1].channel

    ancestors = chain[:-1] if len(chain) > 1 else []

    for msg in ancestors:
        if msg.id in processed_ids:
            continue
        processed_ids.add(msg.id)

        row = store.get_by_user_id(msg.id) or store.get_by_bot_id(msg.id)
        if row:
            pair_key = row["user_message_id"]
            if pair_key not in seen_pairs:
                user_content = await _user_content_from_row(row, chain, channel, session)
                messages.append({"role": "user", "content": user_content})
                messages.append({"role": "assistant", "content": row["assistant_content"]})
                seen_pairs.add(pair_key)
                processed_ids.add(int(row["user_message_id"]))
                processed_ids.add(int(row["bot_message_id"]))
            continue

        turn = await _message_to_turn(msg, bot_user_id, session)
        if turn:
            messages.append(turn)

    current_msg = chain[-1]
    current_parts = await parts_for_message(current_msg, current_content, session)
    messages.append({"role": "user", "content": current_parts})
    return _truncate_messages(messages)


def _content_chars(content: ChatContent) -> int:
    if isinstance(content, str):
        return len(content)
    total = 0
    for part in content:
        if not isinstance(part, dict):
            continue
        if part.get("type") == "text":
            total += len(str(part.get("text") or ""))
        else:
            total += 256
    return total


def _truncate_messages(messages: list[ChatMessage]) -> list[ChatMessage]:
    """Drop oldest non-system turns until under MAX_CONTEXT_CHARS."""
    if not messages:
        return messages

    system: list[ChatMessage] = []
    rest: list[ChatMessage] = []
    for m in messages:
        if m["role"] == "system" and not rest:
            system.append(m)
        else:
            rest.append(m)

    def total_chars(turns: list[ChatMessage]) -> int:
        return sum(_content_chars(t["content"]) for t in turns)

    while rest and total_chars(system + rest) > config.MAX_CONTEXT_CHARS:
        rest.pop(0)

    return system + rest
