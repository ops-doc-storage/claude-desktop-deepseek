<#
.SYNOPSIS
    Connect the Claude Desktop app (Windows, Microsoft Store build) to DeepSeek
    by writing Claude's own third-party inference ("3P / Gateway") configuration.

.DESCRIPTION
    Claude Desktop supports an official third-party inference mode. DeepSeek
    exposes an Anthropic-compatible endpoint at https://api.deepseek.com/anthropic.
    This script writes the same files that Claude's own
    "Developer -> Configure Third-Party Inference -> Apply locally" writes:
      %LOCALAPPDATA%\Claude-3p\claude_desktop_config.json   (deploymentMode: "3p")
      %LOCALAPPDATA%\Claude-3p\configLibrary\_meta.json
      %LOCALAPPDATA%\Claude-3p\configLibrary\<id>.json

    It does NOT touch the installed app package (WindowsApps), so it survives
    app updates and can be reverted with uninstall.ps1.

.PARAMETER ApiKey
    DeepSeek API key (sk-...). If omitted, you are prompted.

.PARAMETER BaseUrl
    Gateway base URL. Default: https://api.deepseek.com/anthropic

.PARAMETER ClaudeDataDir
    Claude 3P user-data directory. Default: %LOCALAPPDATA%\Claude-3p
    (useful for testing with a temporary directory)

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1
#>
[CmdletBinding()]
param(
    [string]$ApiKey,
    [string]$BaseUrl = 'https://api.deepseek.com/anthropic',
    [string]$ClaudeDataDir,
    [string]$ProModel = 'claude-opus-4-7',
    [string]$FlashModel = 'claude-sonnet-4-6'
)

$ErrorActionPreference = 'Stop'

if (-not $ClaudeDataDir) {
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is not set; pass -ClaudeDataDir explicitly.' }
    $ClaudeDataDir = Join-Path $env:LOCALAPPDATA 'Claude-3p'
}

if (-not $ApiKey) {
    $sec = Read-Host 'Paste your DeepSeek API key (sk-...)' -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { $ApiKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
$ApiKey = $ApiKey.Trim()
if (-not $ApiKey) { throw 'API key is empty.' }
if ($ApiKey -notmatch '^sk-[A-Za-z0-9]+$') {
    Write-Warning 'The key does not look like a DeepSeek "sk-..." key; continuing anyway.'
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

# Warn if Claude is running: it may rewrite its config files on exit.
$claude = Get-Process -Name 'claude' -ErrorAction SilentlyContinue
if ($claude) {
    Write-Warning 'Claude is running. For best results quit Claude completely (tray -> Quit) before running this script, then start it again afterwards.'
}

New-Item -ItemType Directory -Force -Path $ClaudeDataDir | Out-Null
$cfgPath = Join-Path $ClaudeDataDir 'claude_desktop_config.json'
$libDir  = Join-Path $ClaudeDataDir 'configLibrary'
$metaPath = Join-Path $libDir '_meta.json'

# --- 1. claude_desktop_config.json : deploymentMode = "3p" ------------------
if (Test-Path $cfgPath) {
    Copy-Item -LiteralPath $cfgPath -Destination ($cfgPath + '.bak-' + $stamp) -Force
    $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
} else {
    $cfg = New-Object psobject
}
if ($cfg.PSObject.Properties.Name -contains 'deploymentMode') {
    $cfg.deploymentMode = '3p'
} else {
    $cfg | Add-Member -NotePropertyName deploymentMode -NotePropertyValue '3p' -Force
}
# ConvertTo-Json can recurse forever on hashtables; depth 32 is plenty here.
[IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 32), $utf8NoBom)
Write-Host ("[1/3] deploymentMode=3p -> " + $cfgPath)

# --- 2. configLibrary entry -------------------------------------------------
New-Item -ItemType Directory -Force -Path $libDir | Out-Null
$entries = @()
if (Test-Path $metaPath) {
    Copy-Item -LiteralPath $metaPath -Destination ($metaPath + '.bak-' + $stamp) -Force
    try {
        $oldMeta = Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json
        if ($oldMeta.PSObject.Properties.Name -contains 'entries' -and $oldMeta.entries) {
            $entries = @($oldMeta.entries)
        }
    } catch {
        Write-Warning 'Existing configLibrary/_meta.json was unreadable; it will be replaced.'
        $entries = @()
    }
}
$id = [guid]::NewGuid().ToString()
$entries = @($entries) + [pscustomobject]@{ id = $id; name = 'DeepSeek Gateway' }
$meta = [ordered]@{ appliedId = $id; entries = $entries }
[IO.File]::WriteAllText($metaPath, ($meta | ConvertTo-Json -Depth 8), $utf8NoBom)
Write-Host ("[2/3] configLibrary entry -> " + $metaPath)

# --- 3. local configuration file -------------------------------------------
# Claude Desktop requires inferenceModels[].name to look like a Claude model
# ID; DeepSeek maps these names on its side:
#   claude-opus*  -> deepseek-v4-pro
#   claude-sonnet* / claude-haiku* -> deepseek-flash
$models = @(
    [pscustomobject]@{ name = $ProModel;   labelOverride = 'DeepSeek V4 Pro' }
    [pscustomobject]@{ name = $FlashModel; labelOverride = 'DeepSeek Flash' }
)
$local = [ordered]@{
    deploymentMode            = '3p'
    inferenceProvider         = 'gateway'
    inferenceGatewayBaseUrl   = $BaseUrl
    inferenceGatewayApiKey    = $ApiKey
    inferenceGatewayAuthScheme = 'bearer'
    inferenceModels           = $models
    # DeepSeek's Anthropic endpoint returns 404 for GET /v1/models, so turn
    # discovery off and list the models explicitly.
    modelDiscoveryEnabled     = $false
}
$localPath = Join-Path $libDir ($id + '.json')
[IO.File]::WriteAllText($localPath, ($local | ConvertTo-Json -Depth 8), $utf8NoBom)
Write-Host ("[3/3] local inference config -> " + $localPath)

# Remember what we wrote so uninstall.ps1 can remove exactly this.
$marker = [ordered]@{
    appliedId  = $id
    configFile = ($id + '.json')
    baseUrl    = $BaseUrl
    models     = @($ProModel, $FlashModel)
    createdAt  = (Get-Date).ToString('o')
}
[IO.File]::WriteAllText((Join-Path $ClaudeDataDir 'deepseek-gateway-install.json'), ($marker | ConvertTo-Json -Depth 6), $utf8NoBom)

Write-Host ''
Write-Host 'Done. Now start Claude Desktop (or quit and restart it).' -ForegroundColor Green
Write-Host 'Verify: the model picker should show "DeepSeek V4 Pro" and "DeepSeek Flash".'
Write-Host ('Logs: ' + (Join-Path $ClaudeDataDir 'logs\main.log') + '  (look for "3P mode active" and "picker = 2")')
