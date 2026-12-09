#requires -Version 5.1
<#
.SYNOPSIS
  阶段 2：在目标机（RTX Spark，Windows on ARM64，无网络）上一键安装离线包。

.DESCRIPTION
  在「Strata-StaffDeck-离线安装包」文件夹内运行（通常由「安装.bat」双击调用）：
    1. 按 manifest.json 校验包内文件（默认：小文件校 SHA256，大文件校大小；
       -VerifyModelHashes 时全部校 SHA256，28 GB 模型约需数分钟）
    2. 检测 NVIDIA 驱动，自动选引擎（驱动 ≥580 → CUDA13，否则 CUDA12；-ForceCuda12 强制）
    3. 静默安装 Strata 与 StaffDeck（静默参数未获官方文档确认 ⇒ 装完自动探测，
       探测不到回退图形界面，见 docs/UNVERIFIED.md U1/U2）
    4. 把引擎包预置到 %LOCALAPPDATA%\Strata\components\shapes\q4_lite\engine\
       （Strata 官方约定；失败时保留 tar.gz 供应用内「我已拥有文件」流程使用）
    5. 把 Ultra 模型拷到 文档\Strata\Models\（robocopy /J 大文件优化，可断点续拷）
    6. 启动两个应用，生成 安装报告.txt 与 对接StaffDeck-步骤.txt

.PARAMETER VerifyModelHashes
  对超过 150 MB 的大文件（含 28 GB 模型）也做完整 SHA256 校验（耗时数分钟）。

.PARAMETER ForceCuda12
  强制使用 CUDA 12 引擎（默认按驱动版本自动选；CUDA13 需驱动 580+）。

.PARAMETER Interactive
  不用静默参数，直接弹图形安装界面手动点（最稳妥，但需要人工跟随向导）。

.PARAMETER NoLaunch
  安装完成后不自动启动两个应用。

.PARAMETER NoPause
  结束时不等待回车（由「安装.bat」负责暂停）。

.EXAMPLE
  双击「安装.bat」即可。或：
  powershell -ExecutionPolicy Bypass -File .\install-offline.ps1 -VerifyModelHashes
