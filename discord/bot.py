import logging
import sys

import aiohttp
import discord

import config
from commands import InputKind, handle_command, parse_input
from history import HistoryStore, build_llm_messages, collect_reply_chain
from ollama_client import LLMError, chat, chunk_message

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
log = logging.getLogger("discord-llm-bot")

intents = discord.Intents.default()
intents.message_content = True
intents.guilds = True

store = HistoryStore()


class LLMBot(discord.Client):
    async def on_ready(self) -> None:
        log.info("Logged in as %s (id=%s)", self.user, self.user.id if self.user else "?")
        log.info("Listening on channels %s", sorted(config.ALLOWED_CHANNEL_IDS))

    async def on_message(self, message: discord.Message) -> None:
        if message.author.bot:
            return
        if message.channel.id not in config.ALLOWED_CHANNEL_IDS:
            return
        if config.ALLOWED_GUILD_ID and message.guild:
            if message.guild.id != config.ALLOWED_GUILD_ID:
                return

        content = message.content or ""
        if not content.strip() and not message.attachments:
            return

        parsed = parse_input(content)

        if parsed.kind == InputKind.COMMAND:
            latency_ms = round(self.latency * 1000, 2) if self.latency else None
            reply = await handle_command(
                parsed,
                message.channel.id,
                store,
                latency_ms=latency_ms,
            )
            await message.reply(reply, mention_author=False)
            return

        prompt = parsed.content.strip()
        if not prompt and not message.attachments:
            return

        model = config.resolve_model(
            message.channel.id,
            store.get_channel_model(message.channel.id),
        )

        try:
            chain = await collect_reply_chain(message)
            async with aiohttp.ClientSession() as session:
                llm_messages = await build_llm_messages(
                    chain,
                    store,
                    self.user.id if self.user else 0,
                    prompt,
                    config.SYSTEM_PROMPT,
                    session,
                )
        except Exception as e:
            log.exception("Failed to build message history")
            await message.reply(f"Could not build chat history: {e}", mention_author=False)
            return

        placeholder = await message.reply(config.THINKING_MESSAGE, mention_author=False)
        response_text: str | None = None
        try:
            async with message.channel.typing():
                response_text = await chat(llm_messages, model=model)
        except LLMError as e:
            try:
                await placeholder.edit(content=f"LLM error: {e}"[: config.MAX_DISCORD_MESSAGE])
            except discord.HTTPException:
                await message.reply(f"LLM error: {e}", mention_author=False)
            return

        chunks = chunk_message(response_text)
        try:
            await placeholder.edit(content=chunks[0])
        except discord.HTTPException as e:
            log.warning("Failed to edit thinking message: %s", e)
            placeholder = await message.reply(chunks[0], mention_author=False)

        for extra in chunks[1:]:
            await message.channel.send(extra)

        store.save_exchange(
            user_message_id=message.id,
            bot_message_id=placeholder.id,
            user_content=prompt or "(attachment)",
            assistant_content=response_text,
            channel_id=message.channel.id,
        )


def main() -> None:
    try:
        client = LLMBot(intents=intents)
        client.run(config.DISCORD_TOKEN, log_handler=None)
    except ValueError as e:
        log.error("%s", e)
        log.error("Copy .env.example to .env and fill in your values.")
        sys.exit(1)
    finally:
        store.close()


if __name__ == "__main__":
    main()
