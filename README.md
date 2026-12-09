# Strata + StaffDeck 完全离线一键安装包

**目标机**：RTX Spark 64G（Windows on ARM64，无网络）
**内容**：大模型底座 Strata 0.2.29 + Qwen4-35B-A3B（Ultra 28.08 GB）+ StaffDeck 1.0.0
**效果**：整个文件夹拷到目标机 → 双击「安装.bat」→ 全程无需联网

---

## 一、两个阶段

### 阶段 1：在【能上网的电脑】上打包（只需做一次）

```powershell
cd qwen4-rtx-spark-offline-kit    # 本仓库根目录，脚本就在根目录
powershell -ExecutionPolicy Bypass -File .\prepare-offline-kit.ps1
# 国内网络下载 HuggingFace 模型慢时，加镜像：
powershell -ExecutionPolicy Bypass -File .\prepare-offline-kit.ps1 -Mirror hf-mirror.com
# 先只打包程序（约 3 GB），模型（28 GB）以后重跑脚本补齐：
powershell -ExecutionPolicy Bypass -File .\prepare-offline-kit.ps1 -NoModel
```

脚本会：
1. 下载 Strata 0.2.29 Windows x64 安装包 + Qwen4 引擎（CUDA 13 与 CUDA 12 双版本）
2. 下载 StaffDeck 1.0.0 Windows x64 安装包
3. 从 HuggingFace `strata-engine/Qwen4-35B-A3B-Strata` 下载 **Ultra** 档模型
   （用系统自带 `curl.exe` 断点续传下载，**不需要 Python / huggingface_hub**；
   也可 `-NoModel` 跳过、后补，重跑脚本会自动续传/补齐）
4. 全部文件做 SHA256 校验（脚本内置已知哈希 × 官方 SHA256SUMS.txt 双重比对，
   哈希核对日期 2026-12-09，见 [docs/SOURCES.md](docs/SOURCES.md)）
5. 组装出 `out\Strata-StaffDeck-离线安装包\`（约 30–35 GB）

打包机要求：Windows/Linux/macOS 均可，只需 PowerShell 5.1+（pwsh 也行）、`curl` 与网络。

### 阶段 2：在【目标机】上安装

1. 把 `Strata-StaffDeck-离线安装包` 文件夹整个拷到目标机（U 盘/移动硬盘）
2. （建议）先双击 **`检测机器.bat`** 体检：系统盘空间、显卡驱动、CUDA、Prism 模拟
3. 双击 **`安装.bat`**，等待完成（模型拷贝约需 10–30 分钟，视 U 盘速度）
4. 完成后查看生成的 **`安装报告.txt`** 与 **`对接StaffDeck-步骤.txt`**

安装脚本会自动：
- 校验包内所有文件（大文件校大小，小文件校 SHA256；模型可用 `-VerifyModelHashes` 全量校验）
- 静默安装 Strata 与 StaffDeck（静默参数未获官方文档确认，失败会自动回退图形界面，见 [docs/UNVERIFIED.md](docs/UNVERIFIED.md)）
- 按 NVIDIA 驱动版本自动选引擎（驱动 ≥580 → CUDA 13，否则 CUDA 12），
  把引擎包按 Strata 官方约定预置到 `%LOCALAPPDATA%\Strata\components\shapes\q4_lite\engine\`
- 把模型拷到 `文档\Strata\Models\`
- 启动两个应用，生成对接说明

## 二、安装后的使用顺序

1. **Strata**：打开后选择 Qwen4-35B-A3B（Ultra）模型 → 启动服务
   - 默认 API：`http://127.0.0.1:8080`（OpenAI 兼容）
   - 若引擎界面要求提供文件：选「我已拥有文件」，指向包内
     `files\strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz`
     （CUDA 12 则指向 `...-cuda-cuda12.tar.gz`；安装脚本预置失败时走这条路，属官方流程）
2. **StaffDeck**：`admin / admin` 登录（首次登录后请改密码）
   → Admin → 模型配置 → 新增：
   - Base URL：`http://127.0.0.1:8080/v1`
   - 模型名称：与 Strata 中显示的模型名一致
   - API Key：Strata「连接/Connect」页显示的密钥
3. 到数字员工画廊任选员工发消息测试

## 三、ARM64 兼容性（重要）

| 组件 | 官方 Windows 构建 | 在 ARM64 上的情况 |
|---|---|---|
| Strata 桌面应用 | 仅 x64 | 靠 Prism 模拟运行，界面一般可用 |
| Strata 引擎（Qwen4） | 仅 windows-x86_64（CUDA） | **CUDA 在模拟环境下大概率不可用** |
| StaffDeck 桌面应用 | 仅 x64 | Prism 模拟运行，不需要 GPU，一般可用 |

