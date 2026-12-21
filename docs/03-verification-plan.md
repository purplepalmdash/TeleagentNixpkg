# 验证文件：验证策略、测试用例与通过判定

> 状态：计划稿，尚未执行任何一项。执行时把「结果」列填写为实测值并附证据路径。

## 1. 验证策略（由内到外、逐层加码）

```
L0 输入完整性  →  L1 构建与可复现  →  L2 静态 ELF/资源检查  →  L3 安装与桌面集成  →  L4 运行态功能  →  L5 回归/边界/已知限制
```

每层未通过不进入下一层（P0 级用例失败即阻断）；L4 在真实 NixOS 测试机上进行，X11 与 Wayland 各跑一轮。

## 2. 环境矩阵

| 维度 | 取值 | 说明 |
| --- | --- | --- |
| 构建机 | NixOS 测试机（待定）或带 nix 的临时环境 | 锁定 nixpkgs rev，记录 `nix --version`、`uname -a` |
| 运行机 | NixOS 测试机（待确认：74 / 130 / 新建 VM） | 干净用户账号；记录桌面会话类型、是否有 GPU、内核版本、`kernel.unprivileged_userns_clone` 值 |
| 会话 | ① X11（Hyprland 下 XWayland 或独立 X11 会话）② Wayland 原生 | 对应 T07/T08 |
| 输入法 | 无输入法 / fcitx5（或系统已有） | 检查 `GTK_IM_MODULE` 推导与中文输入 |
| 网络 | 正常联网 / 断开外网 | 断开外网用于确认已安装 GUI 能离线启动到界面（不依赖首启下载） |
| 对照基线 | Ubuntu 24.04 上安装同版本 deb（可选） | 用于区分「打包引入的问题」与「应用上游既有行为」（如 node-pty） |

## 3. 测试用例表

级别：**P0 = 阻断发布**；P1 = 核心体验，须有结论；P2 = 加分/边缘。

### L0 输入完整性

| ID | 级别 | 步骤 | 预期 | 证据 |
| --- | --- | --- | --- | --- |
| T00 | P0 | `sha256sum TeleAgent-3.2.0-amd64.deb`、比对大小 | 哈希写入 `version.nix` 且与构建使用的一致；大小 394738632 | 终端输出存档 |
| T01 | P0 | 构建产物内 `resources/app.asar` 的 sha256 与 deb 内解出的比对 | 一致（证明未改 asar） | `sha256sum` 输出 |

### L1 构建与可复现

| ID | 级别 | 步骤 | 预期 | 证据 |
| --- | --- | --- | --- | --- |
| T10 | P0 | `nix build .#teleagent`（锁定 flake.lock） | 退出码 0，产出 `$out` | 构建日志 `tests/logs/build-*.log` |
| T11 | P0 | 两次独立构建比对 `nix path-info` 哈希 | 两次输出完全相同 | 两个哈希输出 |
| T12 | P1 | `nix flake check` | 通过 | 输出 |
| T13 | P1 | 清构建缓存后离线重建（网络命名空间隔离或 `--offline` + 本地缓存） | 成功；若首次必须联网取 deb，单独说明 | 日志 |
| T14 | P2 | `nix path-info -Sh $out` | 记录包体与闭包大小（约 1.2 GB） | 输出 |

### L2 静态检查（`tests/static-check.sh`，自动）

| ID | 级别 | 检查内容 | 预期 | 证据 |
| --- | --- | --- | --- | --- |
| T20 | P0 | 遍历目标 ELF 的 `readelf -l` interpreter | 无 `/lib64/ld-linux-*` 或 `/lib/ld-linux-*` 残留 | 检查脚本输出 |
| T21 | P0 | 对目标 ELF 做 `ldd` / `patchelf --print-needed` 解析 | 无 `not found`；所有非随包 soname 解析到 `/nix/store` | 同上 |
| T22 | P0 | 检查 RPATH/RUNPATH 字符串 | 不含 `/opt/`、`/usr/lib`、`/tools/deps` 等宿主路径；`teleagent` 保留 `$ORIGIN` | 同上 |
| T23 | P0 | 文件清单对照基线 | `$out/lib/teleagent` 文件数与权限和基线一致（除说明的受控差异） | `diff` 输出 |
| T24 | P0 | desktop 文件 | `Exec=$out/bin/teleagent %U`、`Icon=teleagent`、`StartupWMClass=teleagent`、`MimeType=x-scheme-handler/teleai-cowork`、`Categories` 等原字段保留 | `cat` 存档 |
| T25 | P1 | 图标集 | 16~512 共 9 档（16/24/32/48/64/96/128/256/512） `.png` 存在于 `$out/share/icons/hicolor/<N>x<N>/apps/teleagent.png` | `find` 输出 |
| T26 | P1 | 二进制包装脚本 | 存在且可执行；直接 `nix run .#teleagent -- --version` 路径不写死 `/opt`；`strings` 中无本地路径泄漏 | 输出 |
| T27 | P2 | 许可/元数据 | `meta.license` 标记 unfree；`meta.mainProgram = "teleagent"` | `nix eval` 输出 |

