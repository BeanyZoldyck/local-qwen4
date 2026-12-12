# One-time setup: point this repo's tuned llama-swap config at your own model and llama.cpp folders.
#
#   powershell -ExecutionPolicy Bypass -File setup.ps1 -ModelDir D:\models\Qwen4-35B-A3B-GGUF -LlamaDir C:\llama-cpp-b13171
#   powershell -ExecutionPolicy Bypass -File setup.ps1 -ModelDir ... -LlamaDir ... -Pi -Start
#
# Writes llama-swap.local.yaml (gitignored): llama-swap.yaml with your paths swapped in and every
# tuning flag unchanged. llama\start-llama-swap.ps1 uses it automatically when it exists.
#
#   -ModelDir   folder with the Qwen4-35B-A3B GGUF (single file or split *-00001-of-0000N.gguf,
#               subfolders are searched) and an mmproj*.gguf
#   -LlamaDir   llama.cpp Windows CUDA release folder containing llama-server.exe (build 13171+)
#   -SwapExe    llama-swap.exe; default: in LlamaDir, in %USERPROFILE%\llama, or on PATH
#   -MediaDir   folder llama-server may read images/videos from; default: <ModelDir>\media
#   -FfmpegDir  folder with ffmpeg.exe for video input; default: from PATH (video is off without it)
#   -Model / -Mmproj  pick a file when the folder holds more than one
#   -Pi         add the llama-swap provider (qwen4, qwen4-stable, qwen4-stable-cpuvision) to Pi's models.json
#   -Start      start llama-swap afterwards

param(
    [Parameter(Mandatory = $true)][string]$ModelDir,
    [Parameter(Mandatory = $true)][string]$LlamaDir,
    [string]$SwapExe = "",
    [string]$MediaDir = "",
    [string]$FfmpegDir = "",
    [string]$Model = "",
    [string]$Mmproj = "",
    [switch]$Pi,
    [switch]$Start
)

$ErrorActionPreference = "Stop"
$repo = $PSScriptRoot
$utf8 = New-Object System.Text.UTF8Encoding $false

