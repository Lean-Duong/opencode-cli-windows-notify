#requires -Version 5.1
<#
.SYNOPSIS
  Installs Windows notification sounds and toast notifications for OpenCode CLI (terminal TUI).

.DESCRIPTION
  Merges config\attention.json into %USERPROFILE%\.config\opencode\cli.json (CLI-only settings)
  and copies plugins\windows-toast into %USERPROFILE%\.config\opencode\plugins\windows-toast.
  A timestamped backup of cli.json is created before any change. Safe to run repeatedly.

.PARAMETER ConfigDir
  OpenCode CLI config directory. Defaults to %USERPROFILE%\.config\opencode.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install.ps1
#>
[CmdletBinding()]
param(
  [string]$ConfigDir = (Join-Path $env:USERPROFILE ".config\opencode")
)

$ErrorActionPreference = "Stop"

$repoRoot     = Split-Path -Parent $PSScriptRoot
$sourceAttn   = Join-Path $repoRoot "config\attention.json"
$sourcePlugin = Join-Path $repoRoot "plugins\windows-toast\index.js"
$cliJson      = Join-Path $ConfigDir "cli.json"
$pluginDir    = Join-Path $ConfigDir "plugins\windows-toast"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Read-JsonFile([string]$Path) {
  $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
  return ($raw | ConvertFrom-Json)
}

function Write-JsonFile([string]$Path, $Object) {
  $text = $Object | ConvertTo-Json -Depth 20
  [System.IO.File]::WriteAllText($Path, $text + [Environment]::NewLine, $utf8NoBom)
}

function Merge-JsonObject($Target, $Source) {
  foreach ($prop in $Source.PSObject.Properties) {
    $existing = $Target.PSObject.Properties[$prop.Name]
    if ($null -ne $existing -and $existing.Value -is [System.Management.Automation.PSCustomObject] -and $prop.Value -is [System.Management.Automation.PSCustomObject]) {
      Merge-JsonObject $existing.Value $prop.Value
    } elseif ($null -ne $existing) {
      $existing.Value = $prop.Value
    } else {
      $Target | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value
    }
  }
}

if (-not (Test-Path -LiteralPath $sourceAttn))   { throw "Missing source file: $sourceAttn" }
if (-not (Test-Path -LiteralPath $sourcePlugin)) { throw "Missing source file: $sourcePlugin" }

$attn = Read-JsonFile $sourceAttn

if (Test-Path -LiteralPath $cliJson) {
  $root = Read-JsonFile $cliJson
  if ($null -eq $root -or -not ($root -is [System.Management.Automation.PSCustomObject])) {
    throw "Unexpected JSON root in ${cliJson} (expected an object)"
  }
  $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
  $backup = "$cliJson.bak-$stamp"
  Copy-Item -LiteralPath $cliJson -Destination $backup -Force
  Write-Host "[install] Backup created: $backup"
} else {
  New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
  $root = [pscustomobject]@{ '$schema' = 'https://opencode.ai/v2/cli.json' }
  Write-Host "[install] Created new CLI config: $cliJson"
}

$existingAttn = $root.PSObject.Properties["attention"]
if ($null -eq $existingAttn) {
  $root | Add-Member -NotePropertyName "attention" -NotePropertyValue $attn
} elseif (-not ($existingAttn.Value -is [System.Management.Automation.PSCustomObject])) {
  $existingAttn.Value = $attn
} else {
  Merge-JsonObject $existingAttn.Value $attn
}
Write-JsonFile $cliJson $root
Write-Host "[install] Merged 'attention' into: $cliJson"

New-Item -ItemType Directory -Force -Path $pluginDir | Out-Null
Copy-Item -LiteralPath $sourcePlugin -Destination (Join-Path $pluginDir "index.js") -Force
Write-Host "[install] Installed toast plugin: $pluginDir\index.js"

$missing = @()
foreach ($prop in $attn.sounds.PSObject.Properties) {
  if (-not (Test-Path -LiteralPath $prop.Value)) { $missing += "$($prop.Name) -> $($prop.Value)" }
}
if ($missing.Count -gt 0) {
  Write-Warning "These configured sound files were not found (OpenCode falls back to its bundled sounds):"
  foreach ($item in $missing) { Write-Warning "  $item" }
} else {
  Write-Host "[install] All configured Windows sound files exist."
}

Write-Host ""
Write-Host "Done. OpenCode CLI reloads cli.json and plugins automatically; no restart needed."
Write-Host "Verify with: powershell -NoProfile -ExecutionPolicy Bypass -File `"$repoRoot\scripts\verify.ps1`""
