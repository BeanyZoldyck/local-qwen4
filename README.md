# local-qwen4

Local **Qwen4-35B-A3B** stack on an **RTX 4070 Ti SUPER** (16 GB VRAM, ~32 GB RAM). llama.cpp + llama-swap only. Configs and scripts; **no GGUF weights**.

<p align="center">
  <a href="media/pi-qwen4-demo.mp4"><img src="media/pi-qwen4-demo.gif" width="800" alt="Pi coding agent on local Qwen4 writes a sqlite todo app, runs it, and llama-server reports 134.4 tok/s generation"></a>
</p>

Pi 1.9.1 → llama-swap → Qwen4-35B-A3B IQ3_XXS + MTP on one RTX 4070 Ti SUPER: writes a todo app, runs it, **134.4 tok/s** generation. [Full-quality mp4](media/pi-qwen4-demo.mp4).

## Try it

Clone this exact setup on your own machine (Windows, NVIDIA GPU with 16 GB, 32 GB RAM). You need three things on disk:

1. **The model folder**: the Qwen4-35B-A3B GGUF from [Hardware and model](#hardware-and-model) (single file or split `-00001-of-0000N`, in any subfolder) plus its `mmproj*.gguf` vision encoder.
2. **The llama folder**: a llama.cpp Windows **CUDA** release, build 13171 or newer (`llama-bXXXXX-bin-win-cuda-12.4-x64.zip` plus the matching `cudart` zip, extracted together). Put `llama-server.exe` and `llama-swap.exe` ([llama-swap releases](https://github.com/mostlygeek/llama-swap/releases), `windows_amd64`) in it.
3. Optional: ffmpeg on PATH for video input.

Then point the repo at them:

```powershell
git clone https://github.com/BeanyZoldyck/local-qwen4.git
cd local-qwen4
powershell -ExecutionPolicy Bypass -File setup.ps1 -ModelDir D:\models\Qwen4-35B-A3B-GGUF -LlamaDir C:\llama-cpp-b13171 -Pi -Start
```

`setup.ps1` finds the GGUF, mmproj, `llama-server.exe` and `llama-swap.exe`, checks the llama.cpp build, GPU and RAM, and writes `llama-swap.local.yaml` (gitignored): the committed `llama-swap.yaml` with your paths swapped in and every tuning flag unchanged. `-Pi` adds the three models to Pi's `models.json` (your other providers are kept; the old file is saved as `models.json.bak`). `-Start` launches llama-swap on `http://127.0.0.1:9292/v1`. From then on `llama\start-llama-swap.ps1` picks up the local config by itself.

Other options: `-SwapExe` (llama-swap elsewhere), `-MediaDir` (folder llama-server may read images/videos from; default `<ModelDir>\media`), `-FfmpegDir`, and `-Model` / `-Mmproj` when the folder holds more than one.

First request loads the model (~1 min). Check the speed with `python bench\diverse.py` (expect ~125 tok/s on `qwen4`; see [Benchmarks](#benchmarks-what-to-expect)). On a card with less free VRAM, or with other GPU apps open, use `qwen4-stable` ([Variants](#variants)).

## Hardware and model

| | |
|---|---|
| GPU | NVIDIA GeForce RTX 4070 Ti SUPER, 16376 MiB |
| RAM | ~32 GB |
| Quant | Qwara Unsloth **UD-IQ3_XXS abliterated** (OrcaRouter Mix-33G rank-3) |
| Decode | ~125 tok/s on unseen prompts, ~105-110 tok/s at 24k ctx (pp ~1600 tok/s) on a good load; see [Benchmarks](#benchmarks-what-to-expect). llama.cpp b13171, `--load-mode mmap+mlock` (keeps the CPU experts resident, no extra RAM), MTP n-max 2, experts of layers 6-33 on CPU (`-ot ...=CPU`, keeps first/last 6 on GPU) + `--moe-cache-mib 4730` + `--spec-draft-n-ubatch 128` (GPU cache of hot CPU experts), `-ub 1024`. This asks for ~2.7 GB more GPU memory than Windows leaves free, so WDDM spills that much into system RAM; speed depends on which buffers it spills (see below) |
| Context | 262144, `-np 1`, q8_0 KV (q8_0 has a compiled FlashAttention vector kernel; q5_1 is converted to f16 every step, ~9% slower decode at 24k ctx. Draft KV stays f16: quantizing it slows long-ctx decode ~2.5x), hybrid attn |

Weights stay on disk (not in git):

- `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf`
- `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf` (engram)
- `D:\models\Qwen4-35B-A3B-GGUF\mmproj-BF16.gguf`

llama-server: `%USERPROFILE%\llama-cpp-b13171\llama-server.exe` (Qwen4 MoE). ffmpeg: `%USERPROFILE%\Documents\ffmpeg\bin`.

## Start

Idle **TTL is 1800s** (30 min). Edit `ttl` in `llama-swap.yaml` if you want it longer.

```powershell
powershell -File llama\start-llama-swap.ps1
```

That script reads `llama-swap.local.yaml` if `setup.ps1` wrote one, else **this repo’s** `llama-swap.yaml`. Do not start Ollama at the same time.

## Variants

Pick one with the request's `model` field (Pi: `/model`). Only one is loaded at a time; asking for another unloads the current one. Free these resources before loading:

| Model id | Decode (DIVERSE) | Image+video | VRAM | System RAM | Notes |
|---|---|---|---|---|---|
| `qwen4` | ~126 tok/s (74 on a bad load) | 23.6 s | whole card (15.6 GB) + 2.8 GB spilled into RAM | ~21.7 GB | Fastest when Windows spills cold buffers; default for the Discord bot and Pi |
| `qwen4-stable` | ~102 tok/s | 10.8 s | whole card (15.6 GB), no spill | ~19.4 GB | Steady speed, fastest image/video |
| `qwen4-stable-cpuvision` | ~108 tok/s | 43 s | 15.2 GB, no spill | ~20.3 GB | Steady speed, vision encoder on CPU |

RAM is the bigger requirement, not only VRAM: every variant keeps ~9.5 GB of CPU-side experts plus the 11 GB per-layer embedding table in system RAM, and `qwen4`'s VRAM spill adds ~2.3 GB more. All three fill the GPU, so close other GPU users (e.g. faster-whisper on CUDA) first. Switching variants restarts llama-server immediately, which can land in the ~5% slower start described below; reload after ~45 s if speed matters.

RAM is the tight resource: llama-server needs ~20-22 GB resident (CPU experts + the 11 GB per-layer embedding table) out of 32 GB. `--cache-ram 1024` caps llama.cpp's RAM prompt cache (default 8 GB), which otherwise grows ~4 GB within a few long requests. When available RAM falls to ~1-2 GB, weights get re-read from the SSD every token and decode drops to ~20 tok/s. Keep other GPU users off the card too (e.g. faster-whisper on CUDA took ~2 GB of VRAM and pushed llama-server into sysmem spill).

After stopping llama-server, wait ~45 s before the next load. A server started within seconds of the previous one decodes ~5% slower (~119 vs ~126 tok/s, same tokens) for its whole life; 4/4 loads after a 45 s gap were fast.

## Benchmarks (what to expect)

All numbers are tok/s on this machine (RTX 4070 Ti SUPER, i5-13600KF, 32 GB, Windows 10 LTSC), measured 2026-12-11 on a fresh load with nothing else on the GPU and ~4 GB RAM free. Run-to-run noise is ~±1 tok/s for DIVERSE and ~±5 tok/s for LONG tg.

### Tests

Scripts are in `bench/` (default URL `http://127.0.0.1:9292/v1/chat/completions`, pass another as the first argument):

| Test | Script | Measures |
|---|---|---|
| DIVERSE | `python bench/diverse.py` | Mean decode tok/s over 8 different prompts (translation, SQL, proof, Rust, essay, explainer, sonnet, meal plan), 384 tokens each, no thinking. The headline number: MTP draft acceptance varies by prompt, so one prompt over-reports. |
| SHORT | `python bench/short_long.py` | Mean decode tok/s over 3 prompts, 512 tokens each |
| LONG tg / pp | (same run as SHORT) | Decode (tg) and prompt processing (pp) for a fresh random 24k-token document plus a question, 384 tokens out |
| Image+video | `python bench/media.py IMAGE.png VIDEO.mp4` | Wall time for a 1080p image (282 prompt tokens) plus a short clip from `--media-path` (4685 prompt tokens), 80 tokens out each |

### Live config

| DIVERSE | SHORT | LONG tg | LONG pp | Image+video | Spilled to system RAM |
|---|---|---|---|---|---|
| 126 | 119 | 105-110 | ~1570-1600 | 23.6 s | ~2.7 GB |

That is a good load. Because the config overflows VRAM, Windows picks which buffers go to system RAM; the same config has also measured **74** (hot buffers spilled) and **18** (RAM nearly full, weights re-read from SSD every token). Reloading the model usually restores it. After a video or other long prompt, DIVERSE is ~2-7% lower until the expert cache refills.

### Vision encoder on CPU vs expert cache size

Everything else as the live config; "spill" is llama-server's shared (system RAM) GPU memory after the run, ~0.3 GB of which is normal host-visible buffers.

| Vision encoder | `--moe-cache-mib` | DIVERSE | SHORT | LONG tg | LONG pp | Image+video | DIVERSE after media | Spill |
|---|---|---|---|---|---|---|---|---|
| GPU (live) | 4730 | **126.2** | 118.8 | **110.6** | 1570 | 23.6 s | 124.2 | 2.76 GB |
| CPU (`--no-mmproj-offload`) | 4730 | 125.3 | 118.2 | 104.2 | 1528 | 42.3 s | 122.0 | 1.90 GB |
| CPU | 3730 | 114.9 | 108.5 | 95.9 | 1644 | 42.7 s | 117.6 | 0.86 GB |
| CPU | 2730 | 108.5 | 104.4 | 104.4 | **1967** | 43.1 s | 110.3 | none |
| CPU | 1730 | 91.1 | 83.4 | 80.7 | 1880 | 43.6 s | 93.2 | none |
| GPU | 2230 | 101.8 | 96.7 | 87.7 | 1908 | **10.8 s** | 102.2 | none |

The vision encoder on CPU frees ~0.9 GB of VRAM but makes image+video ~2x slower (and ~4x slower than GPU without spill). The largest spill-free configs are CPU vision + cache 2730 (~14% slower decode) and GPU vision + cache 2230 (~19% slower decode, fastest media).

### How the live config got here

| Step | DIVERSE | LONG tg |
|---|---|---|
| Original (b13042, all experts on GPU and spilling, `-ub 2048`, q8_0 KV, MTP n-max 3) | ~41 | <30 |
| First 18 layers' experts on CPU (`-ncmoe 18`) | ~65 | 57 |
| q5_1 KV, `-ncmoe 14` | ~76 | 65 |
| GPU cache of hot CPU experts (`--moe-cache-mib`), 28 layers on CPU | ~111 | |
| Middle 28 layers (6-33) on CPU instead of first 28, cache 5340, MTP n-max 2 | ~119 | ~98 |
| `--load-mode mmap+mlock` | ~126 | ~96 |
| llama.cpp b13171 + q8_0 KV (native FlashAttention kernel), cache 5030 | ~124 | ~105 |
| Cache 4730 (24k pp spilled at 5030: ~380 tok/s) | ~124 | ~106 |
| `--cache-ram 1024` (same speed, ~2 GB more free RAM) | ~125 | ~106 |

### Tested and rejected

| Change | Result |
|---|---|
| q4_0 KV (b13171, cache 6310) | 132 DIVERSE, 104 LONG tg: faster, rejected for quality |
| q5_1 KV on b13171 | 128 DIVERSE but 89 LONG tg (no native FlashAttention kernel) |
| f8_e4m3 KV | Not supported for this architecture |
| Quantized draft (MTP) KV | Long-ctx decode ~2.5x slower |
| MTP n-max 1 / 3 / 4 | 107 / 116 / slower vs 126 at n-max 2 |
| `-ub 2048` (cache 4530) | pp ~1990 but DIVERSE 118 vs 128 |
| Threads 12 / 16, P-core-only, strict pinning, one thread per physical core | No change beyond the start-order effect above |
| `--spec-draft-p-split` 0 / 0.3, `--no-spec-draft-backend-sampling`, `GGML_CUDA_GRAPH_OPT=1` | Same as default within noise |
| Experts of 26 or 30 layers on CPU (cache resized) | Same as 28 within noise |
| ngram-mod speculation on top of MTP, `--poll`, `--prio 2`, `--no-host` | No gain |
| llama-swap vs llama-server direct | 74.3 vs 74.3 tok/s, 0.6 ms more per request: the proxy is free |

### Pi agent

A Pi tool-call loop (run tests, fix a bug, rerun; 4-8 turns) spends ~90% of its time in the model, ~3% running tools, and the rest in Pi itself (~1 s startup, milliseconds per turn). The prompt cache hits every turn (Pi's system prompt and tools are ~1.8k tokens). Pi startup time:

| Runtime | Pi 0.74.2 | Pi 1.9.1 |
|---|---|---|
| Node 22.14 | 930 ms | does not start |
| Node 24.24 | 790 ms | 420 ms |
| Bun 1.4.5 | 535 ms | 410 ms |
| Deno 2.9.9 | 730 ms | does not start |

Pi 1.9.1 on Node 22.24 is installed. Bun or Deno would not speed up tool calls.

## Performance left on the table

Skipped for ergonomics:

- **CUDA 13.5 build of llama.cpp** (`llama-b13171-bin-win-cuda-13.5-x64.zip`, same release as the CUDA 12.4 build in use). It needs NVIDIA driver 580+; this machine stays on 560.94 (CUDA 12.6) to avoid a driver update. Untested, so the gain is unknown.
- **The OS: Windows 10 Enterprise LTSC 2021** instead of Linux. Under Windows' WDDM driver model only ~15.1 GB of the 16 GB VRAM is free to llama.cpp (15089 of 16375 MiB), so less of the expert cache fits on the GPU. VRAM overflow also falls back to slow system memory silently instead of failing (the current config overflows by ~2.7 GB), and the desktop shares the card (`dwm` holds ~1 GB). A headless Linux install would likely run faster; that is untested, so the gain is unknown.

## Endpoints

- OpenAI: `http://127.0.0.1:9292/v1`
- Model ids: `qwen4`, `qwen4-stable`, `qwen4-stable-cpuvision` (see [Variants](#variants))
- Pi: `pi/models.json` (copy into `~/.pi/agent/models.json`)
- Discord bot source is `discord/` (start with `discord\run-bot.bat`). `.env` stays untracked.

## Video

```powershell
powershell -File llama\infer-video.ps1 -Server -Video "D:\clip.mp4"
```

Pi video needs `npm:pi-video` and ffmpeg on PATH. Pi `input` must stay `["text","image"]` (checked on Pi 1.9.1): the models.json schema allows only those two, and adding `"video"` fails validation and drops the whole llama-swap provider. pi-video works around that by checking the endpoint's `/models` response for video support and attaching the video itself. pi-video needs Pi 1.x and Node >= 22.19 (this machine: Pi 1.9.1, Node 22.24).

## Do not

- 4-bit / NVFP4 / DFlash2 on this Ada card as a drop-in (VRAM + runtime)
- `--lora` Cyber adapter onto the Qwara abliterated GGUF
- Commit GGUFs, Discord tokens, or llama.cpp binaries
