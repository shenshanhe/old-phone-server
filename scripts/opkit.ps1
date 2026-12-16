#Requires -Version 5.1
<#
.SYNOPSIS
  opkit.ps1 - 旧手机复活工具箱 v0.1（无需 Root）

.DESCRIPTION
  用 adb 完成：自检 / 基线快照 / 包名发现 / 按清单精简 / 一键回滚 / 服务器常驻设置。
  默认是 DRY-RUN，必须加 -Execute 才会真正改动手机。

.EXAMPLE
  pwsh ./scripts/opkit.ps1 check
  pwsh ./scripts/opkit.ps1 snapshot -Tag before
  pwsh ./scripts/opkit.ps1 discover miui
  pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe
  pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe -Execute
  pwsh ./scripts/opkit.ps1 restore -Execute
  pwsh ./scripts/opkit.ps1 server -On -Execute
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Command = 'help',
    [Parameter(Position = 1)][string]$Argument = '',
    [string]$Profile = '',
    [string]$Only = '',
    [string]$Tag = '',
    [string]$Adb = '',
    [string]$Serial = '',
    [switch]$Execute,
    [switch]$User,
    [switch]$System,
    [switch]$On,
    [switch]$Off,
    [switch]$Force,
    [switch]$AllowUninstall
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:AdbExe = $null
$script:SerialName = $null
$script:ProfileName = $Profile
$script:FilterOnly = $Only

# 无论如何都不会动的包：动了会开不了机 / 掉电话短信 / 系统崩
$script:Denylist = @(
    '^android$'
    '^androidhwext$'
    '^com\.android\.systemui$'
    '^com\.android\.settings$'
    '^com\.android\.settings\.intelligence$'
    '^com\.android\.phone$'
    '^com\.android\.shell$'
    '^com\.android\.packageinstaller$'
    '^com\.android\.permissioncontroller$'
    '^com\.android\.providers\..+$'
    '^com\.android\.bluetooth$'
    '^com\.android\.keyguard$'
    '^com\.android\.server\.telecom$'
    '^com\.android\.incallui$'
    '^com\.android\.externalstorage$'
    '^com\.android\.documentsui$'
    '^com\.android\.inputmethod\..+$'
    '^com\.android\.webview$'
    '^com\.google\.android\.webview$'
    '^com\.google\.android\.packageinstaller$'
    '^com\.google\.android\.permissioncontroller$'
    '^com\.huawei\.android\.launcher$'
    '^com\.miui\.home$'
    '^com\.android\.launcher.*$'
)

# ---------------------------------------------------------------- 输出小工具

function Write-Head([string]$Text) {
    Write-Host ''
    Write-Host "== $Text ==" -ForegroundColor Cyan
}
function Write-Ok([string]$Text) { Write-Host "  [OK]   $Text" -ForegroundColor Green }
function Write-Miss([string]$Text) { Write-Host "  [MISS] $Text" -ForegroundColor DarkGray }
function Write-Skip([string]$Text) { Write-Host "  [SKIP] $Text" -ForegroundColor Yellow }
function Write-Fail([string]$Text) { Write-Host "  [FAIL] $Text" -ForegroundColor Red }
function Write-Plan([string]$Text) { Write-Host "  [PLAN] $Text" -ForegroundColor DarkCyan }
function Write-Info([string]$Text) { Write-Host "  $Text" -ForegroundColor Gray }
# 中文在终端里占两格，-f 按字符数补空格会歪，这里按显示宽度算
function Get-DisplayWidth([string]$Text) {
    $w = 0
    foreach ($ch in $Text.ToCharArray()) {
        $c = [int]$ch
        if (($c -ge 0x1100 -and $c -le 0x115F) -or
            ($c -ge 0x2E80 -and $c -le 0xA4CF) -or
            ($c -ge 0xAC00 -and $c -le 0xD7A3) -or
            ($c -ge 0xF900 -and $c -le 0xFAFF) -or
            ($c -ge 0xFE30 -and $c -le 0xFE6F) -or
            ($c -ge 0xFF00 -and $c -le 0xFF60) -or
            ($c -ge 0xFFE0 -and $c -le 0xFFE6)) { $w += 2 }
        else { $w += 1 }
    }
    return $w
}

