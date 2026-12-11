# Keep Qwen 3.8 + mmproj loaded. Pair with infer-video.ps1 -Server.
#
#   powershell -File C:\Users\chuka\llama\start-video-server.ps1
#   powershell -File C:\Users\chuka\llama\start-video-server.ps1 -Fast
#
# Then:
#   powershell -File C:\Users\chuka\llama\infer-video.ps1 -Server -Video "D:\clip.mp4"

param(
    [switch]$Fast,
    [string]$Model = "D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
    [string]$Mmproj = "D:\models\Qwen4-35B-A3B-GGUF\mmproj-BF16.gguf",
    [string]$LlamaServer = "C:\Users\chuka\llama-cpp-b13042\llama-server.exe",
    [string]$FfmpegDir = "C:\Users\chuka\Documents\ffmpeg\bin",
    [string]$MediaPath = "D:\models\qwen-media",
    [string]$HostAddr = "127.0.0.1",
    [int]$Port = 8080,
    [double]$Fps = 2,
    [int]$Ctx = 65536,
    [int]$GpuLayers = 99,
    [int]$Ubatch = 2048,
    [int]$Batch = 2048,
    [int]$ImageMaxTokens = 256
)

$ErrorActionPreference = "Stop"
if ($Fast -and -not $PSBoundParameters.ContainsKey("Model")) {
    $Model = "D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf"
}
if (-not (Test-Path -LiteralPath $LlamaServer)) { throw "llama-server not found: $LlamaServer" }
if (-not (Test-Path -LiteralPath $Model)) { throw "Weights not found: $Model" }
if (-not (Test-Path -LiteralPath $Mmproj)) { throw "mmproj not found: $Mmproj" }

New-Item -ItemType Directory -Path $MediaPath -Force | Out-Null
$mediaFull = (Resolve-Path $MediaPath).Path
if (-not $mediaFull.EndsWith("\")) { $mediaFull += "\" }

Write-Host "Weights: $Model"
Write-Host "Media path (file://): $mediaFull"
Write-Host "http://${HostAddr}:$Port"
Write-Host "Unload Ollama first if the GPU is full."

$llamaArgs = @(
    "-m", $Model,
    "--mmproj", $Mmproj,
    "--media-path", $mediaFull,
    "--video-fps", "$Fps",
    "--video-ffmpeg-dir", $FfmpegDir,
    "--image-max-tokens", "$ImageMaxTokens",
    "-c", "$Ctx",
    "-b", "$Batch",
    "-ub", "$Ubatch",
    "-ngl", "$GpuLayers",
    "-fa", "on",
    "-ctk", "q8_0",
    "-ctv", "q8_0",
    "-fit", "on",
    "--host", $HostAddr,
    "--port", "$Port"
)

Start-Process -FilePath $LlamaServer -ArgumentList $llamaArgs -WorkingDirectory "C:\Users\chuka\llama"
Write-Host "Waiting for server..."
$ok = $false
for ($i = 0; $i -lt 90; $i++) {
    Start-Sleep -Seconds 2
    try {
        $null = Invoke-RestMethod -Uri "http://${HostAddr}:$Port/health" -TimeoutSec 2
        $ok = $true
        break
    } catch {
        try {
            $null = Invoke-WebRequest -Uri "http://${HostAddr}:$Port/v1/models" -UseBasicParsing -TimeoutSec 2
            $ok = $true
            break
        } catch { }
    }
}
if (-not $ok) {
    Write-Host "Server process started but /health not up yet. Check the llama-server window."
} else {
    Write-Host "Ready."
}
