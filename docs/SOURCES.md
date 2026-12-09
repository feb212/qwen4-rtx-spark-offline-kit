# SOURCES —— 下载源与校验值核实记录

本仓库所有下载链接、文件大小、SHA256 校验值均在 **2026-12-09** 逐项核实。
打包脚本 `prepare-offline-kit.ps1` 内置了这些哈希，下载时会与官方发布的
`SHA256SUMS.txt` 再做一次交叉比对——任何一项不符都会中止，绝不产出坏包。

> 核实方法说明：本机环境无法直连 huggingface.co 与 raw.githubusercontent.com
> （连接超时），因此模型文件经 **hf-mirror.com** 核实（与官方同内容镜像），
> GitHub 资产经 `gh api`（GitHub REST API）核实。打包机网络正常时可直接用
> 官方源；脚本默认也走官方源，`-Mirror` 参数可切镜像。

## 一、Strata v0.2.29（GitHub Release）

来源：`https://github.com/Niko1221/Strata/releases/download/v0.2.29/`
（核实方式：`gh api repos/Niko1221/Strata/releases/tags/v0.2.29`，2026-12-09）

| 文件 | 大小（字节） | SHA256 |
|---|---|---|
| `Strata-0.2.29-windows-x64-setup.exe` | 104,398,241 | `ee51b93df5ef0d445b1226ab2429ac0eabbe085385381bc356b684cd36c72d29` |
| `strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda13.tar.gz` | 694,765,674 | `01fadbf3d2e33d00c9a1be936c80a99563525a59e82b1d6fd6141341fc52b808` |
| `strata-q4-lite-0.1.77-windows-x86_64-cuda-cuda12.tar.gz` | 1,165,028,368 | `7960a610a567d6cc3c3c14e5ca88edac75b2de9f51f4d9be1f95165d7638db8a` |
| `strata-control-0.1.77-linux-aarch64.tar.gz`（Linux 备用路线，本包未收） | 80,234,932 | `fb5e57d9274defe7e565dd8b5f84c2614844e1bee30a9429e7761795526859bb` |

同 Release 还有官方 `SHA256SUMS.txt`、`install-manifest.txt`、`latest.json`，
打包脚本会一并下载留档并与内置哈希交叉核对。

## 二、StaffDeck v1.0.0（GitHub Release）

来源：`https://github.com/OpenBMB/StaffDeck/releases/download/v1.0.0/`
（核实方式：`gh api repos/OpenBMB/StaffDeck/releases/tags/v1.0.0`，2026-12-09）

| 文件 | 大小（字节） | SHA256 |
|---|---|---|
| `StaffDeck-windows-x64-setup.exe` | 697,544,062 | `bb9131becf2e8c111ea6c4f2854d3aff21e521cc6255b125b4df72e3fa4484e7` |

SHA256 为 GitHub Release 页面发布的摘要（非第三方推算）。

安装器格式核实（读官方仓库源文件）：
- `packaging/installer/ultrarag.iss`：Inno Setup 6；`AppName=StaffDeck`；
  `OutputBaseFilename=StaffDeck-setup`；`PrivilegesRequired=lowest`
  （按当前用户安装，不需要管理员）；`DefaultDirName={autopf}\StaffDeck`。
- `packaging/build_windows.ps1`：Windows 构建产物即
  `packaging\out\StaffDeck-windows-x64-setup.exe`（ISCC 编译上述 .iss）。

## 三、模型 Qwen4-35B-A3B-Ultra（Hugging Face）

仓库：`strata-engine/Qwen4-35B-A3B-Strata`
（核实方式：hf-mirror.com 拉取 `SHA256SUMS.txt` 与 `tokenizer/SHA256SUMS.txt`，
2026-12-09；打包脚本下载后会再与这两份官方清单交叉核对）

| 文件 | 大小（字节） | SHA256 |
|---|---|---|
| `Qwen4-35B-A3B-Ultra.strata` | 28,078,309,376 | `63c6473c4e561457590e9b209ad6b0366011a60fdec12f6d74781e2bb2205438` |
| `tokenizer/tokenizer.json` | 13,305,274 | `acfb8b5f1aefe5b6705cb33f4bd82e0525efcd6c26658f26a15397696983262e` |
| `tokenizer/tokenizer_config.json` | 8,645 | `316eca8075beddb07a7b31357de252d0a208b9e550d44ec723459e46c8dafda9` |
| `tokenizer/chat_template.jinja` | 11,897 | `33d8fe1cbc49b3320af4afe54b00b9cb14dbf26745e2284fa601bbf46eb958e0` |
| `tokenizer/generation_config.json` | 201 | `fd7aeda4b1c5c23c80381ab32a06bde66a1da9a0266a3ae75eff7395c83a09fc` |
| `tokenizer/tiktoken.model` | 4,827,458 | `0962a705e31bbe4a227efd28017240ad97378a5aeb16ea0fa0b818048dda7315` |

## 四、官方文档与源码约定（安装脚本行为依据）

- Strata `INSTALL.md`（经 `gh api` 读取）：setup.exe「为当前用户安装，
  不需要管理员」；安装器不含引擎；应用内提供「我已拥有文件」离线导入
  引擎的入口；CUDA13 引擎需 NVIDIA 驱动 580+；默认端点
  `http://127.0.0.1:8080`；组件目录 `%LOCALAPPDATA%\Strata\components`；
  模型库默认建议 `Documents\Strata\Models`；官方提醒「用应用显示的路径
  或 `strata models list`，不要猜文件夹名」。
- Strata 源码 `shape_engine.py`（经 `gh api` 读取）：引擎按约定路径
  `<components>\shapes\<shape>\engine\<版本>-<平台>-<后端>[-变体]\` 查找，
  目录内含 `engine-component.json`（schema 2 清单），启动时逐文件核对
  SHA-256。引擎目录命名规则来自 `package_engine.py`。
- Strata `QWEN4_35B.md`（经 `gh api` 读取）：`.strata` 模型（Compact /
  Balanced / Ultra）运行在 `strata-q4-lite` 引擎上。
- StaffDeck `INSTALL.md`（经 `gh api` 读取）：源码安装需 Python 3.11+、
  Node 22.x(≥22.19) 或 ≥24；UI 地址 `http://127.0.0.1:5173/workspace/gallery`；
  全新安装账号/密码均为 `admin`；Windows 桌面版数据目录 `%APPDATA%\StaffDeck`。

## 五、实机验证记录（兄弟仓库，2026-12-09）

姊妹仓库 `feb212/qwen4-rtx-spark-deploy` 已在 RTX Spark 实机验证：
Strata x64 安装成功、引擎下载可用（需代理）、`/health` 端点正常、
单流约 100 tok/s（单次观测）。该仓库 docs/UNVERIFIED.md 中
`/S` 静默参数与 exe 路径未验证的结论，在本仓库分别对应
UNVERIFIED.md 的 U1 / U5 / U6，并已在安装脚本中做了探测 + 回退处理。