#>
param(
    [switch]$VerifyModelHashes,
    [switch]$ForceCuda12,
    [switch]$Interactive,
    [switch]$NoLaunch,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'

# ---------- 输出辅助 ----------
function Write-Step([string]$m) { Write-Host ''; Write-Host "==> $m" -ForegroundColor Cyan }
function Write-Ok([string]$m)   { Write-Host "    [OK] $m" -ForegroundColor Green }
function Write-Wrn([string]$m)  { Write-Host "    [!] $m" -ForegroundColor Yellow }
function Write-Bad([string]$m)  { Write-Host "    [X] $m" -ForegroundColor Red }
function Format-Size([long]$b) {
    if ($b -ge 1GB) { return ('{0:N2} GB' -f ($b / 1GB)) }
    if ($b -ge 1MB) { return ('{0:N1} MB' -f ($b / 1MB)) }
    return ('{0:N0} KB' -f ($b / 1KB))
}

# ---------- 收集安装结果（写入报告） ----------
$script:Report = [ordered]@{
    Time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Steps = @()
}
function Add-Report([string]$step, [string]$result) {
    $script:Report.Steps += [pscustomobject]@{ Step = $step; Result = $result }
    Write-Host "    [报告] $step ：$result" -ForegroundColor Gray
}

# ---------- 定位离线包 ----------
$PkgDir = $PSScriptRoot
$FilesDir = Join-Path $PkgDir 'files'
$ManifestPath = Join-Path $PkgDir 'manifest.json'

if (-not (Test-Path -LiteralPath $ManifestPath)) {
    Write-Bad '找不到 manifest.json。本脚本必须在「Strata-StaffDeck-离线安装包」文件夹内运行（双击「安装.bat」即可）。'
    if (-not $NoPause) { Read-Host '按回车退出' }
    exit 1
}
if (-not (Test-Path -LiteralPath $FilesDir)) {
    Write-Bad "找不到 files\ 目录：$FilesDir。离线包不完整，请重新拷贝。"
    if (-not $NoPause) { Read-Host '按回车退出' }
    exit 1
}

# ---------- 步骤 1：校验包内文件 ----------
Write-Step '步骤 1/6：校验离线包文件'
$manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$bigThreshold = 150MB
$verifyCount = 0; $sizeOnlyCount = 0; $failCount = 0
foreach ($entry in $manifest.files) {
    $p = Join-Path $PkgDir ($entry.path -replace '/', '\')
    $name = $entry.path
    if (-not (Test-Path -LiteralPath $p)) {
        Write-Bad "缺失文件：$name（预期 $(Format-Size $entry.bytes)）⇒ 拷贝不完整，请重新拷贝整个文件夹。"
        $failCount++
        continue
    }
    $fi = Get-Item -LiteralPath $p
    if ($fi.Length -ne $entry.bytes) {
        Write-Bad "大小不符：$name（实际 $(Format-Size $fi.Length)，预期 $(Format-Size $entry.bytes)）⇒ 拷贝损坏，请重拷该文件。"
        $failCount++
        continue
    }
    $doHash = ($fi.Length -le $bigThreshold) -or $VerifyModelHashes
    if ($doHash) {
        Write-Host "    校验 SHA256：$name（$(Format-Size $fi.Length)）…"
        $h = (Get-FileHash -Path $p -Algorithm SHA256).Hash.ToLower()
        if ($h -ne $entry.sha256) {
            Write-Bad "SHA256 不符：$name ⇒ 文件损坏或被篡改，请勿继续安装，重新拷贝。"
            $failCount++
            continue
        }
        $verifyCount++
        Write-Ok "SHA256 相符：$name"
    }
    else {
        $sizeOnlyCount++
    }
}
if ($failCount -gt 0) {
    Write-Bad "校验失败 $failCount 项。修复方法：重新拷贝整个离线包（U 盘须为 NTFS/exFAT；FAT32 放不下 >4GB 单文件）。"
    if (-not $NoPause) { Read-Host '按回车退出' }
    exit 1
}
Write-Ok "校验通过：SHA256 校验 $verifyCount 项，大小校验 $sizeOnlyCount 项。"
Add-Report '包文件校验' "通过（SHA256 $verifyCount 项 / 大小 $sizeOnlyCount 项）"

# ---------- 步骤 2：检测 GPU / 驱动，选引擎 ----------
Write-Step '步骤 2/6：检测 NVIDIA 驱动并选择引擎'
$gpuName = '未知'; $driverVer = ''; $driverMajor = 0; $cudaVer = ''; $smiOk = $false
$smi = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if ($smi) {
    try {
        $smiOut = & nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader,nounits 2>$null
        if ($LASTEXITCODE -eq 0 -and $smiOut) {
            $parts = $smiOut[0] -split ','
            $gpuName = $parts[0].Trim(); $driverVer = $parts[1].Trim(); $vram = $parts[2].Trim()
            $smiOk = $true
            $hdr = & nvidia-smi 2>$null | Select-String -Pattern 'CUDA Version' | Select-Object -First 1
            if ($hdr) { $cudaVer = ($hdr.ToString() -replace '.*CUDA Version:\s*', '').Trim() }
        }
    } catch { }
}
if ($smiOk) {
    Write-Ok "GPU：$gpuName（显存 $vram MiB）驱动 $driverVer，CUDA $cudaVer"
    if ($driverVer -match '^(\d+)') { $driverMajor = [int]$Matches[1] }
    Add-Report 'GPU/驱动' "$gpuName，驱动 $driverVer，CUDA $cudaVer"
}
else {
    Write-Wrn '找不到 nvidia-smi 或查询失败（未装 NVIDIA 驱动？）。按默认 CUDA13 引擎处理，但引擎大概率无法运行。'
    Add-Report 'GPU/驱动' '未检测到 nvidia-smi（驱动缺失或异常）'
}

$useCuda12 = $ForceCuda12
if (-not $useCuda12 -and $smiOk -and $driverMajor -gt 0 -and $driverMajor -lt 580) {
    Write-Wrn "驱动 $driverVer < 580：CUDA13 引擎需驱动 580+，自动改用 CUDA12 引擎。"
    $useCuda12 = $true
}
if ($ForceCuda12) { Write-Wrn '-ForceCuda12：强制使用 CUDA12 引擎。' }

$cudaTag = 'cuda13'; if ($useCuda12) { $cudaTag = 'cuda12' }
$engineVer = '0.1.77'
$engineFolder = "$engineVer-windows-x86_64-cuda-$cudaTag"
$engineTar = Join-Path $FilesDir "strata-q4-lite-$engineFolder.tar.gz"
if (-not (Test-Path -LiteralPath $engineTar)) {
    Write-Bad "找不到引擎包：$engineTar。离线包不完整。"
    if (-not $NoPause) { Read-Host '按回车退出' }
    exit 1
}
Write-Ok "选用引擎：strata-q4-lite-$engineFolder.tar.gz（$(Format-Size (Get-Item -LiteralPath $engineTar).Length)）"
Add-Report '引擎选择' "strata-q4-lite-$engineFolder.tar.gz（驱动 $driverVer $(if ($useCuda12) { '<580 或强制' } else { '≥580' })）"

# ---------- 通用：探测已安装应用 ----------
function Find-AppExe([string]$baseName, [string[]]$dirs) {
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $exact = Get-ChildItem -LiteralPath $d -Filter "$baseName.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exact) { return $exact.FullName }
        $any = Get-ChildItem -LiteralPath $d -Filter '*.exe' -ErrorAction SilentlyContinue |
               Where-Object { $_.BaseName -match $baseName } | Select-Object -First 1
        if ($any) { return $any.FullName }
    }
    return $null
}

# ---------- 步骤 3：安装 Strata 与 StaffDeck ----------
Write-Step '步骤 3/6：安装 Strata 与 StaffDeck（按当前用户，无需管理员）'

$StrataExeDirs = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Strata'),
    (Join-Path $env:LOCALAPPDATA 'Strata'),
    (Join-Path $env:ProgramFiles 'Strata')
)
$StaffDeckExeDirs = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\StaffDeck'),
    (Join-Path $env:ProgramFiles 'StaffDeck'),
    (Join-Path $env:LOCALAPPDATA 'StaffDeck')
)

