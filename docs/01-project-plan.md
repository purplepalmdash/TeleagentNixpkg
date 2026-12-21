# 项目计划：TeleAgent 3.2.0 amd64 .deb → Nix Flake 包

> 版本：计划稿 v1（2026-12-21）｜状态：未执行

## 1. 背景与目标

日常主力系统为 NixOS，官方只提供 `.deb`（`https://cdn01.teleai.com.cn/packages/3.2.0/TeleAgent-3.2.0-amd64.deb`）。需要一条**可重复、可升级、可验证**的 Nix 化路径，替代手工解包或 FHS 容器。

成功标准（总）：

- S1 **可构建**：在 NixOS 环境下 `nix build .#teleagent` 成功，输入只有锁定哈希的 deb，构建期零联网零编译；
- S2 **可安装**：通过 flake overlay 或（可选）NixOS/Home-Manager 模块安装后，菜单项、图标、`teleagent` 命令、`teleai-cowork://` 协议入口齐备；
- S3 **可运行**：X11 与 Wayland 会话均可进入主界面并完成一轮真实对话/工具调用，无崩溃、无关键功能缺失；
- S4 **可维护**：一条更新脚本即可完成版本升级（改版本号 + 新哈希 + 重建 + 回归）；
- S5 **可交付**：静态检查脚本、NixOS 虚拟机测试脚本、测试报告齐备。

非目标（本期不做）：

- 不修改 `app.asar` 内的业务代码，不逆向 bytenode 字节码；
- 不重新实现/重新编译应用（无源码）；
- 不提交 nixpkgs 官方仓库（许可不明）；
- 不处理 arm64（未来如需要，另行评估 postinst 里的 Mali libgbm 分支）。

## 2. 输入物料与勘察结论

包元数据：`Package: teleagent` `Version: 3.2.0-1` `Architecture: amd64` `Installed-Size: 1,200,411 KB`。

