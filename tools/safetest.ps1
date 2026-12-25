param(
  [ValidateSet('baseline','stage1')]
  [string]$Variant = 'baseline',
  [string]$Adb = 'D:\柚坛搞机工具箱V2.10.0-x64\bin\adb\adb.exe',
  [string]$Fastboot = 'D:\柚坛搞机工具箱V2.10.0-x64\bin\adb\fastboot.exe',
  [string]$Serial = '9fbe25a',
  [int]$MinBattery = 30,
  [int]$MonitorSeconds = 60,
  [switch]$Apply
)

$ErrorActionPreference = 'Stop'

function Fail([string]$msg) { Write-Host ('中止: ' + $msg); exit 1 }
$root = Split-Path -Parent $PSScriptRoot
$img = Join-Path $root ("Mu-fuxi-{0}.img" -f $Variant)
$backupDir = Join-Path $root 'backups'
$expectedBootSize = 201326592

function Run-Text([string]$exe, [string[]]$ArgList) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $out = & $exe @ArgList 2>&1 | Out-String
    return @{ Code = $LASTEXITCODE; Text = $out.Trim() }
  } finally {
    $ErrorActionPreference = $old
  }
}

function Get-AdbDevice {
  $r = Run-Text $Adb @('devices')
  foreach ($line in ($r.Text -split "`r?`n")) {
    if ($line -match '^(\S+)\s+device$') { return $Matches[1] }
  }
  return $null
}

function Get-FastbootDevice {
  $r = Run-Text $Fastboot @('devices')
  foreach ($line in ($r.Text -split "`r?`n")) {
    if ($line -match '^(\S+)\s+fastboot$') { return $Matches[1] }
  }
  return $null
}

function Fastboot-Get([string]$var) {
  $r = Run-Text $Fastboot @('-s', $Serial, 'getvar', $var)
  $t = $r.Text
  if ($t -match '(?m)^' + [regex]::Escape($var) + ':\s*(\S+)') { return $Matches[1] }
  if ($t -match '(?m)^' + [regex]::Escape($var) + ':\s*(.+)$') { return $Matches[1].Trim() }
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

Write-Host "=== fuxi 安全测试（变体: $Variant）==="
if (-not (Test-Path -LiteralPath $Adb)) { Fail "找不到 adb: $Adb" }
if (-not (Test-Path -LiteralPath $Fastboot)) { Fail "找不到 fastboot: $Fastboot" }
if (-not (Test-Path -LiteralPath $img)) { Fail "找不到镜像: $img" }
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $img).Hash
$len = (Get-Item -LiteralPath $img).Length
Write-Host ("镜像: {0} ({1} 字节)" -f (Split-Path -Leaf $img), $len)
Write-Host "SHA256: $hash"

$dev = Get-AdbDevice
if (-not $dev) { Fail "手机没连上（需在 Android 并开 USB 调试）。先不要进 fastboot。" }
if ($dev -ne $Serial) { Write-Host "注意: 设备序列号是 $dev，不是 $Serial"; $Serial = $dev }

$p = Run-Text $Adb @('-s', $Serial, 'shell', 'getprop', 'ro.product.device')
if ($p.Text.Trim() -ne 'fuxi') { Fail "不是 fuxi 设备: $($p.Text)" }
$slot = (Run-Text $Adb @('-s', $Serial, 'shell', 'getprop', 'ro.boot.slot_suffix')).Text.Trim()
Write-Host "当前槽位: $slot"
if ($slot -ne '_b') { Fail "当前槽位不是 _b，先别测，确认状态。" }
$locked = (Run-Text $Adb @('-s', $Serial, 'shell', 'getprop', 'ro.boot.flash.locked')).Text.Trim()
if ($locked -ne '0') { Fail "bootloader 未解锁? ro.boot.flash.locked=$locked" }

$batText = (Run-Text $Adb @('-s', $Serial, 'shell', 'dumpsys', 'battery')).Text
$bat = $null
if ($batText -match '(?m)^\s*level:\s*(\d+)') { $bat = [int]$Matches[1] }
Write-Host "电量: $bat%"
if ($null -eq $bat -or $bat -lt $MinBattery) { Fail "电量低于 $MinBattery%，先充电。" }

New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backups = @{}
foreach ($part in @('boot_a', 'boot_b')) {
  $remote = "/sdcard/fuxi_${part}_${stamp}.img"
  $local = Join-Path $backupDir ("{0}_{1}.img" -f $part, $stamp)
  Write-Host "备份 $part ..."
  $r = Run-Text $Adb @('-s', $Serial, 'shell', "su -c 'dd if=/dev/block/by-name/$part of=$remote bs=4M'")
  if ($r.Code -ne 0) { Fail "dd $part 失败: $($r.Text)" }
  $sz = (Run-Text $Adb @('-s', $Serial, 'shell', "stat -c %s $remote")).Text.Trim()
  if ($sz -notmatch '^\d+$' -or [int64]$sz -ne $expectedBootSize) {
    Run-Text $Adb @('-s', $Serial, 'shell', "rm -f $remote") | Out-Null
    Fail "$part 大小异常: $sz (预期 $expectedBootSize)"
  }
  $pr = Run-Text $Adb @('-s', $Serial, 'pull', $remote, $local)
  if ($pr.Code -ne 0 -or -not (Test-Path -LiteralPath $local)) { Fail "拉取 $part 失败: $($pr.Text)" }
  Run-Text $Adb @('-s', $Serial, 'shell', "rm -f $remote") | Out-Null
  $fs = [System.IO.File]::OpenRead($local); try { $head = New-Object byte[] 8; [void]$fs.Read($head, 0, 8) } finally { $fs.Close() }; $bytes = $head; $localLen = (Get-Item -LiteralPath $local).Length
  $magic = [Text.Encoding]::ASCII.GetString($bytes, 0, 8)
  $h = (Get-FileHash -Algorithm SHA256 -LiteralPath $local).Hash
  if ($magic -ne 'ANDROID!') { Fail "$part 备份头不是 ANDROID!: $magic" }
  $backups[$part] = $local
  Write-Host ("  {0} -> {1} ({2} 字节) SHA256 {3}" -f $part, (Split-Path -Leaf $local), $localLen, $h)
}