### L3 安装与桌面集成

| ID | 级别 | 步骤 | 预期 | 证据 |
| --- | --- | --- | --- | --- |
| T30 | P0 | 在测试机以临时 profile 安装（`nix profile install`）或 overlay 测试配置 | 安装成功，无 rebuild 报错 | 命令输出 |
| T31 | P0 | `command -v teleagent`；`nix run .#teleagent --help` | 命令可用，指向 store 包装器 | `which` 输出 |
| T32 | P1 | 桌面菜单/启动器中出现 TeleAgent 且图标正常 | 可见且图标非空白 | SPICE 截图 |
| T33 | P1 | 桌面快捷方式或命令启动后 `StartupWMClass` 匹配 | 任务栏/窗口类为 `teleagent` | 截图 + `xprop`/`hyprctl clients` 输出 |
| T34 | P1 | 协议注册：`xdg-open 'teleai-cowork://test'`（在已有实例运行时） | 唤起到已有实例，不新起重复进程 | 进程列表 + 应用日志 |
| T35 | P2 | 卸载（`nix profile remove teleagent`） | 包与 desktop 项消失；`~/.config/TeleAgent` 保留 | 前后对比 |

### L4 运行态功能

> 每条用例要求：启动命令、日志路径、截图文件、时间戳。

| ID | 级别 | 步骤 | 预期 | 证据 |
| --- | --- | --- | --- | --- |
| T40 | P0 | X11 会话下 `teleagent`（或菜单启动） | 主窗口出现并稳定 ≥60 秒，无 `CBackend::create() failed` / sandbox fatal 日志 | 日志 + 截图 |
| T41 | P0 | Wayland 会话下 `teleagent` | 自动加 `--ozone-platform=x11`，窗口出现；`TELEAGENT_OZONE_REASON=wayland-x11-compat`；设置 `TELEAGENT_KEEP_WAYLAND=1` 时走原生 Wayland（P1） | 日志 + 截图（X11 与 Wayland 各一张） |
| T42 | P0 | 检查启动日志中沙箱相关行 | 默认 userns 可用时不带 `--no-sandbox` 正常启动；`TELEAGENT_NO_SANDBOX=1` 时能启动；userns 不可用时自动回退并打印提示 | 日志摘录 |
| T43 | P0 | 进入对话界面并完成一轮实际对话（需联网/账号可用；离线则至少完成界面加载与本地历史读取） | 界面渲染正常、消息可发送/接收或正确提示登录 | 截图 + 日志 |
| T44 | P0 | 内置 Python 工具调用（如执行一段读取文件并输出的 bash/python 任务） | 使用捆绑 Python 3.12.13 成功执行，无 `No such file`/缺库 | 任务输出 + `ps` 记录解释器路径为 store 内 |
| T45 | P1 | 内置 Node/终端工具（含 `node-pty`） | 与 deb 基线对照：官方行为正常则 Nix 版正常；若官方 Linux 同样不可用，记录为上游既有问题 | 对照记录 |
| T46 | P1 | ripgrep 搜索工具 | 返回结果正确 | 任务输出 |
| T47 | P1 | 生成/导出文件（文档/表格类技能）写入用户目录 | 文件出现在用户工作目录，权限正常；不尝试写 `$out` | 文件路径 + 日志 |
| T48 | P1 | 技能脚本 shebang（`#!/usr/bin/env python3`） | 运行正常或证实应用显式调用捆绑解释器 | 日志/`ps` |
| T49 | P1 | 检查只读写入：运行后 `find $out -newer $out` 为空；strace/日志中无对 store 的写尝试 | 无写入 store 报错；`~/.config/TeleAgent`、`~/.cache/teleagent-updater` 等按预期生成 | 命令输出 + 目录树 |
| T50 | P1 | 自动更新：等待/触发更新检查，观察日志与 `~/.cache/teleagent-updater` | 不尝试 `dpkg -i` 或失败后安静；若触发可用禁用手段 | 日志 |
| T51 | P1 | 首次运行解压内置运行时（`super-agent-code`、`ais`） | 落点在用户可写且可执行目录；重复启动不重复解压导致错误 | `find ~ -name 'super-agent*'`、日志 |
| T52 | P1 | 文件对话框（打开/保存）、系统托盘/通知 | 正常弹出与工作（GTK 模态窗） | 截图 |
| T53 | P1 | 输入法：有 fcitx5 时中文可输入；`GTK_IM_MODULE` 未设时按规则推导 | 可输入；`TELEAGENT_OZONE_REASON` 正确 | 截图 + 日志 |
| T54 | P1 | 有 GPU（Mesa）与无 GPU（软件渲染）环境启动 | 均能启动；GL/Vulkan 报错仅限不影响界面的警告 | 日志 |
| T55 | P1 | 应用内 HTTPS 请求（证书校验） | 成功，不出现证书路径错误（`SSL_CERT_FILE` 生效） | 日志 |
| T56 | P1 | 退出/关闭 | 进程全部退出（`pgrep -f teleagent` 为空），无崩溃日志 | 命令输出 |
| T57 | P1 | 多实例：在应用运行时再次执行 `teleagent` | 唤起已有实例（`[bootstrap] Another instance is running` 行为），不出现双窗口/RPC 错误 | 日志 |
| T58 | P2 | 系统通知点击、宠物/桌宠窗口（`pet-shell`） | 正常显示/可关闭 | 截图 |
| T59 | P2 | 断网启动 | 能进入界面并给出网络错误提示，不卡死 | 截图 |