| 项目 | 实测值 | 对 Nix 打包的影响 |
| --- | --- | --- |
| 应用形态 | Electron 43.1.0 / Chrome 150，主进程含 bytenode `.jsc` | 运行时版本不可替换（V8 字节码绑定），沿用包内 `teleagent` |
| `opt/TeleAgent/` 总大小 | 解包后约 1.2 GB | store 占用增长约 1.2 GB；后续可裁剪他架构预编译件为可选优化，首版不动 |
| 主要子目录 | `resources/app.asar` 244 MB、`resources/python` 341 MB、`resources/node` 132 MB、`resources/plugins` 62 MB、`resources/skills` 41 MB、`resources/pets` 38 MB、`resources/ripgrep` 30 MB、`app.asar.unpacked` 3.6 MB | 均为只读资源即可运行，前提是运行时无写入需求（需验证） |
| ELF 数量 | 24 个 | 可用 `autoPatchelfHook` 统一处理 |
| 主程序 `teleagent` | 解释器 `/lib64/ld-linux-x86-64.so.2`，RPATH `$ORIGIN`，NEEDED 34 项 | 需改解释器并补齐 GTK3/NSS/GBM/ALSA/ATK/X11 等依赖 |
| `chrome-sandbox` | 15232 B，无 setuid | Nix store 无法 setuid，需 userns 或无沙箱回退策略 |
| `chrome_crashpad_handler`、`resources/node/bin/node`、`resources/python/bin/python3.12` | 标准 glibc 解释器 | 逐个 patchelf；node 24.18.0、python 3.12.13 |
| Python 动态模块 | 仅 `_crypt`、`_dbm`、`_tkinter` 三个 `.so`；`ssl/sqlite3/hashlib/ctypes` 内置导入通过；`libtcl9.0.so` 带陈旧 rpath `/tools/deps/lib` | 需修 `$ORIGIN` rpath；HTTPS 需 `SSL_CERT_FILE`（`cacert`） |
| 原生 Node 模块 | `uiohook-napi` 有 linux-x64 预编译，需要 `libX11/libXrandr/libXtst/libXt/libc`；`node-pty 1.1.0` 仅有 darwin/win32 预编译 | `uiohook-napi` 加入依赖；`node-pty` 在 Linux 下行为需实测（对照 deb 基线） |
| `ripgrep/linux-x64/rg` | 静态链接 14.1.1 | 无需处理；`ripgrep/linux-arm64/rg` 仅作资源保留 |
| Electron 随包库 | `libffmpeg.so`（RPATH `$ORIGIN`）、`libEGL.so`、`libGLESv2.so`、`libvulkan.so.1`、`libvk_swiftshader.so` | 优先保留随包版本（避免切换系统 GL 栈引入差异） |
| `resources/app-update.yml` | generic 源、channel latest、缓存目录 `teleagent-updater` | 自更新在 NixOS 上不可用，需确认可禁用/不触发 |
| `resources/runtimes.version.json` | 含 `super-agent-code-linux-x64.tar.gz`（18 MB）与 `teleagent-ais-linux-x64.tar.gz`（13 MB）两个内置压缩包（各仅 4 个条目，含可执行文件） | 首次运行很可能解压到用户可写目录；验证落点不得为 `resources/` |
| postinst 启动器 | 生成 `/opt/TeleAgent/teleagent-launcher`：Wayland→`--ozone-platform=x11`、`GTK_IM_MODULE` 推导、aarch64 Mali gbm 修复、`TELEAGENT_*` 诊断环境变量 | 逻辑完整迁移到 Nix 包装脚本（x86_64 下 gbm 分支跳过） |
| postinst 其他动作 | `update-alternatives`、`chmod 4755 chrome-sandbox`、改写 desktop `Exec=`、统信/麒麟桌面快捷方式、Ubuntu AppArmor profile | Nix 下由 `bin/teleagent` 软链、desktop 生成替代；AppArmor 不做（其 profile 写死 `/opt/TeleAgent/teleagent`） |
| desktop 文件 | `Exec=/opt/TeleAgent/teleagent %U`、`Icon=teleagent`、`StartupWMClass=teleagent`、`MimeType=x-scheme-handler/teleai-cowork` | 重写 `Exec` 为 store 包装器，保留其余字段 |
| 图标 | hicolor 16~512 px 共 9 档（16/24/32/48/64/96/128/256/512） | 安装到 `$out/share/icons/hicolor/<size>/apps/teleagent.png` |
| 全包 `/opt/TeleAgent` 引用 | asar 外仅 3 个文件（迁移脚本 `owner_paths.py`、apparmor-profile、desktop） | 磁盘路径耦合低；asar 内部主进程引用需运行期确认 |
| 脚本 shebang | 123 处 `#!/usr/bin/env python3` 等 | NixOS 有 `/usr/bin/env`，但 PATH 需含可用 python/node（验证项） |
| 许可 | `License: unknown`，商业闭源 | `meta.license = unfree`；仅私有分发 |

> 勘察方式：`dpkg-deb -I/-c/-e/-x`、`readelf`、`file`、`ldd`、解包到临时目录后静态读取。未改动原 deb。勘察用临时解包目录（`.temp/inspect`）已清理，需要时可由 deb 重新解出。

## 3. 技术路线选型

| 方案 | 描述 | 结论 | 原因 |
| --- | --- | --- | --- |
| **A. 原位重打包 + autoPatchelf + 包装脚本**（推荐主线） | 解包 deb → 安装到 `$out/lib/teleagent` → `autoPatchelfHook` 修 24 个 ELF → 生成 `bin/teleagent` 包装脚本、desktop、图标 | **采用** | 保留原版 Electron 43.1.0/Python/Node 运行时，行为与官方一致；无编译、可离线；工程可控 |
| B. 改用 nixpkgs `electron` 运行 app.asar | 抽出 asar 用系统 electron 加载 | 否决 | 主进程存在 bytenode `.jsc`，与 Electron/V8 版本强绑定；系统 electron 版本难以精确匹配 43.1.0；解决 `node-pty` 也未必可靠 |
| C. `buildFHSEnv` 包裹原 deb | FHS 环境里直接用官方二进制 | **后备** | 兜底可行但 store 体积翻倍、启动慢、非纯 Nix 结构；若方案 A 出现无法修复的动态加载问题再启用 |
| D. 从源码构建 | — | 不可行 | 无源码，闭源分发 |

### 方案 A 目标架构

