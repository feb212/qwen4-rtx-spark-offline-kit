#requires -Version 5.1
<#
.SYNOPSIS
  阶段 1：在能上网的电脑上打包「Strata + StaffDeck 完全离线安装包」。

.DESCRIPTION
  下载并校验以下官方文件，组装成 out\Strata-StaffDeck-离线安装包\：
    - Strata 0.2.29 Windows x64 安装包（官方文档：按当前用户安装，无需管理员）
    - strata-q4-lite 0.1.77 引擎 CUDA13 / CUDA12 双版本（Qwen4 .strata 模型所需）
    - StaffDeck 1.0.0 Windows x64 安装包（Inno Setup，按当前用户安装）
    - Qwen4-35B-A3B-Ultra.strata 模型（28.08 GB）+ tokenizer 全套

  所有下载用 curl 断点续传；SHA256 用「脚本内置已知哈希 × 官方 SHA256SUMS.txt」双重比对。
  内置哈希核对日期：2026-12-09（GitHub Release API / 官方 SHA256SUMS.txt /
  HuggingFace 经 hf-mirror.com），逐项见 docs/SOURCES.md。

.PARAMETER Mirror
  HuggingFace 镜像域名（不含 https:// 与路径）。国内直连慢/不通时用 hf-mirror.com。
  默认直连 huggingface.co。GitHub Release 下载不走此参数。

.PARAMETER NoModel
  跳过模型（约 28 GB），只打包程序（约 3 GB）。之后重跑本脚本会自动补齐模型。

.PARAMETER OutDir
  输出目录，默认 <脚本所在目录>\out。

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\prepare-offline-kit.ps1
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\prepare-offline-kit.ps1 -Mirror hf-mirror.com
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\prepare-offline-kit.ps1 -NoModel
#>
param(
    [string]$Mirror = '',
    [switch]$NoModel,
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'

# ---------- 输出辅助 ----------
function Write-Step([string]$m) { Write-Host ''; Write-Host "==> $m" -ForegroundColor Cyan }
function Write-Ok([string]$m)   { Write-Host "    [OK] $m" -ForegroundColor Green }
function Write-Wrn([string]$m)  { Write-Host "    [!] $m" -ForegroundColor Yellow }
function Write-Bad([string]$m)  { Write-Host "    [X] $m" -ForegroundColor Red }

# ---------- 环境检查 ----------
$OnWindows = ($env:OS -eq 'Windows_NT')
$CurlCmd = 'curl'
if ($OnWindows) {
    $found = $null
    foreach ($c in @('curl.exe', 'curl')) {
        $f = Get-Command $c -ErrorAction SilentlyContinue
        if ($f) { $found = $f.Source; break }
    }
    if (-not $found) {
        Write-Bad '找不到 curl。Windows 10 1803+ 自带 curl.exe；老系统请安装 curl 或改用带 curl 的环境。'
        exit 1
    }
    $CurlCmd = $found
}
else {
    if (-not (Get-Command curl -ErrorAction SilentlyContinue)) {
        Write-Bad '找不到 curl，请先安装（apt/brew 均自带或可装）。'
        exit 1
    }
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLower()
}

function Read-Sha256Sums([string]$Path) {
    $map = @{}
    if (-not (Test-Path $Path)) { return $map }
    foreach ($line in (Get-Content -LiteralPath $Path)) {
        $line = $line.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        $parts = $line -split '\s+', 2
        if ($parts.Count -ge 2) { $map[$parts[1].Trim().ToLower()] = $parts[0].Trim().ToLower() }
    }
    return $map
}

# ---------- 下载（断点续传） ----------
function Invoke-Download {
    param([string]$Url, [string]$Dest, [long]$ExpectedSize = -1)

    $dir = Split-Path $Dest -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $name = Split-Path $Dest -Leaf

    if ((Test-Path -LiteralPath $Dest) -and ($ExpectedSize -gt 0)) {
        $cur = (Get-Item -LiteralPath $Dest).Length
        if ($cur -eq $ExpectedSize) { Write-Ok "已存在且大小相符，跳过：$name"; return }
        if ($cur -gt $ExpectedSize) {
            Write-Wrn "文件比预期大（$cur > $ExpectedSize），删除重下：$name"
            Remove-Item -LiteralPath $Dest -Force
        }
        elseif ($cur -gt 0) {
            Write-Host "    断点续传：$name（已有 $cur / $ExpectedSize 字节）"
        }
    }

    $resume = (Test-Path -LiteralPath $Dest) -and ((Get-Item -LiteralPath $Dest).Length -gt 0)
    Write-Host "    下载：$name"
    if ($resume) {
        & $CurlCmd --location --fail --retry 5 --retry-delay 3 --connect-timeout 30 --continue-at - --output $Dest $Url
    }
    else {
        & $CurlCmd --location --fail --retry 5 --retry-delay 3 --connect-timeout 30 --output $Dest $Url
    }
    if ($LASTEXITCODE -ne 0) {
        if ($resume) {
            Write-Wrn "续传失败（curl exit $LASTEXITCODE），删除后完整重下…"
            Remove-Item -LiteralPath $Dest -Force -ErrorAction SilentlyContinue
            & $CurlCmd --location --fail --retry 5 --retry-delay 3 --connect-timeout 30 --output $Dest $Url
            if ($LASTEXITCODE -ne 0) { throw "下载失败：$Url（curl exit $LASTEXITCODE）" }
        }
        else {
            throw "下载失败：$Url（curl exit $LASTEXITCODE）"
        }
    }

    if ($ExpectedSize -gt 0) {
        $cur = (Get-Item -LiteralPath $Dest).Length
        if ($cur -ne $ExpectedSize) {
            throw "下载后大小不符：$name（实际 $cur，预期 $ExpectedSize）"
        }
        Write-Ok "大小相符：$name（$cur 字节）"
    }
}

function Assert-Verified {
    param([string]$Path, [long]$ExpectedSize, [string]$ExpectedSha)
    $fi = Get-Item -LiteralPath $Path
    if ($fi.Length -ne $ExpectedSize) {
        throw "大小不符：$(Split-Path $Path -Leaf)（实际 $($fi.Length)，预期 $ExpectedSize）"
    }
    Write-Host "    校验 SHA256（大文件约需 1–3 分钟）：$(Split-Path $Path -Leaf)…"
    $h = Get-Sha256 $Path
    if ($h -ne $ExpectedSha) {
        throw "SHA256 不符：$(Split-Path $Path -Leaf)`n      实际 $h`n      预期 $ExpectedSha`n      ⇒ 文件损坏或来源被篡改，请勿分发，重新下载。"
    }
    Write-Ok "SHA256 相符：$(Split-Path $Path -Leaf)"
}

# ---------- 路径与常量 ----------
if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot 'out' }
if (-not [System.IO.Path]::IsPathRooted($OutDir)) { $OutDir = Join-Path $PSScriptRoot $OutDir }
$PkgDir   = Join-Path $OutDir 'Strata-StaffDeck-离线安装包'
$FilesDir = Join-Path $PkgDir 'files'
$ModelsDir = Join-Path $FilesDir 'models'
$TokDir   = Join-Path $ModelsDir 'tokenizer'

