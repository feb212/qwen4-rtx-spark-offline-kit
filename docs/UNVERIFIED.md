# UNVERIFIED —— 未验证事项清单（诚实记录）

以下事项**没有**在真实 RTX Spark 目标机上验证过。编写脚本时已尽量
做防御（自动探测、失败回退、官方流程兜底），但使用本包前请知悉。
编号供 README 与脚本注释引用。

| # | 事项 | 现状 | 脚本的防御措施 |
|---|------|------|----------------|
| U1 | Strata `/S` 静默安装参数 | Strata 官方文档未记载；`/S` 是 NSIS 惯例（setup.exe 形态与 NSIS 一致），兄弟仓库实机走的是图形界面路线 | 静默安装后自动探测安装目录；探测不到自动回退图形向导，并提示人工完成 |
| U2 | StaffDeck `/VERYSILENT` 等静默参数 | 安装器为 Inno Setup 6（读官方 `ultrarag.iss` + `build_windows.ps1` 证实），`/VERYSILENT /SUPPRESSMSGBOXES /NORESTART` 是 Inno 标准参数，但未在真机跑过 | 同上：装完探测，失败回退图形向导 |
| U3 | 引擎 tar.gz 内部目录结构 | 695 MB 资产未实际解包核对；目录名规则推断自官方 `package_engine.py`（`<版本>-<平台>-<后端>[-变体]`） | 解包后查找 `engine-component.json`；顶层目录名不符时自动改名到 Strata 约定名；都找不到则提示走应用内官方流程 |
| U4 | 预置引擎能否被 Strata 直接接受 | 官方源码 `shape_engine.py` 按约定路径读引擎并按 `engine-component.json` 逐文件核对 SHA-256；但「外部预置的引擎是否被无条件信任」未见明文 | 失败时的官方兜底：Strata 引擎界面选「我已拥有文件」指向 `files\` 里的 tar.gz |
| U5 | StaffDeck 桌面版主程序 exe 名称与安装目录 | `{autopf}\StaffDeck`（= `%LOCALAPPDATA%\Programs\StaffDeck`）来自 .iss 证实；exe 具体名称未在真机核对 | 目录内按 `*.exe` 通配 + 名称模糊匹配探测 |
| U6 | Strata 桌面版主程序 exe 名称/路径 | Tauri 应用，产品名 Strata；兄弟仓库 A18 同样未确认具体路径 | 多候选目录探测（`%LOCALAPPDATA%\Programs\Strata` 等）+ `*.exe` 模糊匹配 |
| U7 | 模型自动发现 | Strata 官方文档明确说「用应用显示的路径或 `strata models list`，别猜文件夹名」；`Documents\Strata\Models` 只是默认建议 | 拷贝到该目录；若应用不识别，界面选「使用我已有的模型文件」指向该文件夹 |
| U8 | RTX Spark 出厂驱动版本 | 无法远程确认；决定自动选 CUDA13 还是 CUDA12 | 脚本运行时用 `nvidia-smi` 实测：驱动 ≥580 → CUDA13，否则 CUDA12（可 `-ForceCuda12` 强制） |
| U9 | Prism 转译下 x64 CUDA 推理可用性 | README 自身判断「大概率不可用」；未实测 | 失败时提示 Linux 双系统方案（`strata-control-0.1.77-linux-aarch64.tar.gz` + DGX_SPARK_LINUX.md） |
| U10 | StaffDeck 桌面版默认账号 admin/admin | 官方 INSTALL.md 只对「全新源码安装」如此记载；桌面版未核对 | 对接步骤文件里注明此不确定性，提示首次登录改密码 |
| U11 | StaffDeck 桌面版端口/数据目录 | 源码安装端口 5173；数据目录 `%APPDATA%\StaffDeck` 来自官方 INSTALL.md；桌面版行为未逐一核对 | 对接走 Base URL 配置，不依赖端口假设 |
| U12 | huggingface.co 直连 | 本编写环境直连超时（2026-12-09）；hf-mirror.com 可用 | 打包脚本支持 `-Mirror hf-mirror.com`；哈希与官方 SHA256SUMS.txt 交叉核对，镜像不改变校验结果 |
| U13 | 全部资产未实际下载 | 约 31 GB 资产已通过 GitHub API / hf-mirror 核对 URL、大小、SHA256，但本会话未真正下载 | `prepare-offline-kit.ps1` 首次运行即真实检验：任何哈希/大小不符立即中止，绝不产出坏包 |

## 使用建议

1. 打包机第一次跑 `prepare-offline-kit.ps1` 时，留意是否有校验失败
   （对应 U13 的真实检验）。
2. 目标机安装时，若 U1/U2 的静默参数不被支持，脚本会自动回退图形
   界面——跟随向导点完即可，属预期行为而非故障。
3. 引擎相关失败（U3/U4/U9）都有官方兜底路径：Strata 界面内
   「我已拥有文件」导入 tar.gz，或走 Linux 双系统。