function Write-Row([string]$Key, $Value) {
    $pad = 12 - (Get-DisplayWidth $Key)
    if ($pad -lt 1) { $pad = 1 }
    Write-Host ("  {0}{1}{2}" -f $Key, (' ' * $pad), $Value)
}

# ---------------------------------------------------------------- adb 基础

function Resolve-AdbExe {
    if ($Adb -ne '') {
        if (-not (Test-Path -LiteralPath $Adb)) { throw "找不到 adb: $Adb" }
        return (Resolve-Path -LiteralPath $Adb).Path
    }
    $c = Get-Command adb -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }

    $cands = @()
    if ($env:LOCALAPPDATA) { $cands += (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe') }
    if ($env:USERPROFILE) { $cands += (Join-Path $env:USERPROFILE 'platform-tools\adb.exe') }
    $cands += @(
        'C:\adb\adb.exe'
        'C:\platform-tools\adb.exe'
        '/usr/local/bin/adb'
        '/opt/homebrew/bin/adb'
        '/usr/bin/adb'
    )
    foreach ($p in $cands) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    throw "没找到 adb。请安装 Android platform-tools 并加入 PATH，或用 -Adb <adb路径> 指定。"
}

function Invoke-Adb {
    param([string[]]$AdbArgs)
    $base = @()
    if ($script:SerialName) { $base = @('-s', $script:SerialName) }
    $all = $base + $AdbArgs
    $out = & $script:AdbExe @all 2>&1
    return @($out | ForEach-Object { "$_" })
}

function Invoke-Shell([string]$Cmd) {
    $lines = Invoke-Adb @('shell', $Cmd)
    return ($lines -join "`n").Trim()
}

function Connect-Device {
    $script:AdbExe = Resolve-AdbExe

    $raw = @(Invoke-Adb @('devices'))
    $declared = @($raw | Where-Object { $_.Trim() -ne '' -and $_ -notmatch 'List of devices' -and $_ -notmatch '^\*' })
    $script:SerialName = $null

    $online = @()
    foreach ($d in $declared) {
        $parts = @($d.Trim() -split '\s+')
        if ($parts.Count -ge 2 -and $parts[1] -eq 'device') { $online += $parts[0] }
    }

    if ($online.Count -eq 0) {
        if ($declared.Count -gt 0) {
            throw "设备在线状态异常：$($declared -join ' | ')。若显示 unauthorized，请在手机上点「允许 USB 调试」。"
        }
        throw "没检测到设备。检查三点：USB 线是否支持数据传输、开发者选项里的「USB 调试」是否打开、手机上是否点了「允许」。"
    }

    if ($Serial -ne '') {
        if ($online -notcontains $Serial) { throw "设备 $Serial 不在线。当前在线：$($online -join ', ')" }
        $script:SerialName = $Serial
    }
    elseif ($online.Count -eq 1) {
        $script:SerialName = $online[0]
    }
    else {
        throw "检测到多台设备：$($online -join ', ')。请用 -Serial <序列号> 指定其一。"
    }
    return $script:SerialName
}

# ---------------------------------------------------------------- 采集

function Get-Prop([string]$Key) { return (Invoke-Shell "getprop $Key") }

function Get-PackageSet {
    param([string]$Kind = '')
    switch ($Kind) {
        'system' { $cmd = 'pm list packages -s' }
        'user' { $cmd = 'pm list packages -3' }
        'disabled' { $cmd = 'pm list packages -d' }
        'enabled' { $cmd = 'pm list packages -e' }
        default { $cmd = 'pm list packages' }
    }
    $raw = Invoke-Shell $cmd
    $set = @{}
    foreach ($l in ($raw -split "`n")) {
        $t = $l.Trim()
        if ($t -match '^package:(.+)$') { $set[$matches[1]] = $true }
    }
    return $set
}

function Get-Metrics {
    $memRaw = Invoke-Shell 'cat /proc/meminfo'
    $memTotal = 0.0
    $memAvail = 0.0
    $memFree = 0.0
    foreach ($l in ($memRaw -split "`n")) {
        if ($l -match '^MemTotal:\s+(\d+)') { $memTotal = [double]$matches[1] }
        if ($l -match '^MemAvailable:\s+(\d+)') { $memAvail = [double]$matches[1] }
        if ($l -match '^MemFree:\s+(\d+)') { $memFree = [double]$matches[1] }
    }
    if ($memAvail -eq 0) { $memAvail = $memFree }

    $size = ''
    $used = ''
    $avail = ''
    $usePct = ''
    foreach ($l in ((Invoke-Shell 'df -h /data') -split "`n")) {
        if ($l -match '/data') {
            $p = @($l -split '\s+' | Where-Object { $_ -ne '' })
            if ($p.Count -ge 5) { $size = $p[1]; $used = $p[2]; $avail = $p[3]; $usePct = $p[4] }
        }
    }

    $level = 0
    $temp = 0
    foreach ($l in ((Invoke-Shell 'dumpsys battery') -split "`n")) {
        if ($l -match 'level:\s+(\d+)') { $level = [int]$matches[1] }
        if ($l -match 'temperature:\s+(\d+)') { $temp = [int]$matches[1] }
    }

    $all = Get-PackageSet ''
    $dis = Get-PackageSet 'disabled'

    return [pscustomobject]@{
        Brand        = (Get-Prop 'ro.product.brand')
        Model        = (Get-Prop 'ro.product.model')
        Android      = (Get-Prop 'ro.build.version.release')
        Sdk          = (Get-Prop 'ro.build.version.sdk')
        Rom          = (Get-Prop 'ro.build.display.id')
        MemTotalMB   = [int][math]::Round($memTotal / 1024)
        MemAvailMB   = [int][math]::Round($memAvail / 1024)
        DataSize     = $size
        DataUsed     = $used
        DataAvail    = $avail
        DataUsePct   = $usePct
        BatteryLevel = $level
        BatteryTemp  = [math]::Round($temp / 10, 1)
        PkgTotal     = $all.Count
        PkgDisabled  = $dis.Count
    }
}

# ---------------------------------------------------------------- 命令：check

function Cmd-Check {
    Write-Head '环境检查'
    try { $script:AdbExe = Resolve-AdbExe } catch { Write-Fail $_.Exception.Message; return }
    Write-Ok "adb: $script:AdbExe"
    $ver = @(Invoke-Adb @('version')) | Select-Object -First 1
    Write-Info "版本: $ver"

    $devSerial = ''
    try { $devSerial = Connect-Device } catch { Write-Fail $_.Exception.Message; return }
    Write-Ok "设备: $devSerial"

    Write-Head '设备信息'
    $m = Get-Metrics
    Write-Row '机型' ("{0} {1}" -f $m.Brand, $m.Model)
    Write-Row '系统' ("Android {0} (SDK {1})" -f $m.Android, $m.Sdk)
    Write-Row '固件' $m.Rom
    Write-Row '内存' ("{0} MB 可用 / {1} MB 总" -f $m.MemAvailMB, $m.MemTotalMB)
    Write-Row '存储' ("{0} 已用 / {1}（{2}）" -f $m.DataUsed, $m.DataSize, $m.DataUsePct)
    Write-Row '电池' ("{0}%  {1}C" -f $m.BatteryLevel, $m.BatteryTemp)
    Write-Row '包总数' $m.PkgTotal
    Write-Row '已禁用' $m.PkgDisabled
    $imeNow = (Invoke-Shell 'settings get secure default_input_method').Trim()
    if ($imeNow -ne '') { Write-Row '输入法' $imeNow }

    Write-Head '下一步'
    Write-Info '1) pwsh ./scripts/opkit.ps1 snapshot -Tag before      # 留基线'
    Write-Info '2) pwsh ./scripts/opkit.ps1 discover miui            # 找你这台机器的包名'
    Write-Info '3) pwsh ./scripts/opkit.ps1 apply -Profile aosp/safe  # 先 dry-run，看清单'
}

# ---------------------------------------------------------------- 命令：snapshot

function Cmd-Snapshot {
    Connect-Device | Out-Null
    $m = Get-Metrics

    $dir = Join-Path $script:RepoRoot 'reports'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
    $suffix = ''
    if ($Tag -ne '') { $suffix = '_' + ($Tag -replace '[^\w\-]', '-') }
    $fileName = "$stamp$suffix.txt"
    $file = Join-Path $dir $fileName

    $lines = @(
        'opkit snapshot v0.1'
        "time         : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        "device       : $($m.Brand) $($m.Model)"
        "android      : $($m.Android) (SDK $($m.Sdk))"
        "rom          : $($m.Rom)"
        "mem_total_mb : $($m.MemTotalMB)"
        "mem_avail_mb : $($m.MemAvailMB)"
        "data_size    : $($m.DataSize)"
        "data_used    : $($m.DataUsed)"
        "data_avail   : $($m.DataAvail)"
        "data_use     : $($m.DataUsePct)"
        "battery      : $($m.BatteryLevel)% / $($m.BatteryTemp)C"
        "pkg_total    : $($m.PkgTotal)"
        "pkg_disabled : $($m.PkgDisabled)"
        "tag          : $Tag"
    )
    Set-Content -LiteralPath $file -Value $lines -Encoding UTF8

    $csv = Join-Path $dir 'report.csv'
    if (-not (Test-Path -LiteralPath $csv)) {
        $header = 'time,device,android,mem_total_mb,mem_avail_mb,data_used,data_avail,battery_level,battery_temp_c,pkg_total,pkg_disabled,note'
        Set-Content -LiteralPath $csv -Value $header -Encoding UTF8
    }
    $row = '{0},"{1} {2}",{3},{4},{5},"{6}","{7}",{8},{9},{10},{11},"{12}"' -f `
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m.Brand, $m.Model, $m.Android, `
        $m.MemTotalMB, $m.MemAvailMB, $m.DataUsed, $m.DataAvail, `
        $m.BatteryLevel, $m.BatteryTemp, $m.PkgTotal, $m.PkgDisabled, $Tag
    Add-Content -LiteralPath $csv -Value $row -Encoding UTF8

    Write-Head '快照完成'
    Write-Ok "写入 reports/$fileName"
    Write-Info '已追加到 reports/report.csv（Excel 可直接打开对比）'
    Write-Row '可用内存' ("{0} MB / {1} MB" -f $m.MemAvailMB, $m.MemTotalMB)
    Write-Row '存储' ("{0} 已用 / {1}" -f $m.DataUsed, $m.DataSize)
    Write-Row '包总数' $m.PkgTotal
    Write-Row '已禁用' $m.PkgDisabled
}

# ---------------------------------------------------------------- 命令：list / discover

function Cmd-List {
    Connect-Device | Out-Null
    $kind = ''
    $label = '全部'
    if ($User) { $kind = 'user'; $label = '三方' }
    if ($System) { $kind = 'system'; $label = '系统' }

    $set = Get-PackageSet $kind
    $keys = @($set.Keys | Sort-Object)
    Write-Head ("{0}包 {1} 个" -f $label, $keys.Count)
    foreach ($k in $keys) { Write-Host "  $k" }
}

function Cmd-Discover {
    if ($Argument -eq '') {
        Write-Fail '用法: opkit.ps1 discover <关键词>    例: discover miui / discover huawei / discover input'
        return
    }
    Connect-Device | Out-Null
    $all = Get-PackageSet ''
    $sys = Get-PackageSet 'system'
    $hit = @($all.Keys | Where-Object { $_ -like "*$Argument*" } | Sort-Object)

    Write-Head ("匹配 '$Argument' 的包：{0} 个" -f $hit.Count)
    if ($hit.Count -eq 0) {
        Write-Info '没匹配到。换个更短的词，比如 rom 厂商名、input、market、cloud。'
        return
    }
    foreach ($k in $hit) {
        $kind = '三方'
        if ($sys.ContainsKey($k)) { $kind = '系统' }
        Write-Host ("  {0,-48} {1}" -f $k, $kind)
    }
}

# ---------------------------------------------------------------- 清单解析

function Read-Profile {
    param([string]$Name)
    $f = $Name
    if ($f -notmatch '\.txt$') { $f = "$f.txt" }
    $path = Join-Path $script:RepoRoot (Join-Path 'profiles' $f)

    if (-not (Test-Path -LiteralPath $path)) {
        $pd = Join-Path $script:RepoRoot 'profiles'
        $avail = @()
        if (Test-Path -LiteralPath $pd) {
            $avail = @(Get-ChildItem -Path $pd -Recurse -Filter *.txt |
                    ForEach-Object { $_.FullName.Substring($pd.Length + 1).Replace('\', '/') })
        }
        throw "找不到清单 profiles/$f。可用清单：$($avail -join ', ')"
    }

    $items = @()
    foreach ($raw in (Get-Content -LiteralPath $path)) {
        $line = $raw.Trim()
        if ($line -eq '') { continue }
        if ($line.StartsWith('#')) { continue }

        $pkg = @($line -split '\s+')[0]
        if ($pkg -eq '') { continue }

        $comment = ''
        if ($line -match '#\s*(.+)$') { $comment = $matches[1].Trim() }

        $risk = 'low'
        if ($comment -match 'risk:(\w+)') { $risk = $matches[1].ToLower() }

        $action = 'disable'
        if ($comment -match 'action:(\w+)') { $action = $matches[1].ToLower() }

        $desc = $comment
        $desc = ($desc -replace '\|\s*risk:\w+', '')
        $desc = ($desc -replace '\|\s*action:\w+', '')
        $desc = ($desc -replace '\|\s*\[[^\]]*\]', '')
        $desc = $desc.Trim().TrimEnd('|').Trim()

        $items += [pscustomobject]@{
            Pkg    = $pkg
            Desc   = $desc
            Risk   = $risk
            Action = $action
        }
    }
    return $items
}

function Test-Denied([string]$Pkg) {
    foreach ($rx in $script:Denylist) {
        if ($Pkg -match $rx) { return $true }
    }
    return $false
}

# 每台设备一份状态文件，避免在 A 机上 restore 时去动 B 机的记录
function Get-StateFile([string]$Kind) {
    $dir = Join-Path $script:RepoRoot 'state'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $dev = 'unknown'
    if ($script:SerialName) { $dev = ($script:SerialName -replace '[^\w\-\.]', '_') }
    return (Join-Path $dir ("{0}-{1}.tsv" -f $Kind, $dev))
}

function Add-State([string]$Pkg, [string]$Action) {
    $f = Get-StateFile 'applied'
    $row = "{0}`t{1}`t{2}" -f $Pkg, $Action, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Add-Content -LiteralPath $f -Value $row -Encoding UTF8
}

# ---------------------------------------------------------------- 命令：apply

function Cmd-Apply {
    if ($script:ProfileName -eq '') {
        Write-Fail '用法: opkit.ps1 apply -Profile <aosp/safe | aosp/aggressive | miui/safe | miui/aggressive | emui/safe | server> [-Execute]'
        return
    }
    Connect-Device | Out-Null

    $items = @(Read-Profile $script:ProfileName)
    $installed = Get-PackageSet ''
    $disabledBefore = Get-PackageSet 'disabled'
    # 当前默认输入法：禁用它 = 手机没键盘，必须拦
    $currentIme = (Invoke-Shell 'settings get secure default_input_method').Trim()

    # 展开通配符，先把每条落成具体包名
    $plan = @()
    foreach ($it in $items) {
        if ($it.Pkg.EndsWith('*')) {
            $prefix = $it.Pkg.Substring(0, $it.Pkg.Length - 1)
            $hit = @($installed.Keys | Where-Object { $_.StartsWith($prefix) } | Sort-Object)
            if ($hit.Count -eq 0) {
                $plan += [pscustomobject]@{ Pkg = $it.Pkg; Desc = $it.Desc; Risk = $it.Risk; Action = $it.Action; Missing = $true }
            }
            foreach ($h in $hit) {
                $plan += [pscustomobject]@{ Pkg = $h; Desc = $it.Desc; Risk = $it.Risk; Action = $it.Action; Missing = $false }
            }
        }
        else {
            $missing = -not $installed.ContainsKey($it.Pkg)
            $plan += [pscustomobject]@{ Pkg = $it.Pkg; Desc = $it.Desc; Risk = $it.Risk; Action = $it.Action; Missing = $missing }
        }
    }

    if ($script:FilterOnly -ne '') {
        $plan = @($plan | Where-Object { $_.Pkg -eq $script:FilterOnly })
    }
    if ($plan.Count -eq 0) { Write-Skip '清单里没有可处理的条目'; return }

    Write-Head ("清单 {0}  ->  {1} 条" -f $script:ProfileName, $plan.Count)
    if (-not $Execute) {
        Write-Skip 'DRY-RUN：只打印，不改手机。确认无误后加 -Execute。'
    }

    $nDone = 0; $nSkip = 0; $nBlock = 0; $nMiss = 0

    foreach ($p in $plan) {
        if ($p.Missing) {
            Write-Miss ("{0,-44} 本机没有这个包" -f $p.Pkg)
            $nMiss++
            continue
        }
        if (Test-Denied $p.Pkg) {
            Write-Fail ("{0,-44} 命中内置黑名单，拒绝执行" -f $p.Pkg)
            $nBlock++
            continue
        }
        if ($currentIme -ne '' -and $currentIme.StartsWith($p.Pkg + '/')) {
            Write-Fail ("{0,-44} 这是当前正在用的输入法，关了就没键盘" -f $p.Pkg)
            $nBlock++
            continue
        }
        if ($p.Risk -eq 'high' -and -not $Force) {
            Write-Skip ("{0,-44} risk:high，需加 -Force" -f $p.Pkg)
            $nSkip++
            continue
        }
        if ($p.Action -eq 'uninstall' -and -not $AllowUninstall) {
            Write-Skip ("{0,-44} 卸载需加 -AllowUninstall" -f $p.Pkg)
            $nSkip++
            continue
        }

        if ($p.Action -eq 'uninstall') {
            $cmd = "pm uninstall -k --user 0 $($p.Pkg)"
        }
        else {
            $cmd = "pm disable-user --user 0 $($p.Pkg)"
        }

        if (-not $Execute) {
            Write-Plan ("{0,-44} {1}" -f $p.Pkg, $cmd)
            $nDone++
            continue
        }

        $out = Invoke-Shell $cmd
        if ($out -match 'Success' -or $out -match 'disabled-user' -or $out -match 'new state') {
            Write-Ok ("{0,-44} {1}" -f $p.Pkg, $p.Desc)
            Add-State $p.Pkg $p.Action
            $nDone++
        }
        else {
            Write-Fail ("{0,-44} {1}" -f $p.Pkg, $out)
            $nSkip++
        }
    }

    Write-Head '结果'
    Write-Info ("执行={0}  跳过={1}  黑名单={2}  本机无此包={3}" -f $nDone, $nSkip, $nBlock, $nMiss)

    if ($Execute) {
        $disAfter = Get-PackageSet 'disabled'
        Write-Info ("已禁用包数：{0} -> {1}" -f $disabledBefore.Count, $disAfter.Count)
        Write-Info '回滚：pwsh ./scripts/opkit.ps1 restore -Execute'
        Write-Info '建议立刻复测：pwsh ./scripts/opkit.ps1 snapshot -Tag after'
    }
}

# ---------------------------------------------------------------- 命令：restore

function Cmd-Restore {
    Connect-Device | Out-Null
    $f = Get-StateFile 'applied'

    if (-not (Test-Path -LiteralPath $f)) {
        Write-Skip ("没有这台设备的回滚记录（state/{0}），说明本工具还没在这台机器上执行过写操作。" -f (Split-Path -Leaf $f))
        return
    }

    $rows = @(Get-Content -LiteralPath $f | Where-Object { $_.Trim() -ne '' })
    $targets = $rows
    if ($script:FilterOnly -ne '') {
        $targets = @($rows | Where-Object { (@($_ -split "`t"))[0] -eq $script:FilterOnly })
    }
    if ($targets.Count -eq 0) { Write-Skip '没有需要回滚的记录'; return }

    Write-Head ("回滚 {0} 条" -f $targets.Count)
    if (-not $Execute) { Write-Skip 'DRY-RUN：只打印。加 -Execute 真执行。' }

    $okCount = 0
    $failCount = 0
    $failed = @()

    foreach ($r in $targets) {
        $cells = @($r -split "`t")
        $pkg = $cells[0]
        $act = 'disable'
        if ($cells.Count -ge 2 -and $cells[1] -ne '') { $act = $cells[1] }

        if ($act -eq 'uninstall') { $cmd = "cmd package install-existing $pkg" }
        else { $cmd = "pm enable $pkg" }

        if (-not $Execute) {
            Write-Plan ("{0,-44} {1}" -f $pkg, $cmd)
            continue
        }

        $out = Invoke-Shell $cmd
        $ok = ($out -match 'Success' -or $out -match 'new state: enabled' -or $out -match 'Package .* installed')

        if (-not $ok -and $act -eq 'uninstall') {
            $out2 = Invoke-Shell "pm install-existing $pkg"
            if ($out2 -match 'Success' -or $out2 -match 'installed') { $ok = $true }
            else { $out = "$out / $out2" }
        }

        if ($ok) {
            Write-Ok ("{0,-44} 已恢复" -f $pkg)
            $okCount++
        }
        else {
            Write-Fail ("{0,-44} {1}" -f $pkg, $out)
            $failCount++
            $failed += $r
        }
    }

    if ($Execute) {
        Write-Head '结果'
        Write-Info ("恢复={0}  失败={1}" -f $okCount, $failCount)

        $keep = @()
        if ($script:FilterOnly -ne '') {
            $keep = @($rows | Where-Object { (@($_ -split "`t"))[0] -ne $script:FilterOnly })
        }
        $keep = $keep + $failed

        if ($keep.Count -eq 0) {
            Remove-Item -LiteralPath $f -Force
            Write-Ok '回滚记录已清空（全部回滚完成）'
        }
        else {
            Set-Content -LiteralPath $f -Value $keep -Encoding UTF8
            Write-Info ("applied.tsv 保留 {0} 条待处理" -f $keep.Count)
        }

        $log = Get-StateFile 'restored'
        $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        foreach ($x in $targets) {
            if ($failed -contains $x) { continue }
            Add-Content -LiteralPath $log -Value ("{0}`t{1}" -f $x, $stamp) -Encoding UTF8
        }
    }
}