$StrataRelease   = 'https://github.com/Niko1221/Strata/releases/download/v0.2.29'
$StaffDeckRelease = 'https://github.com/OpenBMB/StaffDeck/releases/download/v1.0.0'
$hfHost = 'huggingface.co'
if ($Mirror) { $hfHost = ($Mirror -replace '^https?://', '' -replace '/.*$', '').Trim('/') }
$HfBase = "https://$hfHost/strata-engine/Qwen4-35B-A3B-Strata/resolve/main"

# 内置已知哈希（2026-12-09 核对官方源，见 docs/SOURCES.md）
$Known = @{
    'Strata-0.2.29-windows-x64-setup.exe' = @{
        Url = "$StrataRelease/Strata-0.2.29-windows-x64-setup.exe"
        Size = 104398241L
        Sha256 = 'ee51b93df5ef0d445b1226ab2429ac0eabbe085385381bc356b684cd36c72d29'
    }
    'strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz' = @{
        Url = "$StrataRelease/strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz"
        Size = 694765674L
        Sha256 = '01fadbf3d2e33d00c9a1be936c80a99563525a59e82b1d6fd6141341fc52b808'
    }
    'strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda12.tar.gz' = @{
        Url = "$StrataRelease/strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda12.tar.gz"
        Size = 1165028368L
        Sha256 = '7960a610a567d6cc3c3c14e5ca88edac75b2de9f51f4d9be1f95165d7638db8a'
    }
    'StaffDeck-windows-x64-setup.exe' = @{
        Url = "$StaffDeckRelease/StaffDeck-windows-x64-setup.exe"
        Size = 697544062L
        Sha256 = 'bb9131becf2e8c111ea6c4f2854d3aff21e521cc6255b125b4df72e3fa4484e7'
    }
    'models/Qwen4-35B-A3B-Ultra.strata' = @{
        Rel = 'Qwen4-35B-A3B-Ultra.strata'
        Size = 28078309376L
        Sha256 = '63c6473c4e561457590e9b209ad6b0366011a60fdec12f6d74781e2bb2205438'
    }
    'models/tokenizer/tokenizer.json' = @{
        Rel = 'tokenizer/tokenizer.json'
        Size = 13305274L
        Sha256 = 'acfb8b5f1aefe5b6705cb33f4bd82e0525efcd6c26658f26a15397696983262e'
    }
    'models/tokenizer/tokenizer_config.json' = @{
        Rel = 'tokenizer/tokenizer_config.json'
        Size = 8645L
        Sha256 = '316eca8075beddb07a7b31357de252d0a208b9e550d44ec723459e46c8dafda9'
    }
    'models/tokenizer/chat_template.jinja' = @{
        Rel = 'tokenizer/chat_template.jinja'
        Size = 11897L
        Sha256 = '33d8fe1cbc49b3320af4afe54b00b9cb14dbf26745e2284fa601bbf46eb958e0'
    }
    'models/tokenizer/generation_config.json' = @{
        Rel = 'tokenizer/generation_config.json'
        Size = 201L
        Sha256 = 'fd7aeda4b1c5c23c80381ab32a06bde66a1da9a0266a3ae75eff7395c83a09fc'
    }
    'models/tokenizer/tiktoken.model' = @{
        Rel = 'tokenizer/tiktoken.model'
        Size = 4827458L
        Sha256 = '0962a705e31bbe4a227efd28017240ad97378a5aeb16ea0fa0b818048dda7315'
    }
}