if (-not $Apply) {
  Write-Host "自检通过（未写入手机）。加 -Apply 才会刷入空闲槽 boot_a。"
  exit 0
}

# 用 boot_a 备份作为失败时的恢复底稿指针
$latest = Join-Path $backupDir 'latest.txt'
@("boot_a=$($backups['boot_a'])", "boot_b=$($backups['boot_b'])", "stamp=$stamp") | Set-Content -Encoding UTF8 -LiteralPath $latest

Write-Host "重启到 bootloader ..."
Run-Text $Adb @('-s', $Serial, 'reboot', 'bootloader') | Out-Null
$fbDev = $null
$deadline = (Get-Date).AddSeconds(30)
while ((Get-Date) -lt $deadline) {
  $fbDev = Get-FastbootDevice
  if ($fbDev) { break }
  Start-Sleep -Seconds 1
}
if (-not $fbDev) { Fail "没等到 fastboot 设备。" }
if ($fbDev -ne $Serial) { Write-Host "fastboot 序列号: $fbDev"; $Serial = $fbDev }

$curSlot = Fastboot-Get 'current-slot'
$unlocked = Fastboot-Get 'unlocked'
$bUnboot = Fastboot-Get 'slot-unbootable:b'
Write-Host "fastboot: slot=$curSlot unlocked=$unlocked slot-unbootable:b=$bUnboot"
if ($curSlot -ne 'b') { Fail "fastboot 当前槽不是 b（$curSlot），中止。" }
if ($unlocked -ne 'yes') { Fail "fastboot 未解锁（$unlocked），中止。" }
if ($bUnboot -eq 'yes') {
  Write-Host "b 槽被标记不可启动，先修复 b ..."
  Run-Text $Fastboot @('-s', $Serial, 'set_active', 'b') | Out-Null
  $bUnboot = Fastboot-Get 'slot-unbootable:b'
  if ($bUnboot -eq 'yes') { Fail "b 槽仍不可启动，中止。" }
}

Write-Host "只写空闲槽 boot_a ..."
$fr = Run-Text $Fastboot @('-s', $Serial, 'flash', 'boot_a', $img)
Write-Host $fr.Text
if ($fr.Code -ne 0 -or $fr.Text -notmatch 'Finished') { Fail "刷 boot_a 失败。" }

Write-Host "切到 a 槽测试 ..."
$r = Run-Text $Fastboot @('-s', $Serial, 'set_active', 'a')
if ($r.Code -ne 0) { Fail "set_active a 失败: $($r.Text)" }
$r = Run-Text $Fastboot @('-s', $Serial, 'reboot')
if ($r.Code -ne 0) { Fail "fastboot reboot 失败: $($r.Text)" }

# 监控：若回到 fastboot 自动切回 b；若进入非 fastboot 状态则提示看屏幕
$sawLeave = $false
$result = 'unknown'
$start = Get-Date
while (((Get-Date) - $start).TotalSeconds -lt $MonitorSeconds) {
  Start-Sleep -Seconds 2
  $ad = Get-AdbDevice
  if ($ad) { $result = 'adb'; break }
  $fb = Get-FastbootDevice
  if ($fb) {
    if (((Get-Date) - $start).TotalSeconds -lt 6) { continue }
    $result = 'fastboot'; break
  }
  if (((Get-Date) - $start).TotalSeconds -ge 8) { $sawLeave = $true }
}

if ($result -eq 'fastboot' -or $result -eq 'adb') {
  if ($result -eq 'fastboot') {
    Write-Host "测试镜像没起来，已回到 fastboot；自动切回 b 槽 ..."
  } else {
    Write-Host "手机进了 Android（不是 UEFI）；自动切回 b 槽 ..."
    Run-Text $Adb @('-s', $Serial, 'reboot', 'bootloader') | Out-Null
    $fb2 = $null
    $d2 = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $d2) { $fb2 = Get-FastbootDevice; if ($fb2) { break }; Start-Sleep -Seconds 1 }
    if (-not $fb2) { Write-Host "没等到 fastboot，请手动运行一键回滚。"; exit 3 }
  }
  Run-Text $Fastboot @('-s', $Serial, 'set_active', 'b') | Out-Null
  Run-Text $Fastboot @('-s', $Serial, 'reboot') | Out-Null
  $ad = Wait-Adb 45
  if ($ad) { Write-Host "已回滚到 Android（b 槽）。" } else { Write-Host "自动回滚后 45 秒内没看到 Android，请运行一键回滚并检查手机。" }
  if ($result -eq 'fastboot') { exit 2 } else { exit 3 }
}
if ($sawLeave) {
  Write-Host "手机已离开 fastboot 且 $MonitorSeconds 秒内没掉回 fastboot —— 应该正在跑测试镜像（UEFI）。请看手机屏幕！"
  Write-Host "测试完/黑屏卡住：长按电源 15 秒，然后运行“一键回滚.cmd”。"
  exit 0
}
Write-Host "$MonitorSeconds 秒内状态不明，请手动检查手机并运行一键回滚。"
exit 4