function Install-App {
    param([string]$SetupExe, [string]$Label, [string[]]$ExeDirs, [string[]]$SilentArgs)

    $exe = Find-AppExe -baseName ($Label.Split(' ')[0]) -dirs $ExeDirs
    if ($exe) { Write-Ok "$Label 已安装：$exe"; return $exe }

    if (-not (Test-Path -LiteralPath $SetupExe)) {
        Write-Bad "$Label 安装包不存在：$SetupExe"
        return $null
    }

    if ($Interactive) {
        Write-Host "    启动 $Label 图形安装向导（-Interactive），请按提示点击…" -ForegroundColor Yellow
        $proc = Start-Process -FilePath $SetupExe -Wait -PassThru
        Write-Host "    安装器退出（exit $($proc.ExitCode)）。"
    }
    else {
        Write-Host "    静默安装 $Label（$($SilentArgs -join ' ')）…"
        $proc = Start-Process -FilePath $SetupExe -ArgumentList $SilentArgs -Wait -PassThru
        Write-Host "    安装器退出（exit $($proc.ExitCode)）。"
    }

    # 静默参数未获官方文档确认 ⇒ 必须探测结果；探测不到就回退图形界面
    Start-Sleep -Seconds 2
    $exe = Find-AppExe -baseName ($Label.Split(' ')[0]) -dirs $ExeDirs
    if ($exe) { Write-Ok "$Label 安装成功：$exe"; return $exe }

    Write-Wrn "$Label 静默安装后未找到程序（静默参数可能不被该版本支持）。回退图形界面，请手动点完向导…"
    $proc = Start-Process -FilePath $SetupExe -Wait -PassThru
    Start-Sleep -Seconds 2
    $exe = Find-AppExe -baseName ($Label.Split(' ')[0]) -dirs $ExeDirs
    if ($exe) { Write-Ok "$Label 图形安装成功：$exe"; return $exe }

    Write-Bad "$Label 安装后仍未找到程序。请手动双击 $($SetupExe) 完成安装，然后重跑本脚本。"
    return $null
}

