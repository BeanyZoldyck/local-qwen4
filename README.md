# local4ts

Local **Qwen4-35B-A3B** stack on an **RTX 4070 Ti SUPER** (16 GB VRAM, ~32 GB RAM). llama.cpp + llama-swap only. Configs and scripts; **no GGUF weights**.

## Hardware and model

| | |
|---|---|
| GPU | NVIDIA GeForce RTX 4070 Ti SUPER, 16376 MiB |
| RAM | ~32 GB |
| Quant | Qwara Unsloth **UD-IQ3_XXS abliterated** (OrcaRouter Mix-33G rank-3) |
| Decode | ~120 tok/s short and on unseen prompts, ~105 tok/s at 24k ctx (pp ~1600 tok/s); llama.cpp b13171, `--load-mode mmap+mlock` (keeps the CPU experts resident, no extra RAM), MTP n-max 2, experts of layers 6-33 on CPU (`-ot ...=CPU`, keeps first/last 6 on GPU) + `--moe-cache-mib 4730` + `--spec-draft-n-ubatch 128` (GPU cache of hot CPU experts; ~300 MB below the point where WDDM starts spilling to sysmem; at 5030 the 24k prefill spilled some days and dropped to ~380 tok/s), `-ub 1024` |
| Context | 262144, `-np 1`, q8_0 KV (q8_0 has a compiled FlashAttention vector kernel; q5_1 is converted to f16 every step, ~9% slower decode at 24k ctx. Draft KV stays f16: quantizing it slows long-ctx decode ~2.5x), hybrid attn |

Weights stay on disk (not in git):

- `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf`
- `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf` (engram)
- `D:\models\Qwen4-35B-A3B-GGUF\mmproj-BF16.gguf`

llama-server: `C:\Users\chuka\llama-cpp-b13171\llama-server.exe` (Qwen4 MoE). ffmpeg: `C:\Users\chuka\Documents\ffmpeg\bin`.

## Start

Idle **TTL is 1800s** (30 min). Edit `ttl` in `llama-swap.yaml` if you want it longer.

```powershell
powershell -File C:\Users\chuka\llama\start-llama-swap.ps1
```

That script reads **this repo’s** `llama-swap.yaml`. Do not start Ollama at the same time.

RAM is the tight resource: llama-server needs ~20-22 GB resident (CPU experts + the 11 GB per-layer embedding table) out of 32 GB. `--cache-ram 1024` caps llama.cpp's RAM prompt cache (default 8 GB), which otherwise grows ~4 GB within a few long requests. When available RAM falls to ~1-2 GB, weights get re-read from the SSD every token and decode drops to ~20 tok/s. Keep other GPU users off the card too (e.g. faster-whisper on CUDA took ~2 GB of VRAM and pushed llama-server into sysmem spill).

After stopping llama-server, wait ~45 s before the next load. A server started within seconds of the previous one decodes ~5% slower (~119 vs ~126 tok/s, same tokens) for its whole life; 4/4 loads after a 45 s gap were fast.

## Performance left on the table

Skipped for ergonomics:

- **CUDA 13.5 build of llama.cpp** (`llama-b13171-bin-win-cuda-13.5-x64.zip`, same release as the CUDA 12.4 build in use). It needs NVIDIA driver 580+; this machine stays on 560.94 (CUDA 12.6) to avoid a driver update. Untested, so the gain is unknown.
- **The OS: Windows 10 Enterprise LTSC 2021** instead of Linux. Under Windows' WDDM driver model only ~15.1 GB of the 16 GB VRAM is free to llama.cpp (15089 of 16375 MiB), so less of the expert cache fits on the GPU. VRAM overflow also falls back to slow system memory silently instead of failing (the "spill cliff" that the cache sizes above stay clear of), and the desktop shares the card. A headless Linux install would likely run faster; that is untested, so the gain is unknown.

## Endpoints

- OpenAI: `http://127.0.0.1:9292/v1`
- Model id: `qwen4`
- Pi: `pi/models.json` (copy into `~/.pi/agent/models.json`)
- Discord bot source is `discord/` (start with `discord\run-bot.bat`). `C:\Users\chuka\discord-ollama-bot` is a junction to that folder. `.env` stays untracked.

## Video

```powershell
powershell -File C:\Users\chuka\local4ts\llama\infer-video.ps1 -Server -Video "D:\clip.mp4"
```

Pi video needs `npm:pi-video` and ffmpeg on PATH. Pi `input` must stay `["text","image"]` (checked on Pi 1.9.1): the models.json schema allows only those two, and adding `"video"` fails validation and drops the whole llama-swap provider. pi-video works around that by checking the endpoint's `/models` response for video support and attaching the video itself. pi-video needs Pi 1.x and Node >= 22.19 (this machine: Pi 1.9.1, Node 22.24).

## Do not

- 4-bit / NVFP4 / DFlash2 on this Ada card as a drop-in (VRAM + runtime)
- `--lora` Cyber adapter onto the Qwara abliterated GGUF
- Commit GGUFs, Discord tokens, or llama.cpp binaries
