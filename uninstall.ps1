<#
.SYNOPSIS
    Revert what install.ps1 wrote: remove the DeepSeek gateway entry from
    Claude Desktop's 3P configuration and leave everything else untouched.

.DESCRIPTION
    Removes the configLibrary entry recorded in
    %LOCALAPPDATA%\Claude-3p\deepseek-gateway-install.json, updates _meta.json
    (or deletes configLibrary if it becomes empty), removes deploymentMode
    from claude_desktop_config.json, and deletes the marker file.
    Does not touch chat history, preferences or the installed app.

.PARAMETER ClaudeDataDir
    Claude 3P user-data directory. Default: %LOCALAPPDATA%\Claude-3p
#>
[CmdletBinding()]
param(
    [string]$ClaudeDataDir
)

$ErrorActionPreference = 'Stop'

if (-not $ClaudeDataDir) {
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA is not set; pass -ClaudeDataDir explicitly.' }
    $ClaudeDataDir = Join-Path $env:LOCALAPPDATA 'Claude-3p'
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$markerPath = Join-Path $ClaudeDataDir 'deepseek-gateway-install.json'
if (-not (Test-Path $markerPath)) {
    Write-Warning ('No install marker found at ' + $markerPath + '. Nothing to undo.')
    exit 0
}
$marker = Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json
$id = [string]$marker.appliedId
if (-not $id) { throw 'Install marker has no appliedId.' }

$claude = Get-Process -Name 'claude' -ErrorAction SilentlyContinue
if ($claude) {
    Write-Warning 'Claude is running. Quit Claude completely (tray -> Quit), then restart it after this script finishes.'
}

$libDir  = Join-Path $ClaudeDataDir 'configLibrary'
$metaPath = Join-Path $libDir '_meta.json'
$entryPath = Join-Path $libDir ($id + '.json')

if (Test-Path $entryPath) {
    Remove-Item -LiteralPath $entryPath -Force
    Write-Host ('removed ' + $entryPath)
}

if (Test-Path $metaPath) {
    $meta = Get-Content -LiteralPath $metaPath -Raw | ConvertFrom-Json
    $remaining = @($meta.entries | Where-Object { $_ -and ([string]$_.id -ne $id) })
    if ($remaining.Count -gt 0) {
        $newMeta = [ordered]@{ appliedId = [string]$remaining[0].id; entries = $remaining }
        [IO.File]::WriteAllText($metaPath, ($newMeta | ConvertTo-Json -Depth 8), $utf8NoBom)
        Write-Host ('updated ' + $metaPath)
    } else {
        Remove-Item -LiteralPath $libDir -Recurse -Force
        Write-Host ('removed empty ' + $libDir)
    }
}

$cfgPath = Join-Path $ClaudeDataDir 'claude_desktop_config.json'
if (Test-Path $cfgPath) {
    $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
    if ($cfg.PSObject.Properties.Name -contains 'deploymentMode') {
        $cfg.PSObject.Properties.Remove('deploymentMode')
        [IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 32), $utf8NoBom)
        Write-Host ('removed deploymentMode from ' + $cfgPath)
    }
}

Remove-Item -LiteralPath $markerPath -Force
Write-Host ''
Write-Host 'Done. Restart Claude Desktop; it should return to the normal (Claude.ai) mode.' -ForegroundColor Green