$StrataSetup = Join-Path $FilesDir 'Strata-0.2.29-windows-x64-setup.exe'
$StaffDeckSetup = Join-Path $FilesDir 'StaffDeck-windows-x64-setup.exe'

$StrataExe = Install-App -SetupExe $StrataSetup -Label 'Strata' -ExeDirs $StrataExeDirs -SilentArgs @('/S')
Add-Report 'Strata 安装' $(if ($StrataExe) { "成功：$StrataExe" } else { '失败，需手动安装后重跑' })

# StaffDeck 是 Inno Setup（官方 packaging/installer/ultrarag.iss + build_windows.ps1 证实）
# ⇒ 静默参数用 Inno 标准 /VERYSILENT；同样装完探测、失败回退
$StaffDeckExe = Install-App -SetupExe $StaffDeckSetup -Label 'StaffDeck' -ExeDirs $StaffDeckExeDirs `
    -SilentArgs @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART')
Add-Report 'StaffDeck 安装' $(if ($StaffDeckExe) { "成功：$StaffDeckExe" } else { '失败，需手动安装后重跑' })

# ---------- 步骤 4：预置引擎（Strata 官方约定路径） ----------
Write-Step '步骤 4/6：预置 q4_lite 引擎到 Strata 组件目录'
$EngineRoot = Join-Path $env:LOCALAPPDATA 'Strata\components\shapes\q4_lite\engine'
$EngineDest = Join-Path $EngineRoot $engineFolder
$EngineManifest = Join-Path $EngineDest 'engine-component.json'

if (Test-Path -LiteralPath $EngineManifest) {
    Write-Ok "引擎已预置（跳过）：$EngineDest"
    Add-Report '引擎预置' "已存在，跳过：$EngineDest"
}
else {
    $tar = Get-Command tar -ErrorAction SilentlyContinue
    if (-not $tar) {
        Write-Wrn '系统没有 tar 命令（Windows 10 1803+ 自带 bsdtar）。无法自动预置。'
        Write-Wrn "备选：打开 Strata → 引擎提示处选「我已拥有文件」→ 指向 $engineTar（官方流程）。"
        Add-Report '引擎预置' '无 tar，未预置；请用应用内「我已拥有文件」流程'
    }
    else {
        New-Item -ItemType Directory -Path $EngineRoot -Force | Out-Null
        Write-Host "    解包引擎（约 $(Format-Size (Get-Item -LiteralPath $engineTar).Length)，需 1–3 分钟）…"
        & tar -xzf $engineTar -C $EngineRoot
        if ($LASTEXITCODE -ne 0) {
            Write-Bad "tar 解包失败（exit $LASTEXITCODE）。引擎包可能损坏（但前面 SHA256 已核对，概率极低）。"
            Add-Report '引擎预置' "tar 解包失败 exit $LASTEXITCODE"
        }
        else {
            if (Test-Path -LiteralPath $EngineManifest) {
                Write-Ok "引擎预置成功：$EngineDest（含 engine-component.json）"
                Add-Report '引擎预置' "成功：$EngineDest"
            }
            else {
                # 包内顶层目录名与约定不符 ⇒ 找 engine-component.json 所在目录，改名到约定名
                $found = Get-ChildItem -LiteralPath $EngineRoot -Recurse -Filter 'engine-component.json' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($found) {
                    $srcDir = $found.DirectoryName
                    $srcName = Split-Path $srcDir -Leaf
                    Write-Wrn "引擎包顶层目录名为「$srcName」，与 Strata 约定的「$engineFolder」不符，尝试改名…"
                    if (Test-Path -LiteralPath $EngineDest) {
                        Write-Wrn '约定名目录已存在（内容不同？）。保留两者，请人工确认哪个是有效引擎。'
                    }
                    else {
                        Rename-Item -LiteralPath $srcDir -NewName $engineFolder
                        if (Test-Path -LiteralPath $EngineManifest) {
                            Write-Ok "引擎预置成功（已改名）：$EngineDest"
                            Add-Report '引擎预置' "成功（顶层目录 $srcName 改名为 $engineFolder）"
                        }
                        else {
                            Write-Wrn "改名后仍找不到 engine-component.json，请人工检查 $EngineRoot"
                            Add-Report '引擎预置' '改名后仍异常，需人工检查'
                        }
                    }
                }
                else {
                    Write-Wrn "解包后未找到 engine-component.json（包内部结构与官方源码约定不符 ⇒ UNVERIFIED U3）。"
                    Write-Wrn "备选：打开 Strata → 引擎提示处选「我已拥有文件」→ 指向 $engineTar（官方流程）。"
                    Add-Report '引擎预置' '未找到 engine-component.json；请用应用内「我已拥有文件」流程'
                }
            }
        }
    }
}
Write-Host "    说明：Strata 启动引擎时会按 engine-component.json 逐文件核对 SHA-256（官方源码约定）。" -ForegroundColor Gray
Write-Host "    若预置的引擎被拒，用应用内「我已拥有文件」流程指向 files\ 里的 tar.gz 即可（官方流程，必然可用）。" -ForegroundColor Gray

# ---------- 步骤 5：拷贝模型到 文档\Strata\Models ----------
Write-Step '步骤 5/6：拷贝 Ultra 模型到 文档\Strata\Models'
$ModelSrc = Join-Path $FilesDir 'models\Qwen4-35B-A3B-Ultra.strata'
$TokSrc = Join-Path $FilesDir 'models\tokenizer'
$DocsDir = [Environment]::GetFolderPath('MyDocuments')
$ModelDstDir = Join-Path $DocsDir 'Strata\Models'

if (-not (Test-Path -LiteralPath $ModelSrc)) {
    Write-Bad "找不到模型文件：$ModelSrc（打包时用了 -NoModel？重跑 prepare-offline-kit.ps1 补齐后重新拷贝）。"
    Add-Report '模型拷贝' '源文件缺失，未拷贝'
}
else {
    # 目标盘空间预检：模型 28.08 GB + tokenizer + 引擎余量
    $dstDriveLetter = [System.IO.Path]::GetPathRoot($ModelDstDir).TrimEnd('\')
    $dstDrive = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$dstDriveLetter'" -ErrorAction SilentlyContinue
    $modelSize = (Get-Item -LiteralPath $ModelSrc).Length
    $needBytes = $modelSize + 3GB
    if ($dstDrive -and $dstDrive.FreeSpace -lt $needBytes) {
        Write-Bad ("文档所在盘 {0} 空间不足：可用 {1}，需要至少 {2}（模型 {3} + 余量）。" -f `
            $dstDriveLetter, (Format-Size $dstDrive.FreeSpace), (Format-Size $needBytes), (Format-Size $modelSize))
        Write-Wrn '可把离线包所在盘之外的空间清理后重试，或联系打包者改用其他模型档位（Compact/Balanced 更小）。'
        Add-Report '模型拷贝' "失败：$dstDriveLetter 盘空间不足（可用 $(Format-Size $dstDrive.FreeSpace)）"
    }
    else {
        New-Item -ItemType Directory -Path $ModelDstDir -Force | Out-Null
        $modelDst = Join-Path $ModelDstDir 'Qwen4-35B-A3B-Ultra.strata'
        if ((Test-Path -LiteralPath $modelDst) -and ((Get-Item -LiteralPath $modelDst).Length -eq $modelSize)) {
            Write-Ok "模型已存在（跳过）：$modelDst"
            Add-Report '模型拷贝' "已存在，跳过：$modelDst"
        }
        else {
            Write-Host "    拷贝模型（28.08 GB，robocopy /J 大文件优化，约 10–30 分钟视磁盘速度）…"
            # robocopy 退出码 0–7 均为成功（位标志）；≥8 才是错误
            & robocopy (Split-Path $ModelSrc -Parent) $ModelDstDir 'Qwen4-35B-A3B-Ultra.strata' /J /NFL /NDL /NJH /NP /R:1 /W:1 | Out-Null
            $rc = $LASTEXITCODE
            if ($rc -ge 8) {
                Write-Bad "模型拷贝失败（robocopy exit $rc）。磁盘空间/权限问题？"
                Add-Report '模型拷贝' "失败：robocopy exit $rc"
            }
            else {
                Write-Ok "模型拷贝完成：$modelDst"
                Add-Report '模型拷贝' "成功：$modelDst（$(Format-Size $modelSize)）"
            }
        }
        # tokenizer 随模型放旁边（与 HuggingFace 仓库布局一致：模型文件 + tokenizer/ 同级）
        if (Test-Path -LiteralPath $TokSrc) {
            $tokDst = Join-Path $ModelDstDir 'tokenizer'
            & robocopy $TokSrc $tokDst /E /NFL /NDL /NJH /NP /R:1 /W:1 | Out-Null
            if ($LASTEXITCODE -lt 8) { Write-Ok "tokenizer 已拷贝：$tokDst" }
            else { Write-Wrn "tokenizer 拷贝异常（robocopy exit $LASTEXITCODE），可手动复制 files\models\tokenizer。" }
        }
        Write-Host '    注意：Strata 官方文档说「用应用显示的路径或 strata models list，别猜文件夹名」。' -ForegroundColor Gray
        Write-Host '    若 Strata 模型库没自动出现 Ultra，在模型界面选「使用我已有的模型文件」指向此文件夹。' -ForegroundColor Gray
    }
}

