param(
  [string]$Adb = 'D:\柚坛搞机工具箱V2.10.0-x64\bin\adb\adb.exe',
  [string]$Fastboot = 'D:\柚坛搞机工具箱V2.10.0-x64\bin\adb\fastboot.exe',
  [string]$Serial = '9fbe25a',
  [switch]$RestoreBootA,
  [switch]$Apply
)

$ErrorActionPreference = 'Stop'

function Fail([string]$msg) { Write-Host ('中止: ' + $msg); exit 1 }
$root = Split-Path -Parent $PSScriptRoot
$backupDir = Join-Path $root 'backups'

function Run-Text([string]$exe, [string[]]$ArgList) {
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $out = & $exe @ArgList 2>&1 | Out-String; return @{ Code = $LASTEXITCODE; Text = $out.Trim() } }
  finally { $ErrorActionPreference = $old }
}
function Get-AdbDevice {
  $r = Run-Text $Adb @('devices')
  foreach ($line in ($r.Text -split "`r?`n")) { if ($line -match '^(\S+)\s+device$') { return $Matches[1] } }
  return $null
}
function Get-FastbootDevice {
  $r = Run-Text $Fastboot @('devices')
  foreach ($line in ($r.Text -split "`r?`n")) { if ($line -match '^(\S+)\s+fastboot$') { return $Matches[1] } }
  return $null
}
function Wait-Adb([int]$seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $d = Get-AdbDevice
    if ($d) {
      $r = Run-Text $Adb @('-s', $d, 'shell', 'getprop', 'sys.boot_completed')
      if ($r.Text.Trim() -eq '1') { return $d }
    }
    Start-Sleep -Seconds 2
  }
  return $null
}

Write-Host "=== fuxi 一键回滚到 b 槽 ==="
if (-not $Apply) { Fail "加 -Apply 才执行回滚。" }

$ad = Get-AdbDevice
if ($ad) {
  $Serial = $ad
  Write-Host "手机在 Android；重启到 bootloader ..."
  Run-Text $Adb @('-s', $Serial, 'reboot', 'bootloader') | Out-Null
}
$fb = $null
$deadline = (Get-Date).AddSeconds(30)
while ((Get-Date) -lt $deadline) {
  $fb = Get-FastbootDevice
  if ($fb) { break }
  Start-Sleep -Seconds 1
}
if (-not $fb) { Fail "没看到 fastboot 设备；如果手机卡黑屏，长按电源 15 秒再插线重试。" }
if ($fb -ne $Serial) { $Serial = $fb }

Write-Host "强制切回 b 槽 ..."
$r = Run-Text $Fastboot @('-s', $Serial, 'set_active', 'b')
Write-Host $r.Text
if ($r.Code -ne 0) { Fail "set_active b 失败。" }

if ($RestoreBootA) {
  $latest = Join-Path $backupDir 'latest.txt'
  if (Test-Path -LiteralPath $latest) {
    $line = Get-Content -LiteralPath $latest | Where-Object { $_ -like 'boot_a=*' } | Select-Object -First 1
    if ($line) {
      $bootA = $line.Substring(7)
      if (Test-Path -LiteralPath $bootA) {
        Write-Host "恢复 boot_a 备份: $bootA"
        $fr = Run-Text $Fastboot @('-s', $Serial, 'flash', 'boot_a', $bootA)
        Write-Host $fr.Text
      }
    }
  }
}

Run-Text $Fastboot @('-s', $Serial, 'reboot') | Out-Null
$ad2 = Wait-Adb 60
if ($ad2) { Write-Host "已回到 Android（b 槽）。" } else { Write-Host "60 秒内没看到 Android，请检查电量，再运行一次本脚本。" }