**风险与对策**：
- StaffDeck 只调用 API，不挑硬件，模拟运行没问题。
- Strata 引擎若启动报 CUDA/驱动错误：
  1. 先确认 NVIDIA 驱动版本（`检测机器.bat` 会显示）；CUDA 13 引擎需驱动 580+，否则用包内 CUDA 12 引擎
  2. 若确认模拟环境无法调用 CUDA，可考虑：给该机器装 Linux 双系统
     —— Strata 官方有 **Linux aarch64 + GB10（DGX Spark 类设备）** 的引擎与指南
     （`strata-control-0.1.77-linux-aarch64.tar.gz`、docs/DGX_SPARK_LINUX.md），
     GPU 加速完整。需要的话可以另做一套 Linux 离线包。
- 模型文件（28 GB）与架构无关，任何方案都通用。

## 四、故障排查

| 现象 | 处理 |
|---|---|
| `安装.bat` 双击无反应 | 右键→以管理员身份运行；或手动 `powershell -ExecutionPolicy Bypass -File install-offline.ps1` |
| 提示文件校验失败 | 拷贝不完整，重新拷贝（U 盘 FAT32 单文件 >4GB 会失败，须用 NTFS/exFAT） |
| Strata 启动引擎报错 | 看 `安装报告.txt` 与日志路径；换 CUDA 12 引擎重试（`install-offline.ps1 -ForceCuda12`） |
| Strata 找不到模型 | 模型界面选「使用我已有的模型文件」→ 指向 `文档\Strata\Models` |
| StaffDeck 打不开/白屏 | 等 1–2 分钟（x64 首次 JIT 编译慢）；仍不行重装 |
| StaffDeck 不回答 | 确认 Strata 模型服务在运行；按 `对接StaffDeck-步骤.txt` 核对地址/模型名/Key |

## 五、文件清单（打包后）

```
Strata-StaffDeck-离线安装包\
├── 安装.bat                  ← 双击这个（一键安装）
├── 检测机器.bat              ← 双击这个（安装前体检）
├── install-offline.ps1       ← 一键安装脚本
├── 检测机器.ps1              ← 安装前体检脚本
├── manifest.json              ← 文件清单与哈希（打包时生成）
├── models-hashes.txt          ← 模型哈希（打包时生成）
├── 部署说明.txt
└── files\
    ├── Strata-0.2.29-windows-x64-setup.exe                     (104,398,241 B ≈ 104 MB)
    ├── strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz (694,765,674 B ≈ 695 MB)
    ├── strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda12.tar.gz (1,165,028,368 B ≈ 1.1 GB)
    ├── StaffDeck-windows-x64-setup.exe                          (697,544,062 B ≈ 698 MB)
    ├── Strata-SHA256SUMS.txt / Strata-install-manifest.txt / Strata-latest.json
    └── models\
        ├── Qwen4-35B-A3B-Ultra.strata                           (28,078,309,376 B ≈ 28.08 GB)
        ├── SHA256SUMS.txt
        └── tokenizer\   (tokenizer.json 等 5 个文件 + SHA256SUMS.txt)
```

## 六、版本与来源

- Strata：https://github.com/Niko1221/Strata （v0.2.29，MIT）
- 模型：https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata
- StaffDeck：https://github.com/OpenBMB/StaffDeck （v1.0.0，Apache-2.0）

所有下载链接、文件名、字节数、SHA256 均于 **2026-12-09** 对照官方源核验
（GitHub Release API / 官方 SHA256SUMS.txt / HuggingFace 经 hf-mirror.com），
逐项见 [docs/SOURCES.md](docs/SOURCES.md)；
尚未证实的假设（静默安装参数、引擎包内部结构、Prism 下 CUDA 可用性等）
逐项列在 [docs/UNVERIFIED.md](docs/UNVERIFIED.md)，脚本对这些点都做了探测与回退设计。

## 七、本仓库结构

```
qwen4-rtx-spark-offline-kit\
├── README.md                 ← 本文件
├── prepare-offline-kit.ps1   ← 阶段 1：联网打包（下载 + 校验 + 组装）
├── install-offline.ps1       ← 阶段 2：目标机一键安装（也被「安装.bat」调用）
├── 检测机器.ps1              ← 安装前体检（也被「检测机器.bat」调用）
├── 检测机器.bat              ← 体检的双击入口（纯 ASCII，避免编码问题）
├── 安装.bat                  ← 安装的双击入口（纯 ASCII）
├── 部署说明.txt              ← 打包进离线包的用户说明
└── docs\
    ├── SOURCES.md            ← 来源核验记录（哈希/URL/大小/日期/方法）
    └── UNVERIFIED.md         ← 未证实假设清单（编号 + 验证方法）
```

打包产物 `out\Strata-StaffDeck-离线安装包\` 不入库（见 `.gitignore`）。