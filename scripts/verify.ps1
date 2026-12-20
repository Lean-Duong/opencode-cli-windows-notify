#requires -Version 5.1
<#
.SYNOPSIS
  Verifies the installed OpenCode CLI (terminal TUI) Windows notification sound + toast setup.

.DESCRIPTION
  Checks cli.json, the attention block, sound files, the windows-toast plugin and
  Windows PowerShell 5.1 (needed for WinRT toasts).
  Unless -NoTest is passed, sends one test toast and plays the configured 'done' sound.
  Exit code 0 = PASS, 1 = at least one FAIL. Warnings do not fail the run.

.PARAMETER ConfigDir
  OpenCode CLI config directory. Defaults to %USERPROFILE%\.config\opencode.

.PARAMETER NoTest
  Skip the test toast and test sound.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify.ps1
#>
[CmdletBinding()]
param(
  [string]$ConfigDir = (Join-Path $env:USERPROFILE ".config\opencode"),
  [switch]$NoTest
)

$ErrorActionPreference = "Continue"

$script:failures = 0
$script:warnings = 0

function Pass([string]$Message) { Write-Host "  [PASS] $Message" -ForegroundColor Green }
function Fail([string]$Message) { $script:failures++; Write-Host "  [FAIL] $Message" -ForegroundColor Red }
function Warn([string]$Message) { $script:warnings++; Write-Host "  [WARN] $Message" -ForegroundColor Yellow }
function Info([string]$Message) { Write-Host "  [INFO] $Message" }

$cliJson    = Join-Path $ConfigDir "cli.json"
$pluginFile = Join-Path $ConfigDir "plugins\windows-toast\index.js"
$ps51       = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

Write-Host "OpenCode CLI (terminal TUI) - Windows notification sound + toast verification"
Write-Host ""