# 参考文件（无内置哈希；下载后计算哈希写入 manifest，并与官方清单交叉核对）
$RefFiles = @(
    @{ Name = 'Strata-SHA256SUMS.txt';        Url = "$StrataRelease/SHA256SUMS.txt";           Dest = (Join-Path $FilesDir 'Strata-SHA256SUMS.txt') }
    @{ Name = 'Strata-install-manifest.txt';  Url = "$StrataRelease/install-manifest.txt";     Dest = (Join-Path $FilesDir 'Strata-install-manifest.txt') }
    @{ Name = 'Strata-latest.json';           Url = "$StrataRelease/latest.json";              Dest = (Join-Path $FilesDir 'Strata-latest.json') }
    @{ Name = 'models-SHA256SUMS.txt';        Url = "$HfBase/SHA256SUMS.txt";                  Dest = (Join-Path $ModelsDir 'SHA256SUMS.txt') }
    @{ Name = 'tokenizer-SHA256SUMS.txt';     Url = "$HfBase/tokenizer/SHA256SUMS.txt";        Dest = (Join-Path $TokDir 'SHA256SUMS.txt') }
)

# ---------- 磁盘空间预检 ----------
$NeedBytes = 0L
foreach ($k in $Known.Keys) { $NeedBytes += $Known[$k].Size }
if ($NoModel) {
    $NeedBytes = 0L
    foreach ($k in $Known.Keys) { if ($k -notlike 'models/*') { $NeedBytes += $Known[$k].Size } }
}
$probeDir = $OutDir
if (-not (Test-Path $probeDir)) { New-Item -ItemType Directory -Path $probeDir -Force | Out-Null }
if ($OnWindows) {
    $probeDrive = (New-Object -ComObject Scripting.FileSystemObject).GetDrive([System.IO.Path]::GetFullPath($probeDir)).DriveLetter
    $drive = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='${probeDrive}:'" -ErrorAction SilentlyContinue
    if ($drive) {
        $freeGB = [math]::Round($drive.FreeSpace / 1GB, 1)
        $needGB = [math]::Round($NeedBytes / 1GB, 1)
        if ($drive.FreeSpace -lt $NeedBytes) {
            Write-Bad ("输出盘 {0}: 空间不足：可用 {1} GB，本次需要约 {2} GB。" -f $probeDrive, $freeGB, $needGB)
            exit 1
        }
        Write-Ok ("输出盘 {0}: 可用 {1} GB，本次需要约 {2} GB。" -f $probeDrive, $freeGB, $needGB)
    }
}

# ---------- 主流程 ----------
Write-Step "打包目标：$PkgDir"
Write-Host "    HuggingFace 源：$hfHost$(if ($NoModel) { '（-NoModel：本次跳过模型）' })"

New-Item -ItemType Directory -Path $FilesDir -Force | Out-Null
New-Item -ItemType Directory -Path $TokDir -Force | Out-Null

