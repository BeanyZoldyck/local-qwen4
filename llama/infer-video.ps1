# NVENC-shrink a clip, then llama-mtmd-cli (or the always-on llama-swap proxy).
# Default ubatch is 512; Qwen video chunks can be ~720 tokens and abort with
# "failed to find a memory slot for batch of size 720".
# A long clip also emits 100+ mtmd chunks and blows 16k context around chunk 45.
#
#   powershell -File C:\Users\chuka\llama\infer-video.ps1 -Video "D:\clip.mp4"
#   powershell -File C:\Users\chuka\llama\infer-video.ps1 -Video "D:\clip.mp4" -Fast
#   powershell -File C:\Users\chuka\llama\start-llama-swap.ps1
#   powershell -File C:\Users\chuka\llama\infer-video.ps1 -Server -Video "D:\clip.mp4" -Prompt "Who is on screen?"

param(
    [Parameter(Mandatory = $true)]
    [string]$Video,

    [Parameter(Mandatory = $false)]
    [Alias("p")]
    [string]$Prompt = "Describe what's happening in this video.",

    [Alias("IQ2")]
    [switch]$Fast,

    [switch]$Server,
    [int]$Port = 9292,
    # llama-swap model name (see llama-swap.yaml)
    [string]$ModelId = "qwen4",
    [string]$MediaPath = "D:\models\qwen-media",

    [string]$Model = "D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
    [string]$Mmproj = "D:\models\Qwen4-35B-A3B-GGUF\mmproj-BF16.gguf",
    [string]$Ffmpeg = "C:\Users\chuka\Documents\ffmpeg\bin\ffmpeg.exe",
    [string]$Cli = "C:\Users\chuka\llama\llama-mtmd-cli.exe",
    [double]$Fps = 2,
    [int]$Width = 448,
    [int]$Cq = 32,
    [int]$Ctx = 65536,
    [int]$GpuLayers = 99,
    [int]$Ubatch = 2048,
    [int]$Batch = 2048,
    [int]$ImageMaxTokens = 256,
    [int]$MaxFrames = 48
)

$ErrorActionPreference = "Stop"
if ($Fast -and -not $PSBoundParameters.ContainsKey("Model")) {
    $Model = "D:\models\Qwen4-35B-A3B-GGUF\UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf"
}
if (-not (Test-Path -LiteralPath $Video)) { throw "Video not found: $Video" }
if (-not (Test-Path -LiteralPath $Ffmpeg)) { throw "ffmpeg not found: $Ffmpeg" }
$useServer = [bool]$Server
if ($useServer) {
    New-Item -ItemType Directory -Path $MediaPath -Force | Out-Null
    if ($Fast -and -not $PSBoundParameters.ContainsKey("ModelId")) {
        $ModelId = "qwen4"
    }
} else {
    if (-not (Test-Path -LiteralPath $Model)) { throw "Weights not found: $Model" }
    if (-not (Test-Path -LiteralPath $Mmproj)) { throw "mmproj not found: $Mmproj" }
    if (-not (Test-Path -LiteralPath $Cli)) { throw "llama-mtmd-cli not found: $Cli" }
}

$clipName = "infer-" + [guid]::NewGuid().ToString("n") + ".mp4"
if ($useServer) {
    $work = Join-Path $MediaPath $clipName
} else {
    $work = Join-Path $env:TEMP $clipName
}

function Invoke-Nvenc {
    param([string[]]$ExtraIn)
    # fps then hard cap frame count so mtmd does not emit 100+ chunks into 16k ctx
    & $Ffmpeg -y -hide_banner -loglevel error @ExtraIn -i $Video -an `
        -vf "fps=$Fps,scale=${Width}:-2" `
        -frames:v $MaxFrames `
        -c:v h264_nvenc -preset p4 -rc constqp -qp $Cq `
        -movflags +faststart $work
    return $LASTEXITCODE
}

Write-Host "NVENC $Fps fps, width $Width, qp $Cq, max $MaxFrames frames"
$code = Invoke-Nvenc -ExtraIn @("-hwaccel", "cuda")
if ($code -ne 0) {
    Write-Host "CUDA decode failed, NVENC encode only..."
    $code = Invoke-Nvenc -ExtraIn @()
}
if ($code -ne 0 -or -not (Test-Path -LiteralPath $work)) {
    throw "ffmpeg/NVENC failed"
}

$inSize = (Get-Item -LiteralPath $Video).Length
$outSize = (Get-Item -LiteralPath $work).Length
Write-Host ("{0:N1} MB -> {1:N1} MB" -f ($inSize / 1MB), ($outSize / 1MB))
Write-Host "Prompt: $Prompt"
if ($useServer) {
    Write-Host "llama-swap: http://127.0.0.1:$Port  model=$ModelId  file://$clipName"
} else {
    Write-Host "Weights: $Model"
    Write-Host "llama-mtmd-cli -c $Ctx -b $Batch -ub $Ubatch --image-max-tokens $ImageMaxTokens"
}

try {
    if ($useServer) {
        $body = @{
            model   = $ModelId
            messages = @(
                @{
                    role    = "user"
                    content = @(
                        @{ type = "text"; text = $Prompt }
                        @{ type = "image_url"; image_url = @{ url = "file://$clipName" } }
                    )
                }
            )
            stream                = $false
            chat_template_kwargs  = @{ enable_thinking = $false }
        } | ConvertTo-Json -Depth 8
        $r = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/v1/chat/completions" -Method Post -Body $body -ContentType "application/json; charset=utf-8"
        $text = $r.choices[0].message.content
        if (-not $text) { $text = $r.choices[0].message.reasoning_content }
        Write-Host $text
        if ($r.usage) {
            Write-Host ("usage prompt={0} completion={1}" -f $r.usage.prompt_tokens, $r.usage.completion_tokens)
        }
    } else {
        & $Cli @(
            "-m", $Model,
            "--mmproj", $Mmproj,
            "--image", $work,
            "--video-fps", "$Fps",
            "--video-ffmpeg-dir", (Split-Path $Ffmpeg),
            "--image-max-tokens", "$ImageMaxTokens",
            "-c", "$Ctx",
            "-b", "$Batch",
            "-ub", "$Ubatch",
            "-ngl", "$GpuLayers",
            "-fa", "on",
            "-ctk", "q8_0",
            "-ctv", "q8_0",
            "-fit", "on",
            "-p", $Prompt
        )
        if ($LASTEXITCODE -ne 0) { throw "llama-mtmd-cli exit $LASTEXITCODE" }
    }
}
finally {
    Remove-Item -LiteralPath $work -Force -ErrorAction SilentlyContinue
}