# ---------- 步骤 6：启动应用 + 健康检查 ----------
Write-Step '步骤 6/6：启动应用'
$StrataUp = $false; $StaffDeckUp = $false
if (-not $NoLaunch) {
    if ($StrataExe) {
        Write-Host '    启动 Strata…'
        Start-Process -FilePath $StrataExe | Out-Null
        $StrataUp = $true
    }
    if ($StaffDeckExe) {
        Write-Host '    启动 StaffDeck…'
        Start-Process -FilePath $StaffDeckExe | Out-Null
        $StaffDeckUp = $true
    }
    if (-not $StrataUp -and -not $StaffDeckUp) {
        Write-Wrn '未找到可启动的程序，跳过启动（先完成安装再重跑）。'
    }
}
else {
    Write-Wrn '-NoLaunch：跳过启动。'
}

# Strata 服务健康检查（注意：服务需要用户在 Strata 里选模型后手动启动，这里只探测一次）
Write-Host '    探测 Strata 服务 http://127.0.0.1:8080 …（服务未启动属正常，需先在 Strata 里启动模型）'
$serviceUp = $false
try {
    $null = Invoke-WebRequest -Uri 'http://127.0.0.1:8080' -UseBasicParsing -TimeoutSec 5 -ErrorAction Stop
    $serviceUp = $true
}
catch {
    if ($_.Exception.Response) { $serviceUp = $true }   # 有 HTTP 响应（哪怕 404）= 端口有人听
}
if ($serviceUp) {
    Write-Ok 'Strata 服务端口 8080 已在监听。'
    Add-Report 'Strata 服务' '端口 8080 在监听'
}
else {
    Write-Wrn '端口 8080 暂不可达（正常：需先在 Strata 界面选择 Ultra 模型并启动服务）。'
    Add-Report 'Strata 服务' '未启动（正常，待用户在 Strata 内手动启动模型服务）'
}