# 1) Strata 安装包 + 引擎双版本
Write-Step '下载 Strata 0.2.29 安装包与 q4-lite 引擎（CUDA13/CUDA12）'
foreach ($name in @('Strata-0.2.29-windows-x64-setup.exe',
                    'strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz',
                    'strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda12.tar.gz')) {
    $k = $Known[$name]
    $dest = Join-Path $FilesDir $name
    Invoke-Download -Url $k.Url -Dest $dest -ExpectedSize $k.Size
    Assert-Verified -Path $dest -ExpectedSize $k.Size -ExpectedSha $k.Sha256
}

# 2) StaffDeck 安装包
Write-Step '下载 StaffDeck 1.0.0 安装包（Inno Setup，约 698 MB）'
$sdName = 'StaffDeck-windows-x64-setup.exe'
$sdK = $Known[$sdName]
$sdDest = Join-Path $FilesDir $sdName
Invoke-Download -Url $sdK.Url -Dest $sdDest -ExpectedSize $sdK.Size
Assert-Verified -Path $sdDest -ExpectedSize $sdK.Size -ExpectedSha $sdK.Sha256

# 3) 参考文件（官方哈希清单等）
Write-Step '下载官方参考文件（SHA256SUMS / install-manifest / latest.json）'
foreach ($r in $RefFiles) {
    Invoke-Download -Url $r.Url -Dest $r.Dest
}

# 4) 与官方 SHA256SUMS 交叉核对
Write-Step '与官方 SHA256SUMS.txt 交叉核对（双重校验）'
$strataSums = Read-Sha256Sums (Join-Path $FilesDir 'Strata-SHA256SUMS.txt')
$crossChecked = 0
foreach ($name in @('Strata-0.2.29-windows-x64-setup.exe',
                    'strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz',
                    'strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda12.tar.gz')) {
    $official = $null
    if ($strataSums.ContainsKey($name.ToLower())) { $official = $strataSums[$name.ToLower()] }
    if ($null -eq $official) {
        Write-Wrn "官方 SHA256SUMS.txt 未列出 $name（仅用内置哈希校验）"
    }
    elseif ($official -ne $Known[$name].Sha256) {
        throw "交叉核对失败：$name`n      官方 SHA256SUMS：$official`n      脚本内置值：  $($Known[$name].Sha256)`n      ⇒ 停止打包。请到 $StrataRelease 人工核对后更新本脚本。"
    }
    else {
        Write-Ok "交叉核对一致：$name"
        $crossChecked++
    }
}

if (-not $NoModel) {
    # 5) 模型 + tokenizer
    Write-Step '下载 Qwen4-35B-A3B-Ultra 模型（28.08 GB）与 tokenizer'
    $modelKeys = @('models/Qwen4-35B-A3B-Ultra.strata',
                   'models/tokenizer/tokenizer.json',
                   'models/tokenizer/tokenizer_config.json',
                   'models/tokenizer/chat_template.jinja',
                   'models/tokenizer/generation_config.json',
                   'models/tokenizer/tiktoken.model')
    foreach ($key in $modelKeys) {
        $k = $Known[$key]
        $dest = $FilesDir
        foreach ($seg in ($key -split '/')) { $dest = Join-Path $dest $seg }
        $url = "$HfBase/$($k.Rel)"
        Invoke-Download -Url $url -Dest $dest -ExpectedSize $k.Size
        Assert-Verified -Path $dest -ExpectedSize $k.Size -ExpectedSha $k.Sha256
    }

    Write-Step '与模型官方 SHA256SUMS.txt 交叉核对'
    $modelSums = Read-Sha256Sums (Join-Path $ModelsDir 'SHA256SUMS.txt')
    $ultraOfficial = $null
    if ($modelSums.ContainsKey('qwen4-35b-a3b-ultra.strata')) { $ultraOfficial = $modelSums['qwen4-35b-a3b-ultra.strata'] }
    if ($null -eq $ultraOfficial) {
        Write-Wrn '模型 SHA256SUMS.txt 未列出 Ultra（仅用内置哈希校验）'
    }
    elseif ($ultraOfficial -ne $Known['models/Qwen4-35B-A3B-Ultra.strata'].Sha256) {
        throw "交叉核对失败：Qwen4-35B-A3B-Ultra.strata`n      官方：$ultraOfficial`n      内置： $($Known['models/Qwen4-35B-A3B-Ultra.strata'].Sha256)"
    }
    else { Write-Ok '交叉核对一致：Qwen4-35B-A3B-Ultra.strata' }

    $tokSums = Read-Sha256Sums (Join-Path $TokDir 'SHA256SUMS.txt')
    foreach ($key in (@($modelKeys | Where-Object { $_ -like 'models/tokenizer/*' }))) {
        $fname = Split-Path $key -Leaf
        $official = $null
        if ($tokSums.ContainsKey($fname.ToLower())) { $official = $tokSums[$fname.ToLower()] }
        if ($null -eq $official) {
            Write-Wrn "tokenizer SHA256SUMS.txt 未列出 $fname（仅用内置哈希校验）"
        }
        elseif ($official -ne $Known[$key].Sha256) {
            throw "交叉核对失败：tokenizer/$fname`n      官方：$official`n      内置： $($Known[$key].Sha256)"
        }
        else { Write-Ok "交叉核对一致：tokenizer/$fname" }
    }
}