# ---------------------------------------------------------------- 命令：server / perf

function Cmd-Server {
    Connect-Device | Out-Null
    $mode = ''
    if ($On) { $mode = 'on' }
    if ($Off) { $mode = 'off' }
    if ($mode -eq '') {
        Write-Fail '用法: opkit.ps1 server -On|-Off [-Execute]'
        return
    }

    $steps = @()
    if ($mode -eq 'on') {
        $steps = @(
            @{ Cmd = 'svc power stayon true'; Note = '插电时保持唤醒' }
            @{ Cmd = 'settings put global wifi_sleep_policy 2'; Note = 'Wi-Fi 不休眠（部分 8.0+ 机型已废弃此开关）' }
            @{ Cmd = 'dumpsys deviceidle disable'; Note = '关闭 Doze 深度休眠（重启后失效，需再跑一次）' }
            @{ Cmd = 'settings put global auto_time 1'; Note = '保持网络对时，避免时间漂移导致证书报错' }
        )
    }
    else {
        $steps = @(
            @{ Cmd = 'svc power stayon false'; Note = '恢复按系统策略休眠' }
            @{ Cmd = 'settings put global wifi_sleep_policy 0'; Note = '恢复 Wi-Fi 默认策略' }
            @{ Cmd = 'dumpsys deviceidle enable'; Note = '恢复 Doze' }
        )
    }

    Write-Head ("服务器常驻模式：{0}" -f $mode.ToUpper())
    if (-not $Execute) { Write-Skip 'DRY-RUN：只打印。加 -Execute 真执行。' }

    foreach ($s in $steps) {
        if (-not $Execute) {
            Write-Host ("  > {0}" -f $s.Cmd) -ForegroundColor DarkCyan
            continue
        }
        $out = Invoke-Shell $s.Cmd
        if ($out -eq '' -or $out -match 'Success' -or $out -match 'now') {
            Write-Host ("  [OK]   {0}   ({1})" -f $s.Cmd, $s.Note) -ForegroundColor Green
        }
        else {
            Write-Host ("  [WARN] {0}   -> {1}" -f $s.Cmd, $out) -ForegroundColor Yellow
        }
    }

    if ($mode -eq 'on') {
        Write-Head '还差两步（手动）'
        Write-Info '1) 装 Termux（F-Droid 版），执行 termux-wake-lock，再按 termux/setup.md 起 sshd'
        Write-Info '2) pwsh ./scripts/opkit.ps1 apply -Profile server -Execute    # 关掉自动更新等'
    }
}

