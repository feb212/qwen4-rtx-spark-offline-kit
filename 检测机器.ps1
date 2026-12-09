#requires -Version 5.1
<#
.SYNOPSIS
  目标机体检脚本：装之前跑一遍，确认内存/磁盘/GPU/驱动是否达标。

.DESCRIPTION
  检查项：
    1. 系统架构（ARM64 判定 + Prism 转译提示）
    2. 内存（建议 ≥60 GB；Ultra 模型约 28 GB + 引擎 + 系统）
    3. 磁盘空间（模型 28.08 GB；离线包本身约 31 GB）
    4. NVIDIA 驱动（CUDA13 引擎需驱动 ≥580；不达标用包内 CUDA12 引擎）
    5. curl.exe / tar 是否存在（打包机才需要，目标机仅提示）
  只打印结果，不写任何文件。双击「检测机器.bat」运行。

.PARAMETER NoPause
  结束时不等待回车（由「检测机器.bat」负责暂停）。
#>
param(
    [switch]$NoPause
)

$ErrorActionPreference = 'Continue'

function Write-Ok([string]$m)   { Write-Host "  [通过] $m" -ForegroundColor Green }
function Write-Wrn([string]$m)  { Write-Host "  [警告] $m" -ForegroundColor Yellow }
function Write-Bad([string]$m)  { Write-Host "  [不足] $m" -ForegroundColor Red }
function Format-Size([long]$b) {
    if ($b -ge 1GB) { return ('{0:N1} GB' -f ($b / 1GB)) }
    return ('{0:N0} MB' -f ($b / 1MB))
}

$pass = 0; $warn = 0; $fail = 0

Write-Host ''
Write-Host '==============================================' -ForegroundColor Cyan
Write-Host '  RTX Spark 目标机体检（Strata + StaffDeck）' -ForegroundColor Cyan
Write-Host '==============================================' -ForegroundColor Cyan

# ---------- 1. 系统 ----------
Write-Host ''
Write-Host '[1/5] 操作系统与架构' -ForegroundColor Cyan
$os = Get-CimInstance Win32_OperatingSystem
$arch = [Environment]::GetEnvironmentVariable('PROCESSOR_ARCHITECTURE', 'Machine')
Write-Host "  系统：$($os.Caption)  Build $($os.BuildNumber)"
Write-Host "  进程架构：$env:PROCESSOR_ARCHITECTURE（Machine 级：$arch）"
if ($arch -eq 'ARM64') {
    Write-Ok 'ARM64 原生系统（符合 RTX Spark 目标形态）。'
    $pass++
    Write-Wrn 'x64 程序（Strata 引擎、StaffDeck）经 Prism 转译运行，速度有损耗；'
    Write-Wrn 'x64 CUDA 推理在 Prism 下大概率不可用（README 第三节）。若实测不行，走 Linux 双系统方案。'
}
elseif ($arch -eq 'AMD64') {
    Write-Wrn '这是 x64 机器（不是 RTX Spark / ARM64？）。x64 上一切反而更简单，但请先确认目标机型。'
    $warn++
}
else {
    Write-Wrn "架构识别为「$arch」，无法确认是否为 ARM64。"
    $warn++
}
$osBuild = [int]$os.BuildNumber
if ($osBuild -ge 22621) { Write-Ok "系统版本 Build $osBuild ≥ 22621（Win11 22H2+，tar/curl 自带）。" ; $pass++ }
elseif ($osBuild -ge 17063) { Write-Wrn "系统版本 Build $osBuild（Win10 1709+）：自带 tar，但建议先确认 curl 存在。" ; $warn++ }
else { Write-Bad "系统版本过旧 Build $osBuild：可能缺 tar/curl，且不在官方支持范围。" ; $fail++ }

# ---------- 2. 内存 ----------
Write-Host ''
Write-Host '[2/5] 内存' -ForegroundColor Cyan
$cs = Get-CimInstance Win32_ComputerSystem
$ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
if ($ramGB -ge 60) { Write-Ok "内存 $ramGB GB ≥ 60 GB，可跑 Ultra（28 GB 模型 + 引擎 + 系统）。" ; $pass++ }
elseif ($ramGB -ge 40) { Write-Wrn "内存 $ramGB GB：Ultra 模型（28 GB）偏紧，建议改用 Compact/Balanced 档（找打包者确认）。" ; $warn++ }
else { Write-Bad "内存 $ramGB GB 不足：无法运行 28 GB 级模型。" ; $fail++ }

