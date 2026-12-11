# Start llama-swap (OpenAI proxy) on 127.0.0.1:9292.
# Discord bot should use LLM_BASE_URL=http://127.0.0.1:9292
#
#   powershell -File C:\Users\chuka\llama\start-llama-swap.ps1
#
# Unload a standalone llama-server on :8080 first if the GPU is full.

param(
    [string]$SwapExe = "C:\Users\chuka\llama\llama-swap.exe",
    [string]$Config = "C:\Users\chuka\local4ts\llama-swap.yaml",
    [string]$MediaPath = "D:\models\qwen-media",
    [string]$Listen = "127.0.0.1:9292"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $SwapExe)) {
    throw "llama-swap not found: $SwapExe. Download llama-swap_windows_amd64.zip from https://github.com/mostlygeek/llama-swap/releases"
}
if (-not (Test-Path -LiteralPath $Config)) { throw "config not found: $Config" }

$llamaServer = "C:\Users\chuka\llama\llama-server.exe"
if (-not (Test-Path -LiteralPath $llamaServer)) { throw "llama-server not found: $llamaServer" }

$llamaServerQwen4 = "C:\Users\chuka\llama-cpp-b13042\llama-server.exe"
if (-not (Test-Path -LiteralPath $llamaServerQwen4)) { throw "Qwen4 llama-server not found: $llamaServerQwen4" }

foreach ($w in @(
    "D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
    "D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf",
    "D:\models\Qwen4-35B-A3B-GGUF\mmproj-BF16.gguf"
)) {
    if (-not (Test-Path -LiteralPath $w)) { throw "Weights not found: $w" }
}

New-Item -ItemType Directory -Path $MediaPath -Force | Out-Null

Write-Host "llama-swap: http://$Listen"
Write-Host "config:     $Config"
Write-Host "Unload Ollama / a lone llama-server first if VRAM is full."

Start-Process -FilePath $SwapExe -ArgumentList @(
    "-config", $Config,
    "-listen", $Listen
) -WorkingDirectory "C:\Users\chuka\llama"

Write-Host "Waiting for llama-swap..."
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 1
    try {
        $null = Invoke-WebRequest -Uri "http://$Listen/v1/models" -UseBasicParsing -TimeoutSec 2
        $ok = $true
        break
    } catch { }
}
if (-not $ok) {
    Write-Host "Process started but /v1/models is not up yet. Check the llama-swap window."
} else {
    Write-Host "Ready. Model: qwen4 (35B-A3B IQ3 abliterated, ttl 0 / stay loaded)."
}