```
TeleAgent-3.2.0-amd64.deb（fetchurl，锁定 sha256）
        │  unpackPhase: dpkg-deb -x（或 ar + tar，避免依赖 dpkg 平台差异）
        ▼
源树 opt/TeleAgent/*、usr/share/*（只读拷贝，app.asar 零改动）
        │  autoPatchelfHook（仅明确白名单 ELF）+ runtimeDependencies
        ▼
$out/lib/teleagent/            ← 与 /opt/TeleAgent 同构的目录树
$out/bin/teleagent             ← 包装脚本：postinst 启动器逻辑 + 沙箱决策 + 证书环境
$out/share/applications/teleagent.desktop   ← Exec=$out/bin/teleagent %U
$out/share/icons/hicolor/<N>x<N>/apps/teleagent.png
```

包装脚本职责（与 deb postinst 行为对齐）：

1. 设置 `TELEAGENT_LAUNCHER_USED=1`；按 postinst 规则推导 `TELEAGENT_OZONE_REASON`、`TELEAGENT_KEEP_WAYLAND`、显式 `--ozone-platform` 豁免；
2. Wayland 会话且有 `DISPLAY` 时追加 `--ozone-platform=x11`；`GTK_IM_MODULE` 未设时按 `XMODIFIERS`/`QT_IM_MODULE` 推导；
3. 设置 `SSL_CERT_FILE`/`NIX_SSL_CERT_FILE` 指向 `cacert`；
4. 沙箱决策：优先依赖内核非特权 userns（NixOS 默认允许）；不可用或用户指定时追加 `--no-sandbox`，并打印提示；提供环境变量开关（如 `TELEAGENT_NO_SANDBOX=1`）；
5. `exec "$out/lib/teleagent/teleagent" "$@"`；提供 `teleagent` 命令与 desktop 同一入口。

## 4. 阶段与里程碑

| 阶段 | 内容 | 交付物 | 退出标准（门禁） | 预估工时 |
| --- | --- | --- | --- | --- |
| P0 勘察与计划 | 包结构/ELF/脚本分析、路线定型 | 本套文档 | 你确认路线与验证机 | 已完成（未执行打包） |
| P1 仓库骨架与首版推导 | 建立 flake 目录结构、解包逻辑、拷贝安装、desktop/图标 | `flake.nix`、`pkgs/teleagent/default.nix`、骨架可 `nix build` | 首次构建产出 `$out/lib/teleagent` 树，文件数与 deb 清单一致（除受控删减） | 0.5 天 |
| P2 ELF 修补与包装脚本 | autoPatchelf 依赖集、白名单、包装脚本、沙箱策略 | `launcher.sh`、依赖清单 | 静态检查：全部 ELF 解释器为 Nix store 路径、`ldd` 无 `not found`；`teleagent` 可在测试机启动到日志输出 | 0.5–1 天 |
| P3 静态与构建验证 | 编写 `tests/static-check.sh`、`nix flake check`、双次构建比对 | 检查脚本、日志 | 检查全绿；两次构建输出 `nix path-info` 哈希一致 | 0.5 天 |
| P4 NixOS 运行态验证 | 在 NixOS 测试机安装，X11/Wayland 启动、功能走查、desktop/协议/只读写入检查 | 测试记录、截图、问题清单 | 验证计划中 P0 级用例全部通过，P1 级通过率≥90% 且失败项有结论 | 1–2 天 |
| P5 打磨与交付 | 更新脚本、可选 NixOS/Home-Manager 模块、验收报告（HTML/PDF） | `scripts/update.sh`、模块、报告 | 更新脚本可升级到新版；报告经你审阅 | 0.5–1 天 |

依赖关系：P1 → P2 → P3 → P4 → P5；P0 已完成。

## 5. 风险登记表

