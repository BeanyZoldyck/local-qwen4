# Start llama-swap (OpenAI proxy) on 127.0.0.1:9292.
# Discord bot should use LLM_BASE_URL=http://127.0.0.1:9292
#
#   powershell -File llama\start-llama-swap.ps1
#
# Config: llama-swap.local.yaml (written by setup.ps1) if it exists, else llama-swap.yaml.
# Checks that the llama-server, model and mmproj paths in that config exist before starting.

param(
    [string]$SwapExe = "",
    [string]$Config = "",
    [string]$Listen = "127.0.0.1:9292"
)

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot

if (-not $Config) {
    $Config = Join-Path $repo "llama-swap.local.yaml"
    if (-not (Test-Path -LiteralPath $Config)) { $Config = Join-Path $repo "llama-swap.yaml" }
}
if (-not (Test-Path -LiteralPath $Config)) { throw "config not found: $Config" }
$Config = (Resolve-Path -LiteralPath $Config).ProviderPath
$cfg = Get-Content -LiteralPath $Config
$cfgText = $cfg -join "`n"

# Paths in the config, with llama-swap's ${env.NAME} macros expanded
function Expand([string]$s) {
    $s = $s.Trim().Trim('"')
    return [regex]::Replace($s, '\$\{env\.(\w+)\}', { param($m) [Environment]::GetEnvironmentVariable($m.Groups[1].Value) })
}
function CfgValue([string]$flag) {
    $m = [regex]::Match($cfgText, '(?m)^\s*' + [regex]::Escape($flag) + '\s+("[^"]+"|\S+)')
    if ($m.Success) { return Expand $m.Groups[1].Value } else { return $null }
}

if (-not $SwapExe) {
    $m = [regex]::Match($cfgText, '(?m)^# llama-swap-exe: (.+)$')
    if ($m.Success) { $SwapExe = $m.Groups[1].Value.Trim() }
    elseif (Test-Path -LiteralPath "$env:USERPROFILE\llama\llama-swap.exe") { $SwapExe = "$env:USERPROFILE\llama\llama-swap.exe" }
    else { $cmd = Get-Command llama-swap -ErrorAction SilentlyContinue; if ($cmd) { $SwapExe = $cmd.Source } }
}
if (-not $SwapExe -or -not (Test-Path -LiteralPath $SwapExe)) {
    throw "llama-swap not found: $SwapExe. Download llama-swap_windows_amd64.zip from https://github.com/mostlygeek/llama-swap/releases (or run setup.ps1)"
}

$sm = [regex]::Match($cfgText, '(?m)^\s*("[^"]*llama-server\.exe"|\S*llama-server\.exe)\s*$')
if (-not $sm.Success) { throw "no llama-server.exe line in $Config" }
$server = Expand $sm.Groups[1].Value
if (-not (Test-Path -LiteralPath $server)) { throw "llama-server not found: $server (run setup.ps1 -ModelDir ... -LlamaDir ...)" }

$model = CfgValue "-m"
$mmproj = CfgValue "--mmproj"
foreach ($w in @($model, $mmproj)) {
    if (-not $w -or -not (Test-Path -LiteralPath $w)) { throw "Weights not found: $w (run setup.ps1 -ModelDir ... -LlamaDir ...)" }
}
if ($model -match '-00001-of-(\d{5})\.gguf$') {
    for ($i = 2; $i -le [int]$Matches[1]; $i++) {
        $part = $model -replace '-00001-of-', ('-{0:D5}-of-' -f $i)
        if (-not (Test-Path -LiteralPath $part)) { throw "Weights not found: $part" }
    }
}

$media = CfgValue "--media-path"
if ($media) { New-Item -ItemType Directory -Path $media -Force | Out-Null }

Write-Host "llama-swap: http://$Listen"
Write-Host "config:     $Config"
Write-Host "Unload Ollama / a lone llama-server first if VRAM is full."

Start-Process -FilePath $SwapExe -ArgumentList @(
    "-config", "`"$Config`"",
    "-listen", $Listen
) -WorkingDirectory (Split-Path $SwapExe)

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
    Write-Host "Ready. Models: qwen4, qwen4-stable, qwen4-stable-cpuvision (the first request loads the model, ~1 min)."
}
