#requires -Version 5.1
<#
.SYNOPSIS
  Removes the Windows toast plugin and the 'attention' block installed by install.ps1.

.DESCRIPTION
  - Deletes %USERPROFILE%\.config\opencode\plugins\windows-toast (recursively).
  - Removes the top-level "attention" property from cli.json, leaving every other setting untouched.
  - Timestamped backups (cli.json.bak-*) are never deleted.

.PARAMETER ConfigDir
  OpenCode CLI config directory. Defaults to %USERPROFILE%\.config\opencode.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall.ps1
#>
[CmdletBinding()]
param(
  [string]$ConfigDir = (Join-Path $env:USERPROFILE ".config\opencode")
)

$ErrorActionPreference = "Stop"

$cliJson   = Join-Path $ConfigDir "cli.json"
$pluginDir = Join-Path $ConfigDir "plugins\windows-toast"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if (Test-Path -LiteralPath $pluginDir) {
  Remove-Item -LiteralPath $pluginDir -Recurse -Force
  Write-Host "[uninstall] Removed plugin: $pluginDir"
} else {
  Write-Host "[uninstall] Plugin not installed: $pluginDir"
}

if (Test-Path -LiteralPath $cliJson) {
  $root = [System.IO.File]::ReadAllText($cliJson, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  $prop = $root.PSObject.Properties["attention"]
  if ($null -ne $prop) {
    $root.PSObject.Properties.Remove("attention")
    $text = $root | ConvertTo-Json -Depth 20
    [System.IO.File]::WriteAllText($cliJson, $text + [Environment]::NewLine, $utf8NoBom)
    Write-Host "[uninstall] Removed 'attention' from: $cliJson"
  } else {
    Write-Host "[uninstall] No 'attention' block found in: $cliJson"
  }
} else {
  Write-Host "[uninstall] No cli.json found at: $cliJson"
}

Write-Host ""
Write-Host "Done. OpenCode CLI reloads automatically. Backup files (cli.json.bak-*) were kept."