| 编号 | 风险 | 概率/影响 | 缓解/验证动作 |
| --- | --- | --- | --- |
| R1 | 主进程 bytenode 绑定 Electron 43.1.0，换运行时会崩 | 已规避 | 方案 A 不替换运行时 |
| R2 | `chrome-sandbox` 无法在 store 内 setuid，沙箱失败导致不启动 | 高/高 | 包装脚本按 userns 探测决定是否 `--no-sandbox`；P4 在 NixOS 分别验证 userns 开/关两种路径 |
| R3 | electron-updater 触发下载并尝试 `dpkg -i` 更新 | 中/中 | 运行期观察日志与 `~/.cache/teleagent-updater`；若触发，优先找应用级禁用开关/配置，其次用包装环境隔离；仍不行则评估网络提示或记录为已知限制 |
| R4 | 运行时向 `resources/`（只读 store）写入失败 | 中/高 | P4 逐项验证：内置运行时压缩包解压落点、skills 调 pip、插件运行时、壁纸/pets 缓存；必要时把可写目录重定向到 `$XDG_DATA_HOME` |
| R5 | 随包 `libEGL/libGLESv2/libvulkan/libffmpeg` 与系统 Mesa/驱动冲突 | 中/中 | 首版保留随包库，不加入 autoPatchelf 白名单；P4 在有无 GPU 环境分别启动看日志 |
| R6 | `node-pty` 缺 Linux 预编译导致内置终端不可用 | 中/中 | 对照 deb 在 Ubuntu 基线行为（官方包同样缺该预编译）；确认其是否被 Linux 路径使用，若确实影响且官方包一样，记为上游既有问题 |
| R7 | 路径写死 `/opt/TeleAgent` | 低/中 | asar 外仅 3 处已识别；运行期 grep 进程/日志确认；如必须该路径，可提供 NixOS 模块软链（需可写 `/opt`，默认不启用） |
| R8 | 许可不明不可进入 nixpkgs | 确定/低 | 私有 flake + `unfree`，文档写明不对外分发 |
| R9 | 依赖遗漏（如 `libXt.so.6` 不在 deb Depends 里） | 中/高 | autoPatchelf 自动发现 + 静态 `ldd` 全量检查 + 启动日志 |
| R10 | 捆绑 Python HTTPS 证书/CA 路径不匹配 | 中/中 | 包装脚本导出 `SSL_CERT_FILE`；P4 验证一条需要网络/证书的工具调用 |
| R11 | 外部脚本 shebang 依赖 PATH 中 python3/node | 中/中 | P4 检查技能执行时 PATH 来源；必要时包装脚本把捆绑 python 目录或 `python3` 包装加入 PATH（注意不污染宿主） |
| R12 | 单实例锁与用户数据目录（`~/.config/TeleAgent`）与已有安装冲突 | 低/中 | 测试机干净环境验证；明确卸载不删用户数据 |
| R13 | 更新 URL 漂移或重新上传导致哈希变化 | 低/中 | `fetchurl` 锁定 sha256；更新脚本重新抓取并比对/更新哈希 |
| R14 | 首次运行需解压可执行文件，若落到 noexec 挂载（如 `/tmp`）会失败 | 低/低 | NixOS `/tmp` 可能 noexec，验证首次运行解压目标；必要时包装脚本指定 `TMPDIR` 到用户可执行目录/环境变量 |

## 6. 验收标准（详见验证文件）

- A1 构建可复现：两次独立构建输出一致；离线环境构建通过；
- A2 ELF 静态检查通过：24 个目标 ELF（或其白名单子集）全部无缺失依赖、无 `/lib64/ld-linux*` 残留、无指向非 store 的绝对 rpath；
- A3 NixOS 安装后：`teleagent` 命令、desktop 项、图标、`teleai-cowork://` 协议在 X11 与 Wayland 下均可用；
- A4 核心功能：主界面加载、登录/对话链路、内置 Python 工具调用、Node 工具/终端、ripgrep 调用、文件读写落到用户目录、退出无残留进程；
- A5 更新脚本可把版本从 3.2.0 升到下一版并通过 A1–A4 的 P0 级用例（若届时存在新版）；
- A6 全部结果形成可审阅测试报告。

## 7. 资源与前提

- 本机（Ubuntu 24.04，无 nix）：仅用于解包分析与文档，不安装 nix 环境；
- NixOS 验证环境候选：74（参考机）、130（已验证参照机）、本机 libvirt 新建测试 VM（经 SPICE 截图）。**使用前需你指定一台/确认授权**；
- 构建期依赖：`nixpkgs` 锁定（建议随 74/130 当前 channel 同版本，保证 glibc 与运行环境一致）、`autoPatchelfHook`、`dpkg`（或 `ar`+`xz`+`tar` 纯 Nix 解包）、GTK/NSS 等运行库、`cacert`、`hicolor-icon-theme`；
- 交付报告偏好：图文并茂 PDF（如你后续要求）。

> AI生成