# ---------- 生成报告 ----------
Write-Step '生成安装报告与对接说明'
$ReportPath = Join-Path $PkgDir '安装报告.txt'
$Lines = @()
$Lines += 'Strata + StaffDeck 离线安装报告'
$Lines += ('=' * 60)
$Lines += "生成时间：$($script:Report.Time)"
$Lines += "机器：$env:COMPUTERNAME"
$Lines += "系统：$((Get-CimInstance Win32_OperatingSystem).Caption) Build $((Get-CimInstance Win32_OperatingSystem).BuildNumber)"
$Lines += "架构：$([Environment]::GetEnvironmentVariable('PROCESSOR_ARCHITECTURE', 'Machine'))（进程视角 $env:PROCESSOR_ARCHITECTURE）"
$Lines += "内存：$([math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)) GB"
$Lines += "GPU：$gpuName（驱动 $driverVer，CUDA $cudaVer）"
$Lines += ''
$Lines += '各步骤结果：'
foreach ($s in $script:Report.Steps) {
    $Lines += ("  - {0}：{1}" -f $s.Step, $s.Result)
}
$Lines += ''
$Lines += '磁盘状态：'
foreach ($d in (Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3')) {
    $Lines += ("  {0} 可用 {1} / 共 {2}" -f $d.DeviceID, (Format-Size $d.FreeSpace), (Format-Size $d.Size))
}
$Lines += ''
$Lines += '引擎说明：'
$Lines += "  预置目标：%LOCALAPPDATA%\Strata\components\shapes\q4_lite\engine\$engineFolder"
$Lines += '  若 Strata 启动引擎报 CUDA/驱动错误：'
$Lines += '    1) 核对驱动版本（≥580 用 CUDA13；否则重跑本脚本加 -ForceCuda12）'
$Lines += '    2) ARM64 上 x64 引擎经 Prism 转译，CUDA 大概率不可用（README 第三节）；'
$Lines += '       终极方案 = Linux 双系统（Strata 官方 linux-aarch64 引擎 + DGX_SPARK_LINUX.md 指南）'
$Lines += '    3) 引擎文件始终保留在 files\ 内，可在 Strata 引擎界面选「我已拥有文件」指向 tar.gz（官方流程）'
$Lines += ''
$Lines += '下一步：按「对接StaffDeck-步骤.txt」把 Strata 接入 StaffDeck。'
$Lines | Set-Content -LiteralPath $ReportPath -Encoding UTF8
Write-Ok "已生成：$ReportPath"

$StaffStepsPath = Join-Path $PkgDir '对接StaffDeck-步骤.txt'
$Lines2 = @()
$Lines2 += 'StaffDeck 对接 Strata（Qwen4-35B-A3B Ultra）步骤'
$Lines2 += ('=' * 60)
$Lines2 += ''
$Lines2 += '前提：Strata 已打开，并选择 Qwen4-35B-A3B（Ultra）模型 → 启动服务。'
$Lines2 += '（服务地址默认 http://127.0.0.1:8080，OpenAI 兼容）'
$Lines2 += ''
$Lines2 += '1. 打开 StaffDeck，用 admin / admin 登录（首次登录后请立即改密码）。'
$Lines2 += '   注：admin/admin 是官方文档对全新源码安装的记载；桌面版未实机核对（UNVERIFIED U6）。'
$Lines2 += '2. 进入 Admin → 模型配置 → 新增模型：'
$Lines2 += '   - Base URL：http://127.0.0.1:8080/v1'
$Lines2 += '   - 模型名称：与 Strata 中显示的模型名保持一致'
$Lines2 += '     （不确定就看 Strata「连接/Connect」页或模型库里的名字）'
$Lines2 += '   - API Key：Strata「连接/Connect」页显示的密钥（复制粘贴）'
$Lines2 += '3. 保存后，到数字员工画廊任选一个员工，发消息测试。'
$Lines2 += '4. 不回答？按 README 第四节排查表核对：Strata 服务在跑、地址/模型名/Key 三要素。'
$Lines2 | Set-Content -LiteralPath $StaffStepsPath -Encoding UTF8
Write-Ok "已生成：$StaffStepsPath"

Write-Step '全部完成'
Write-Host '    1) Strata 里选 Ultra 模型 → 启动服务'
Write-Host '    2) 按「对接StaffDeck-步骤.txt」配置 StaffDeck'
Write-Host '    3) 有问题看「安装报告.txt」与 README 第四节排查表'
Write-Host ''

if (-not $NoPause) { Read-Host '按回车退出' }