function Cmd-Perf {
    Connect-Device | Out-Null
    $keys = @('window_animation_scale', 'transition_animation_scale', 'animator_duration_scale')
    $val = '1'
    if ($On) { $val = '0' }
    if (-not $On -and -not $Off) { Write-Fail '用法: opkit.ps1 perf -On|-Off [-Execute]'; return }

    Write-Head ("动画缩放 -> {0}" -f $val)
    foreach ($k in $keys) {
        $cmd = "settings put global $k $val"
        if (-not $Execute) { Write-Host "  > $cmd" -ForegroundColor DarkCyan; continue }
        $out = Invoke-Shell $cmd
        if ($out -eq '') { Write-Host ("  [OK]   {0} = {1}" -f $k, $val) -ForegroundColor Green }
        else { Write-Host ("  [WARN] {0} -> {1}" -f $k, $out) -ForegroundColor Yellow }
    }
    Write-Info '注意：设置里手动改一次「动画程序时长」会把这里覆盖回去。'
}

# ---------------------------------------------------------------- help

function Show-Help {
    Write-Host ''
    Write-Host 'opkit.ps1 - 旧手机复活工具箱 v0.1（无需 Root）' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '  check                          环境与设备自检（只读）'
    Write-Host '  snapshot [-Tag 名字]           内存/存储/电池/包数快照，写入 reports/（只读）'
    Write-Host '  list [-User|-System]           列出包（只读）'
    Write-Host '  discover <关键词>              按关键词找包名（只读）'
    Write-Host '  apply -Profile <清单> [-Execute]   按清单精简，默认 dry-run'
    Write-Host '  restore [-Execute]             按本机的 state/applied-<序列号>.tsv 回滚'
    Write-Host '  server -On|-Off [-Execute]     服务器常驻设置'
    Write-Host '  perf -On|-Off [-Execute]       关闭/恢复系统动画'
    Write-Host ''
    Write-Host '  通用参数  -Serial <序列号>   -Adb <adb路径>   -Only <包名>   -Force   -AllowUninstall'
    Write-Host ''
    Write-Host '  清单示例  aosp/safe  aosp/aggressive  miui/safe  miui/aggressive  emui/safe  server'
    Write-Host ''
}

# ---------------------------------------------------------------- 分发

try {
    switch ($Command.ToLower()) {
        'check' { Cmd-Check }
        'snapshot' { Cmd-Snapshot }
        'list' { Cmd-List }
        'discover' { Cmd-Discover }
        'apply' { Cmd-Apply }
        'restore' { Cmd-Restore }
        'server' { Cmd-Server }
        'perf' { Cmd-Perf }
        'help' { Show-Help }
        '--help' { Show-Help }
        '-h' { Show-Help }
        default {
            Write-Fail "未知命令: $Command"
            Show-Help
            exit 2
        }
    }
}
catch {
    Write-Host ''
    Write-Fail $_.Exception.Message
    exit 1
}