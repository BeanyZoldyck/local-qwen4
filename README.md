# local4ts

Local **Qwen4-35B-A3B** stack on an **RTX 4070 Ti SUPER** (16 GB VRAM, ~32 GB RAM). llama.cpp + llama-swap only. Configs and scripts; **no GGUF weights**.

## Hardware and model

| | |
|---|---|
| GPU | NVIDIA GeForce RTX 4070 Ti SUPER, 16376 MiB |
| RAM | ~32 GB |
| Quant | Qwara Unsloth **UD-IQ3_XXS abliterated** (OrcaRouter Mix-33G rank-3) |
| Decode | ~122 tok/s short, ~126 on unseen prompts, ~95-97 tok/s at 24k ctx; `--load-mode mmap+mlock` (keeps the CPU experts resident, no extra RAM), MTP n-max 2, experts of layers 6-33 on CPU (`-ot ...=CPU`, keeps first/last 6 on GPU) + `--moe-cache-mib 5340` + `--spec-draft-n-ubatch 128` (GPU cache of hot CPU experts; ~600 MB below the point where WDDM starts spilling to sysmem, at 600 MB headroom), `-ub 1024` |
| Context | 262144, `-np 1`, q5_1 KV (draft KV stays f16: quantizing it slows long-ctx decode ~2.5x), hybrid attn |

Weights stay on disk (not in git):

- `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf`
- `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf` (engram)
- `D:\models\Qwen4-35B-A3B-GGUF\mmproj-BF16.gguf`

llama-server: `C:\Users\chuka\llama-cpp-b13042\llama-server.exe` (Qwen4 MoE). ffmpeg: `C:\Users\chuka\Documents\ffmpeg\bin`.

## Start

Idle **TTL is 1800s** (30 min). Edit `ttl` in `llama-swap.yaml` if you want it longer.

```powershell
powershell -File C:\Users\chuka\llama\start-llama-swap.ps1
```

That script reads **this repo’s** `llama-swap.yaml`. Do not start Ollama at the same time.

## Endpoints

- OpenAI: `http://127.0.0.1:9292/v1`
- Model id: `qwen4`
- Pi: `pi/models.json` (copy into `~/.pi/agent/models.json`)
- Discord bot source is `discord/` (start with `discord\run-bot.bat`). `C:\Users\chuka\discord-ollama-bot` is a junction to that folder. `.env` stays untracked.

## Video

```powershell
powershell -File C:\Users\chuka\local4ts\llama\infer-video.ps1 -Server -Video "D:\clip.mp4"
```

Pi video needs `npm:pi-video` and ffmpeg on PATH. Pi `input` must stay `["text","image"]` on 0.74.x (no `"video"` in the array).

## Do not

- 4-bit / NVFP4 / DFlash2 on this Ada card as a drop-in (VRAM + runtime)
- `--lora` Cyber adapter onto the Qwara abliterated GGUF
- Commit GGUFs, Discord tokens, or llama.cpp binaries