# ---------- 3. 磁盘 ----------
Write-Host ''
Write-Host '[3/5] 磁盘空间（模型 28.08 GB + 离线包约 31 GB）' -ForegroundColor Cyan
$drives = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3'
foreach ($d in $drives) {
    $freeGB = $d.FreeSpace / 1GB
    $label = "{0} 可用 {1} / 共 {2}" -f $d.DeviceID, (Format-Size $d.FreeSpace), (Format-Size $d.Size)
    if ($freeGB -ge 70) { Write-Ok "$label —— 充足（装完可删离线包）。" }
    elseif ($freeGB -ge 40) { Write-Wrn "$label —— 可用：能装模型（28 GB），但装完后建议删掉离线包腾空间。" }
    else { Write-Bad "$label —— 不足：放不下模型，请先清理或换大盘。" }
}

# ---------- 4. GPU / 驱动 ----------
Write-Host ''
Write-Host '[4/5] NVIDIA GPU 与驱动（CUDA13 引擎需驱动 ≥580）' -ForegroundColor Cyan
$smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if ($smi) {
    try {
        $smiOut = & nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader,nounits 2>$null
        if ($LASTEXITCODE -eq 0 -and $smiOut) {
            $parts = $smiOut[0] -split ','
            $gpuName = $parts[0].Trim(); $driverVer = $parts[1].Trim(); $vram = $parts[2].Trim()
            Write-Host "  GPU：$gpuName"
            Write-Host "  显存：$vram MiB"
            Write-Host "  驱动：$driverVer"
            $hdr = & nvidia-smi 2>$null | Select-String -Pattern 'CUDA Version' | Select-Object -First 1
            if ($hdr) { Write-Host "  CUDA：$(($hdr.ToString() -replace '.*CUDA Version:\s*', '').Trim())" }
            if ($driverVer -match '^(\d+)') {
                $major = [int]$Matches[1]
                if ($major -ge 580) {
                    Write-Ok "驱动 $driverVer ≥ 580：可用 CUDA13 引擎（推荐，性能更好）。"
                    $pass++
                }
                else {
                    Write-Wrn "驱动 $driverVer < 580：将自动改用包内 CUDA12 引擎（install-offline.ps1 已处理）。"
                    Write-Wrn '注意：CUDA12 引擎在 RTX Spark（Blackwell）上属兼容路线，官方标注用于较旧显卡；'
                    Write-Wrn '若 CUDA12 引擎报错，优先升级 NVIDIA 驱动到 580+ 再重试。'
                    $warn++
                }
            }
            else {
                Write-Wrn "驱动版本「$driverVer」无法解析，安装脚本会按默认（CUDA13）处理，请留意报告。"
                $warn++
            }
        }
        else {
            Write-Bad 'nvidia-smi 存在但查询失败：驱动异常。先重装/升级 NVIDIA 驱动再安装。'
            $fail++
        }
    }
    catch {
        Write-Bad "nvidia-smi 执行出错：$($_.Exception.Message)"
        $fail++
    }
}
else {
    Write-Bad '找不到 nvidia-smi：未装 NVIDIA 驱动或驱动不完整。Strata 引擎无法运行，请先装驱动。'
    $fail++
}

# ---------- 5. 工具 ----------
Write-Host ''
Write-Host '[5/5] 常用工具（目标机只需确认；打包机跑 prepare 脚本才必须）' -ForegroundColor Cyan
$curl = Get-Command curl.exe -ErrorAction SilentlyContinue
if ($curl) { Write-Ok 'curl.exe 存在（离线安装不需要下载，但打包机必须有）。' ; $pass++ }
else { Write-Wrn '无 curl.exe（目标机不影响安装，打包机需补）。' ; $warn++ }
$tar = Get-Command tar -ErrorAction SilentlyContinue
if ($tar) { Write-Ok 'tar 存在（引擎解包需要，Win10 1803+ 自带）。' ; $pass++ }
else { Write-Bad '无 tar：安装脚本无法解包引擎，需手动用 7-Zip 解到约定目录（见安装报告说明）。' ; $fail++ }

# ---------- 汇总 ----------
Write-Host ''
Write-Host '==============================================' -ForegroundColor Cyan
Write-Host "  体检结果：通过 $pass ／ 警告 $warn ／ 不足 $fail" -ForegroundColor Cyan
if ($fail -eq 0) {
    Write-Host '  基本满足安装条件，可运行「安装.bat」。' -ForegroundColor Green
}
elseif ($fail -le 2) {
    Write-Host '  有缺口但多半可补（装驱动/清磁盘）；补完重跑本体检。' -ForegroundColor Yellow
}
else {
    Write-Host '  缺口较大，请先解决上面的「不足」项再安装。' -ForegroundColor Red
}
Write-Host '==============================================' -ForegroundColor Cyan
Write-Host ''

if (-not $NoPause) { Read-Host '按回车退出' }