# 6) 组装：复制脚本与说明、生成 models-hashes.txt / manifest.json
Write-Step '组装离线安装包'
$scriptFiles = @('安装.bat', '检测机器.bat', 'install-offline.ps1', '检测机器.ps1', '部署说明.txt')
foreach ($sf in $scriptFiles) {
    $src = Join-Path $PSScriptRoot $sf
    if (-not (Test-Path -LiteralPath $src)) {
        Write-Bad "缺少 $sf（应与本脚本同在仓库根目录）。打包中止。"
        exit 1
    }
    Copy-Item -LiteralPath $src -Destination (Join-Path $PkgDir $sf) -Force
    Write-Ok "已放入：$sf"
}

if (-not $NoModel) {
    Write-Host '    生成 models-hashes.txt…'
    $mhPath = Join-Path $PkgDir 'models-hashes.txt'
    $lines = @()
    $lines += '# Qwen4-35B-A3B-Strata 模型哈希（来源：HuggingFace strata-engine/Qwen4-35B-A3B-Strata）'
    $lines += "# 核对日期：2026-12-09；校验命令：certutil -hashfile <文件> SHA256 或 Get-FileHash"
    $lines += ''
    $lines += '## files\models\SHA256SUMS.txt（官方原文）'
    $lines += (Get-Content -LiteralPath (Join-Path $ModelsDir 'SHA256SUMS.txt'))
    $lines += ''
    $lines += '## files\models\tokenizer\SHA256SUMS.txt（官方原文）'
    $lines += (Get-Content -LiteralPath (Join-Path $TokDir 'SHA256SUMS.txt'))
    $lines | Set-Content -LiteralPath $mhPath -Encoding UTF8
    Write-Ok '已生成：models-hashes.txt'
}

Write-Host '    生成 manifest.json（文件清单与哈希）…'
$entries = @()
$allFiles = Get-ChildItem -LiteralPath $PkgDir -Recurse -File | Where-Object { $_.Name -ne 'manifest.json' }
foreach ($f in $allFiles) {
    $rel = $f.FullName.Substring($PkgDir.Length + 1)
    $relNorm = $rel -replace '\\', '/'
    $knownKey = $relNorm -replace '^files/', ''
    $knownSha = $null
    if ($Known.ContainsKey($knownKey)) { $knownSha = $Known[$knownKey].Sha256 }
    if (-not $knownSha) {
        # 参考小文件：现在算哈希（都只有几 KB）
        $knownSha = Get-Sha256 $f.FullName
    }
    $entries += [pscustomobject]@{ path = $rel; bytes = $f.Length; sha256 = $knownSha }
}
$manifest = [pscustomobject]@{
    package   = 'Strata-StaffDeck-离线安装包'
    generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    source    = 'https://github.com/Niko1221/Strata v0.2.29 + https://github.com/OpenBMB/StaffDeck v1.0.0 + https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata'
    hashes_verified = '2026-12-09'
    files     = $entries
}
$manifestPath = Join-Path $PkgDir 'manifest.json'
$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
Write-Ok "已生成：manifest.json（$($entries.Count) 个文件）"

# 7) 汇总
Write-Step '打包完成'
$totalBytes = 0L
$allForSum = Get-ChildItem -LiteralPath $PkgDir -Recurse -File
foreach ($f in $allForSum) { $totalBytes += $f.Length }
$totalGB = [math]::Round($totalBytes / 1GB, 2)
Write-Host ("    包路径：{0}" -f $PkgDir)
Write-Host ("    文件数：{0}    总大小：{1} GB（{2} 字节）" -f $allForSum.Count, $totalGB, $totalBytes)
if ($NoModel) {
    Write-Wrn '本次未包含模型（-NoModel）。之后重跑本脚本（不带 -NoModel）即可自动补齐 28 GB 模型。'
}
Write-Host ''
Write-Host '    下一步：把整个「Strata-StaffDeck-离线安装包」文件夹拷到目标机（NTFS/exFAT U 盘），'
Write-Host '    先双击「检测机器.bat」体检，再双击「安装.bat」安装。详见包内「部署说明.txt」。'
Write-Host ''