### L5 回归 / 交付

| ID | 级别 | 步骤 | 预期 | 证据 |
| --- | --- | --- | --- | --- |
| T60 | P0 | `scripts/update.sh` 演练（以当前 3.2.0 为新版本重跑一遍） | 能重新取哈希、更新 version.nix、构建通过 | 脚本输出 |
| T61 | P1 | 若官方存在 >3.2.0 版本，实际升级并按 P0 用例冒烟 | 升级后 T00/T10/T20–T24/T40–T44 通过 | 升级日志 |
| T62 | P1 | 报告输出 | 含环境、哈希、用例结果表、截图、已知限制 | 报告文件 |
| T63 | P2 | 可选 NixOS/Home-Manager 模块测试 | `programs.teleagent.enable=true` 后等价于手动安装 | 测试记录 |

## 4. 自动化检查清单（拟新增到仓库）

| 脚本 | 作用 | 运行时机 |
| --- | --- | --- |
| `tests/static-check.sh` | 实现 T20–T25（ELF 解释器/依赖/RPATH/asar 哈希/desktop/图标），失败即非零退出 | 每次 `nix build` 后（也可挂 `installCheck`） |
| `tests/compare-baseline.sh` | T23：`$out/lib/teleagent` 对 `baseline-3.2.0.filelist` 的差异报告 | P3 |
| `tests/repro-build.sh` | T11：两次构建 + `nix path-info` 比对 | P3 |
| `tests/vm-runtime-test.sh`（可选，nixosTest） | T40–T44 的 headless/虚拟显示冒烟：启动 → 等窗口/日志关键字 → 截图 → 退出 | P4 前/回归 |
| `tests/collect-evidence.sh` | 在测试机收集日志、`ps`、窗口截图、`~/.config/TeleAgent` 目录树到统一时间戳目录 | P4 每次运行 |

## 5. 通过判定与报告格式

- **发布判定**：P0 用例 100% 通过；P1 用例通过率 ≥ 90%，未通过项有明确结论（打包缺陷须修复，应用上游缺陷须附 deb 基线对照）；P2 失败只记录。
- **证据规范**：每条用例记录实测值、命令、时间戳、日志/截图相对路径；截图存 `evidence/YYYYMMDD-HHMM/<Txx>-*.png`。
- **失败模板**：
  ```
  Txx | FAIL | 现象 | 复现命令 | 日志关键行 | 归因(打包/上游/平台) | 处置(修复/已知限制/待定)
  ```
- **已知差异模板**（供交付报告）：
  - 自更新由 `nix flake update`/`update.sh` 替代；
  - AppArmor 不安装（profile 写死 `/opt/TeleAgent/teleagent`，NixOS 不需要）；
  - UOS/麒麟/V10 桌面快捷方式创建逻辑不移植；
  - arm64 未覆盖。

> AI生成