# ---------------------------------------------------------------- 1. cli.json
Write-Host "1. CLI config: $cliJson"
$root = $null
if (-not (Test-Path -LiteralPath $cliJson)) {
  Fail "cli.json not found. Run scripts\install.ps1 first."
} else {
  try {
    $root = [System.IO.File]::ReadAllText($cliJson, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    Pass "cli.json is valid JSON"
  } catch {
    Fail "cli.json is not valid JSON: $($_.Exception.Message)"
  }
}

# ---------------------------------------------------------------- 2. attention
Write-Host "2. attention block"
$attention = $null
if ($null -ne $root) {
  $prop = $root.PSObject.Properties["attention"]
  if ($null -ne $prop) { $attention = $prop.Value }
}
if ($null -eq $attention) {
  Fail "No 'attention' block in cli.json"
} else {
  Pass "attention block present"
  if ($attention.sound -eq $true) { Pass "attention.sound = true" }
  else { Fail "attention.sound is not true (no sound will play)" }

  $volume = $attention.volume
  if ($null -ne $volume -and [double]$volume -ge 0 -and [double]$volume -le 1) {
    Pass "attention.volume = $volume"
  } else {
    Fail "attention.volume is missing or outside 0..1"
  }

  if ($attention.notifications -eq $false) {
    Pass "attention.notifications = false (toasts come from the plugin; avoids double toasts on OSC 777 terminals)"
  } else {
    Warn "attention.notifications is not false; terminals that support OSC 777 may show a second toast"
  }

  $expected = @("default", "done", "question", "permission", "error", "subagent_done")
  foreach ($name in $expected) {
    $soundPath = $null
    if ($null -ne $attention.sounds) {
      $soundProp = $attention.sounds.PSObject.Properties[$name]
      if ($null -ne $soundProp) { $soundPath = $soundProp.Value }
    }
    if ([string]::IsNullOrWhiteSpace([string]$soundPath)) {
      Warn "attention.sounds.$name is not set (OpenCode falls back to its bundled sound)"
    } elseif (Test-Path -LiteralPath $soundPath) {
      Pass "sound '$name' -> $soundPath"
    } else {
      Fail "sound '$name' file not found: $soundPath"
    }
  }
}

# ---------------------------------------------------------------- 3. plugin
Write-Host "3. Toast plugin: $pluginFile"
if (-not (Test-Path -LiteralPath $pluginFile)) {
  Fail "plugin not installed"
} else {
  Pass "plugin file exists"
  $content = [System.IO.File]::ReadAllText($pluginFile, [System.Text.Encoding]::UTF8)
  if ($content -match 'id:\s*"windows-toast"' -and $content -match 'setup\s*\(') {
    Pass "plugin exports id 'windows-toast' with setup()"
  } else {
    Fail "plugin file does not look like the windows-toast plugin"
  }
  if ($content -match 'audio silent="true"') {
    Pass "toast is silent (no double sound next to OpenCode attention sounds)"
  } else {
    Warn "toast is not silent; the notification sound may play twice"
  }

  $node = Get-Command node -ErrorAction SilentlyContinue
  if ($null -ne $node) {
    $uri = "file:///" + ($pluginFile -replace '\\', '/')
    $check = @'
const mod = await import(process.argv[1])
const d = mod.default
console.log(JSON.stringify({ id: d && d.id, setup: typeof (d && d.setup) }))
'@
    $out = & node --input-type=module -e $check $uri 2>&1
    $text = ($out | Out-String).Trim()
    if ($LASTEXITCODE -eq 0 -and $text -match '"id":"windows-toast"' -and $text -match '"setup":"function"') {
      Pass "plugin module loads in Node: $text"
    } else {
      Fail "plugin module failed to load in Node: $text"
    }
  } else {
    Warn "node not found on PATH; skipped module load check"
  }
}

# ---------------------------------------------------------------- 4. PowerShell 5.1
Write-Host "4. Toast runtime"
if (Test-Path -LiteralPath $ps51) {
  Pass "Windows PowerShell 5.1 found (required for WinRT toasts): $ps51"
} else {
  Fail "Windows PowerShell 5.1 not found: $ps51"
}

$oc = Get-Command opencode -ErrorAction SilentlyContinue
if ($null -ne $oc) { Info "opencode CLI on PATH: $($oc.Source)" }
else { Warn "opencode CLI not found on PATH (fine if this shell simply does not expose it)" }

# ---------------------------------------------------------------- 5. log peek
Write-Host "5. Server log (recent lines)"
$logFile = Join-Path $env:USERPROFILE ".local\share\opencode\log\opencode.log"
if (Test-Path -LiteralPath $logFile) {
  $tail = ""
  try {
    $fs = [System.IO.File]::Open($logFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
      $take = [int][Math]::Min([long]65536, $fs.Length)
      if ($take -gt 0) {
        $null = $fs.Seek(-$take, [System.IO.SeekOrigin]::End)
        $buffer = New-Object byte[] $take
        $read = $fs.Read($buffer, 0, $take)
        $tail = [System.Text.Encoding]::UTF8.GetString($buffer, 0, $read)
      }
    } finally {
      $fs.Dispose()
    }
  } catch { }
  if ($tail -match 'windows-toast') {
    Pass "server log mentions windows-toast in the last 64 KB"
  } else {
    Info "no windows-toast line in the last 64 KB of the log (plugin load lines scroll away quickly; not a failure)"
  }
} else {
  Info "log file not found: $logFile"
}

# ---------------------------------------------------------------- 6. live tests
if ($NoTest) {
  Write-Host "6. Live tests skipped (-NoTest)"
} else {
  Write-Host "6. Live tests"
  if (Test-Path -LiteralPath $ps51) {
    $toastScript = @'
$ErrorActionPreference = "Stop"
$appId = "Microsoft.WindowsTerminal_8wekyb3d8bbwe!App"
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
$xml = New-Object Windows.Data.Xml.Dom.XmlDocument
$xml.LoadXml('<toast><visual><binding template="ToastGeneric"><text>OpenCode CLI - test toast</text><text>If you can see this toast, Windows notifications work.</text></binding></visual><audio silent="true"/></toast>')
$toast = [Windows.UI.Notifications.ToastNotification]::new($xml)
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
'@
    $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($toastScript))
    $null = & $ps51 -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -EncodedCommand $encoded 2>&1
    if ($LASTEXITCODE -eq 0) {
      Pass "Test toast sent - check your screen / Action Center"
    } else {
      Fail "Test toast failed (exit code $LASTEXITCODE)"
    }
  }

  $soundPath = $null
  if ($null -ne $attention -and $null -ne $attention.sounds) {
    $doneProp = $attention.sounds.PSObject.Properties["done"]
    if ($null -ne $doneProp) { $soundPath = $doneProp.Value }
  }
  if (-not [string]::IsNullOrWhiteSpace([string]$soundPath) -and (Test-Path -LiteralPath $soundPath)) {
    try {
      $player = New-Object System.Media.SoundPlayer $soundPath
      $player.PlaySync()
      Pass "Test sound played: $soundPath"
    } catch {
      Warn "Could not play test sound ($($_.Exception.Message)); no audio output device?"
    }
  } else {
    Warn "No 'done' sound file configured; skipped sound test"
  }
}

# ---------------------------------------------------------------- summary
Write-Host ""
if ($script:failures -eq 0) {
  Write-Host "RESULT: PASS ($($script:warnings) warning(s))" -ForegroundColor Green
  exit 0
}
Write-Host "RESULT: FAIL ($($script:failures) failure(s), $($script:warnings) warning(s))" -ForegroundColor Red
exit 1