function Resolve-Dir([string]$p, [string]$what) {
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { throw "$what folder not found: $p" }
    return (Resolve-Path -LiteralPath $p).ProviderPath.TrimEnd('\')
}
function Pick([object[]]$files, [string]$want, [string]$what, [string]$flag) {
    if ($want) { $files = @($files | Where-Object { $_.FullName -eq $want -or $_.Name -eq $want -or $_.FullName -like "*$want*" }) }
    if ($files.Count -eq 0) { throw "No $what found" + $(if ($want) { " matching '$want'" } else { "" }) }
    if ($files.Count -gt 1) {
        $list = ($files | ForEach-Object { "  " + $_.FullName }) -join "`n"
        throw "More than one $what found; pick one with $flag <name>:`n$list"
    }
    return $files[0].FullName
}
# llama-swap splits the command line itself: quote paths that contain spaces
function Arg([string]$p) { if ($p -match '\s') { return '"' + $p + '"' } else { return $p } }

# --- model files
$ModelDir = Resolve-Dir $ModelDir "Model"
$ggufs = @(Get-ChildItem -LiteralPath $ModelDir -Filter *.gguf -Recurse -File)
$main = @($ggufs | Where-Object { $_.Name -notmatch '^mmproj' -and ($_.Name -notmatch '-\d{5}-of-\d{5}\.gguf$' -or $_.Name -match '-00001-of-\d{5}\.gguf$') })
$modelPath = Pick $main $Model "model GGUF" "-Model"
if ($modelPath -match '-00001-of-(\d{5})\.gguf$') {
    $n = [int]$Matches[1]
    for ($i = 2; $i -le $n; $i++) {
        $part = $modelPath -replace '-00001-of-', ('-{0:D5}-of-' -f $i)
        if (-not (Test-Path -LiteralPath $part)) { throw "Split GGUF is missing part $i of ${n}: $part" }
    }
}
$mmprojPath = Pick @($ggufs | Where-Object { $_.Name -match '^mmproj' }) $Mmproj "mmproj*.gguf (vision encoder)" "-Mmproj"

# --- llama.cpp
$LlamaDir = Resolve-Dir $LlamaDir "llama.cpp"
$server = Join-Path $LlamaDir "llama-server.exe"
if (-not (Test-Path -LiteralPath $server)) { throw "llama-server.exe not found in $LlamaDir (use the llama.cpp Windows CUDA release zip)" }
# llama-server prints its version on stderr; PowerShell 5.1 turns that into an error under "Stop"
$ErrorActionPreference = "Continue"
$ver = (& $server --version 2>&1 | ForEach-Object { "$_" }) -join "`n"
$ErrorActionPreference = "Stop"
if ($ver -match 'build (\d+)') {
    if ([int]$Matches[1] -lt 13171) { Write-Warning "llama.cpp build $($Matches[1]) is older than 13171; --moe-cache-mib / MTP flags may be missing." }
} else { Write-Warning "Could not read the llama.cpp build number." }
if (-not (Get-ChildItem -LiteralPath $LlamaDir -Filter "ggml-cuda*.dll" -ErrorAction SilentlyContinue)) {
    Write-Warning "No ggml-cuda*.dll in ${LlamaDir}: this looks like a CPU-only build. Use a CUDA release (and its cudart zip)."
}

# --- llama-swap
if (-not $SwapExe) {
    foreach ($c in @((Join-Path $LlamaDir "llama-swap.exe"), "$env:USERPROFILE\llama\llama-swap.exe")) {
        if (Test-Path -LiteralPath $c) { $SwapExe = $c; break }
    }
    if (-not $SwapExe) { $cmd = Get-Command llama-swap -ErrorAction SilentlyContinue; if ($cmd) { $SwapExe = $cmd.Source } }
}
if (-not $SwapExe -or -not (Test-Path -LiteralPath $SwapExe)) {
    throw "llama-swap.exe not found. Download llama-swap_windows_amd64.zip from https://github.com/mostlygeek/llama-swap/releases, put llama-swap.exe in $LlamaDir (or pass -SwapExe)."
}
$SwapExe = (Resolve-Path -LiteralPath $SwapExe).ProviderPath

# --- media + ffmpeg
if (-not $MediaDir) { $MediaDir = Join-Path $ModelDir "media" }
New-Item -ItemType Directory -Path $MediaDir -Force | Out-Null
$MediaDir = (Resolve-Path -LiteralPath $MediaDir).ProviderPath.TrimEnd('\')
if (-not $FfmpegDir) { $ff = Get-Command ffmpeg -ErrorAction SilentlyContinue; if ($ff) { $FfmpegDir = Split-Path $ff.Source } }
if ($FfmpegDir) { $FfmpegDir = Resolve-Dir $FfmpegDir "ffmpeg" }
else { Write-Warning "ffmpeg not found on PATH: video input is off (images still work). Pass -FfmpegDir to enable it." }

# --- write llama-swap.local.yaml from the tuned config
$src = Get-Content -LiteralPath (Join-Path $repo "llama-swap.yaml")
$out = New-Object System.Collections.Generic.List[string]
$out.Add("# GENERATED by setup.ps1 from llama-swap.yaml; rerun setup.ps1 after changing that file.")
$out.Add("# llama-swap-exe: $SwapExe")
$seen = @{}
foreach ($line in $src) {
    if ($line -match '^(\s*)\S*llama-server\.exe\s*$') { $line = $Matches[1] + (Arg $server); $seen.server = 1 }
    elseif ($line -match '^(\s*)-m\s') { $line = $Matches[1] + "-m " + (Arg $modelPath); $seen.m = 1 }
    elseif ($line -match '^(\s*)--mmproj\s') { $line = $Matches[1] + "--mmproj " + (Arg $mmprojPath); $seen.mmproj = 1 }
    elseif ($line -match '^(\s*)--media-path\s') { $line = $Matches[1] + "--media-path " + (Arg ($MediaDir + '\')); $seen.media = 1 }
    elseif ($line -match '^(\s*)--video-ffmpeg-dir\s') {
        if (-not $FfmpegDir) { continue }
        $line = $Matches[1] + "--video-ffmpeg-dir " + (Arg $FfmpegDir)
    }
    $out.Add($line)
}
foreach ($k in "server", "m", "mmproj", "media") { if (-not $seen.$k) { throw "llama-swap.yaml changed shape: no '$k' line to replace" } }
$localCfg = Join-Path $repo "llama-swap.local.yaml"
[IO.File]::WriteAllLines($localCfg, $out, $utf8)

# --- hardware check (the tuning assumes 16 GB VRAM + 32 GB RAM)
$gpu = ""
$smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if ($smi) { $gpu = (& $smi.Source --query-gpu=name,memory.total --format=csv,noheader 2>$null | Select-Object -First 1) }
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)

Write-Host ""
Write-Host "Wrote $localCfg"
Write-Host "  llama-server  $server"
Write-Host "  model         $modelPath"
Write-Host "  mmproj        $mmprojPath"
Write-Host "  media         $MediaDir"
Write-Host "  ffmpeg        $(if ($FfmpegDir) { $FfmpegDir } else { '(none: video off)' })"
Write-Host "  llama-swap    $SwapExe"
Write-Host "  GPU           $(if ($gpu) { $gpu } else { 'nvidia-smi not found' })"
Write-Host "  RAM           $ramGB GB"
if ($gpu -match ',\s*(\d+)\s*MiB' -and [int]$Matches[1] -lt 16000) {
    Write-Warning "Less than 16 GB VRAM: even qwen4-stable will likely not fit; lower --moe-cache-mib in llama-swap.local.yaml."
}
if ($ramGB -lt 31) { Write-Warning "Under 32 GB RAM: llama-server needs ~20-22 GB resident (README: Variants)." }

# --- Pi
if ($Pi) {
    $agentDir = if ($env:PI_CODING_AGENT_DIR) { $env:PI_CODING_AGENT_DIR } else { Join-Path $env:USERPROFILE ".pi\agent" }
    New-Item -ItemType Directory -Path $agentDir -Force | Out-Null
    $dst = Join-Path $agentDir "models.json"
    $ours = Get-Content -LiteralPath (Join-Path $repo "pi\models.json") -Raw | ConvertFrom-Json
    if (Test-Path -LiteralPath $dst) {
        Copy-Item -LiteralPath $dst -Destination "$dst.bak" -Force
        $cur = Get-Content -LiteralPath $dst -Raw | ConvertFrom-Json
        if (-not $cur.providers) { $cur | Add-Member -NotePropertyName providers -NotePropertyValue ([pscustomobject]@{}) -Force }
        $cur.providers | Add-Member -NotePropertyName "llama-swap" -NotePropertyValue $ours.providers."llama-swap" -Force
    } else { $cur = $ours }
    [IO.File]::WriteAllText($dst, ($cur | ConvertTo-Json -Depth 20), $utf8)
    Write-Host "Pi: llama-swap provider written to $dst$(if (Test-Path -LiteralPath "$dst.bak") { ' (old file: models.json.bak)' })"
}

Write-Host ""
if ($Start) {
    & (Join-Path $repo "llama\start-llama-swap.ps1") -Config $localCfg -SwapExe $SwapExe
} else {
    Write-Host "Next: powershell -ExecutionPolicy Bypass -File llama\start-llama-swap.ps1"
}
