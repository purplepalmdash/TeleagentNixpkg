# TeleAgent 3.4.0（amd64 .deb）→ Nix Flake 打包项目

**简体中文 | [English](README_EN.md)**

> 状态：**3.4.0 已构建并通过静态检查/复现校验**；3.3.0 已归档（分支 `release/3.3`、tag `v3.3.0`），3.2.0 归档在分支 `release/3.2`（tag `v3.2.0`）；3.4.0 位于 `main` / `release/3.4`（tag `v3.4.0`）。仓库已配置 GitHub Actions（CI 云端构建校验、Release 云端构建与闭包发布、Upstream Watch 每周自动探测上游新版并开 PR）。详见 [CHANGELOG.md](CHANGELOG.md)、[docs/06-branching-release-ci.md](docs/06-branching-release-ci.md)、[docs/05-progress-log.md](docs/05-progress-log.md)。
> **Gitee 镜像说明**：Gitee 社区版对 Release 附件限制严格（单附件 ≤ 100 MB、每仓库附件总量 ≤ 1 GiB），无法承载本项目的闭包等 Release 产物。**Gitee 仅作为代码/分支/标签镜像，Release 包与附件请前往 GitHub Releases 下载**：<https://github.com/purplepalmdash/TeleagentNixpkg/releases>。
> 输入物料：官方 `TeleAgent-3.4.0-amd64.deb`（410,243,500 字节，sha256 `6c4c96a6…a524460`）；仓库不提交该二进制，构建时由 `fetchurl` 按 SHA256 校验自动下载。3.3.0 归档见 `release/3.3` 分支（tag `v3.3.0`），3.2.0 归档见 `release/3.2` 分支。
> 验证环境：NixOS 26.11（x86_64，Xfce+SDDM）；环境搭建与耗时记录见 [test_environment.md](test_environment.md)。完整验证证据（日志/截图/DB 快照，含测试机与测试账号信息）在本地 `evidence/`，已从 Git 排除。

## 项目目的

官方目前只提供 `.deb` 安装包（面向 Debian/Ubuntu 系发行版：依赖 `dpkg`、可写的 `/opt` 安装目录、setuid 沙箱等）。而 NixOS 没有 `dpkg`/`apt`，系统和 `/nix/store` 都是只读、声明式管理，因此 NixOS 用户无法直接安装或长期维护这个 `.deb`。

本项目的目的就是把 TeleAgent 3.4.0 的官方 `.deb` **可复现地封装为 NixOS 可用的 Nix Flake 包**：保留官方 Electron / Python / Node / ripgrep 运行时，补齐 ELF 依赖并移植启动器逻辑（Wayland→XWayland、输入法、证书、GPU、沙箱、只读权限修复等），让 NixOS 用户可以像普通 Nix 包一样构建、安装（桌面菜单/图标/`teleai-cowork://` 协议）、升级（`scripts/update.sh`）和验证（静态检查/离线重建/验收报告），而不必手工解包 deb 或维护 FHS 容器。

## 界面预览

![TeleAgent 在 NixOS 26.11 测试机上运行（Xfce 4.20 / X11 + neofetch）](docs/assets/teleagent-nixos-neofetch.jpg)

> 测试机 NixOS 26.11（Xfce / X11）上的实际运行截图：背景为 TeleAgent 应用内的工具调用结果，终端中运行 `neofetch` 展示系统信息。

## 快速使用（NixOS）

> **先看这里**：支持 `x86_64-linux`（已在 NixOS 26.11 实测）；需要启用 flakes（`nix-command flakes`）；上游许可为 unfree（License: unknown，仅限私有使用），需设置 `nixpkgs.config.allowUnfree = true`。
> 仓库地址：GitHub `github:purplepalmdash/TeleagentNixpkg`；Gitee `git+https://gitee.com/dash1218/teleagent-nixpkg`（下文示例默认用 GitHub 地址，Gitee 用户按注释替换即可）；本地仓库可直接用 `path:/path/to/teleagent_nixpkg`。
> **重要**：直接用 `nix run` 或 `./result/bin/teleagent` 可临时运行，但**不会进入桌面菜单**；要让菜单、图标、`teleai-cowork://` 协议生效，请用「方式二」或「方式三」安装到系统/用户 profile。安装后菜单位置为 **Applications → Development → TeleAgent**（官方 desktop 的 `Categories=Development`）。

### 方式一：零安装，命令行先跑起来

```bash
# 进入仓库（或先 git clone 你的仓库 / fork）
cd teleagent_nixpkg

# 构建并运行；首次需要联网拉取 nixpkgs 源与依赖（国内加速见下方“常见问题”）
nix build .#teleagent
./result/bin/teleagent

# 如果卡在 downloading github.com/NixOS/nixpkgs/archive/....tar.gz（首次从 GitHub 拉 53 MiB 源码很慢）：
# 用本机 NixOS 已有的 nixpkgs 构建，省掉这次 GitHub 下载（输出路径会因 nixpkgs 版本不同而不同）
nix build .#teleagent \
  --override-input nixpkgs "path:$(nix eval --raw --impure --expr '<nixpkgs>')"
```

或者不克隆，直接远程运行（第一次构建时间相同）：

```bash
# GitHub
nix run github:purplepalmdash/TeleagentNixpkg#teleagent
# 或 Gitee
nix run git+https://gitee.com/dash1218/teleagent-nixpkg#teleagent
```

启动需要图形会话（X11，或 Wayland + XWayland）。首次启动会进入登录页，需要手机号验证码 / 账号 / 扫码登录后才能使用对话与工具。

### 方式二：NixOS 配置安装（推荐，菜单/图标/协议入口自动生效）

**用 NixOS flake 配置**（把下面内容合并进你现有的 `flake.nix`）：

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    teleagent.url = "github:purplepalmdash/TeleagentNixpkg";   # Gitee 用 git+https://gitee.com/dash1218/teleagent-nixpkg；本地用 path:/path/to/teleagent_nixpkg
    teleagent.inputs.nixpkgs.follows = "nixpkgs";   # 复用你现有的 nixpkgs，避免再下载一份 53 MiB 源码
  };

  outputs = { self, nixpkgs, teleagent, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        teleagent.nixosModules.default
        ({ ... }: {
          programs.teleagent.enable = true;            # 安装包 + 桌面文件 + 图标 + 协议注册
          nixpkgs.config.allowUnfree = true;           # 许可为 unfree，必须放行
        })
      ];
    };
  };
}
```

```bash
sudo nixos-rebuild switch --flake .#myhost
```

> 安装完成后，`teleagent` 命令在 `/run/current-system/sw/bin/teleagent`，桌面文件在 `/run/current-system/sw/share/applications/teleagent.desktop`。
> 若 Xfce 菜单没有立刻刷新：执行一次 `xfce4-panel -r`（仅重启面板显示），或在 Applications → Development 下查看。

**不用模块，直接 overlay / `configuration.nix`（渠道或 flake 均可）**：

```nix
{ config, lib, pkgs, ... }:
{
  nixpkgs.config.allowUnfree = true;
  nixpkgs.overlays = [
    (final: prev: {
      teleagent = final.callPackage /path/to/teleagent_nixpkg/pkgs/teleagent { };
    })
  ];
  environment.systemPackages = [ pkgs.teleagent ];
  # 显式保证协议关联（模块会自动做；手动安装建议加上）
  xdg.mime.defaultApplications = {
    "x-scheme-handler/teleai-cowork" = "teleagent.desktop";
  };
}
```

```bash
sudo nixos-rebuild switch
```

> 用远程 flake 的 overlay 也可以：在配置中加入 `nixpkgs.overlays = [ teleagent.overlays.default ];` 后再 `environment.systemPackages = [ pkgs.teleagent ];`（`pkgs` 需在模块参数中）。

### 方式三：Home-Manager 单用户安装（可选）

在 flake 的 inputs 加入 `teleagent.url = "github:purplepalmdash/TeleagentNixpkg";`（Gitee 用 `git+https://gitee.com/dash1218/teleagent-nixpkg`，本地用 `path:...`），并建议加一行 `teleagent.inputs.nixpkgs.follows = "nixpkgs";` 复用现有 nixpkgs（避免再拉取 53 MiB 源码），然后在 Home-Manager 配置中：

```nix
modules = [
  teleagent.homeModules.default
  ({ ... }: {
    programs.teleagent.enable = true;   # home.packages + xdg.mimeApps 协议关联
    nixpkgs.config.allowUnfree = true;
  })
];
```

> Home-Manager 模块已通过语法检查；真实 Home-Manager 环境尚未在测试机实跑（系统级安装方式已完整验证）。

### 常用操作

```bash
# 启动（安装后）
teleagent

# 测试协议唤端（已运行实例会被聚焦；未运行则启动）
xdg-open 'teleai-cowork://test'

# 升级到官方新版本（下载新 deb → 更新哈希 → 生成新基线 → 构建 → 静态检查 → flake check）
bash scripts/update.sh 3.4.1
sudo nixos-rebuild switch --flake .#myhost    # 或你自己的重建命令（overlay/渠道方式用 nixos-rebuild switch）

# 自检：在线/离线/干净目录重建 + nix flake check + 体积（需在仓库根目录执行）
bash tests/repro-build.sh
```

> 不建议依赖应用内自动更新（Nix store 只读，应用内 `in-app` 更新在 NixOS 上不可用）；升级请统一走 `scripts/update.sh` + 重建系统。

### 常见问题

- **卡在下载 nixpkgs 源码（`unable to download 'https://github.com/NixOS/nixpkgs/archive/dd3cfcafd316….tar.gz'` / `[x/52.9 MiB DL]`）**：`--option substituters` 只加速预构建二进制缓存，nixpkgs 源码仍由 Nix 直接从 GitHub 拉取（约 53 MiB，国内常超时或只有几十 KB/s）。三个办法：
  1. **NixOS 配置安装（方式二/三）**：给 flake input 加 `teleagent.inputs.nixpkgs.follows = "nixpkgs";`（已写进上方示例），直接复用你系统已有的 nixpkgs，不下载这份源码。
  2. **仓库内直接构建**：改用本机渠道的 nixpkgs 覆盖输入（已写入方式一命令）：
     ```bash
     nix build .#teleagent \
       --override-input nixpkgs "path:$(nix eval --raw --impure --expr '<nixpkgs>')"
     ```
     实测：用本机 NixOS 26.11 渠道的 nixpkgs（rev `278fc0985ac9`，非 lock 的 `dd3cfcafd316`）构建成功（41.7 s，依赖从 SJTUG 拉取，静态检查 10 项 PASS）；因为 nixpkgs 版本不同，产物哈希会与验收报告锚点不同。
  3. **需要严格复现锁定 rev（`dd3cfcafd316…`）时**：如果当前机器的渠道源恰好就是该 rev（`NIXPKGS=$(nix eval --raw --impure --expr '<nixpkgs>'); cat "$NIXPKGS/.git-revision"`），可直接预置到 store 后离线构建：
     ```bash
     NIXPKGS=$(nix eval --raw --impure --expr '<nixpkgs>')
     nix store add-path --name source "$NIXPKGS"        # 生成 Nix 期望的 xxxx-source 源路径
     nix build .#teleagent --offline
     ```
     或者从任意已缓存该源路径的机器拷贝（若 SSH/Nix 可达）：`nix copy --from ssh://user@HOST --no-check-sigs /nix/store/kw554h84r2jl4ih5ansqrqyv81andc5s-source`。
- **国内构建/下载慢**：在 NixOS 配置中加入国内 substituter（并把 flakes 打开）后重建：
  ```nix
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    substituters = [
      "https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store"
      "https://cache.nixos.org/"
    ];
  };
  ```
  `flake.lock` 已锁定 nixpkgs rev（`dd3cfcafd316…`）；首次仍需从 GitHub 拉取 nixpkgs 源码，详见 `test_environment.md` 的离线预置办法。
- **许可**：上游为商业闭源软件（`License: unknown`），本仓库仅提供私有 flake/overlay 封装，请勿公开分发；`allowUnfree = true` 或覆盖 `package` 自行放行。
- **平台**：仅 `x86_64-linux`；包体约 1.2 GiB（闭包约 2.0 GiB，含 Playwright Chromium 映射目录）。Electron 43.1.0 运行时不可替换为 nixpkgs 的 electron。
- **HTML→PDF（Playwright）**：启动包装脚本会自动把 Playwright 指向包内 Node 与 Chromium 映射（nixpkgs `playwright-driver` 的 Chromium），并把 libstdc++ 追加到 `LD_LIBRARY_PATH`，因此技能首次创建 `~/.html-convert-env` 后可直接转 PDF——不需要 `nix-ld`，也不需要手工安装浏览器。若你自行设置了 `PLAYWRIGHT_NODEJS_PATH` / `PLAYWRIGHT_BROWSERS_PATH`，包装脚本不会覆盖。详见 [Issue #1](https://github.com/purplepalmdash/TeleagentNixpkg/issues/1)。
- **Wayland / 输入法**：Wayland 会话下 wrapper 会自动加 `--ozone-platform=x11` 并推导 `GTK_IM_MODULE`；所有命令行/桌面启动均需图形会话。
- **数据位置**：首次启动生成 `~/.config/TeleAgent`、`~/.local/share/TeleAgent`；wrapper 已处理 Nix store 只读权限拷贝问题，卸载包不会删除用户数据。
- **开机自启**：应用设置里的「开机自启」会写 `~/.config/autostart/teleai-super-agent.desktop`，其 `Exec` 是 `/nix/store/.../lib/teleagent/teleagent` 真实路径（绕过包装脚本：没有 PLAYWRIGHT/CA/ANGLE/权限修复等环境，且升级后会指向旧版本）。建议把该 `Exec` 改为 `/run/current-system/sw/bin/teleagent`，或删除该文件改用系统会话自启动。
- **应用运行异常时**：日志在 `~/.local/share/TeleAgent/logs/`；静态自检可用 `bash tests/static-check.sh result`（自动按当前包版本选择基线与 asar 校验文件；需要 `patchelf`、`binutils`，脚本会自动在 `/nix/store` 查找）。

## 分支、Release 与自动化

| 分支 / 标签 | 说明 |
| --- | --- |
| `main` | 最新稳定版本（当前 3.4.0） |
| `release/3.2` | 3.2.0 交付归档（tag `v3.2.0`） |
| `release/3.3` | 3.3.0 交付分支，已归档（冻结于 `e80827f`，含 HTML→PDF 修复 #1；tag `v3.3.0`） |
| `release/3.4` | 3.4.0 交付分支（tag `v3.4.0`） |
| `dev/<version>` | 上游新版本开发分支；由 `Upstream Watch` 自动创建并提 PR（`scripts/update.sh` 完成更新+构建+静态检查） |

GitHub Actions：

- **CI**：push/PR 时云端 `nix build .#teleagent` + `tests/static-check.sh` + `nix flake check --offline`；
- **Release**：推送 tag `v*`（或手动 `workflow_dispatch` 指定 tag）时云端构建、离线重建校验、导出 Nix 闭包 `teleagent-<version>-x86_64-linux.closure.zst` 并创建/更新 GitHub Release 与资产；
- **Upstream Watch**：每周一 UTC 03:17 用 `scripts/check-upstream.sh` 探测官方 CDN 新版本，自动在 `dev/<version>` 上执行 `scripts/update.sh` 并开 PR。

- **Releases**：[v3.4.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.4.0)（云端构建，含 Nix 闭包资产）、[v3.3.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.3.0)、[v3.2.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.2.0)（归档）

详细流程见 [docs/06-branching-release-ci.md](docs/06-branching-release-ci.md)。

## 项目目标

把官方 deb 发行包可复现地封装为 NixOS 可用的 Nix 包（私有 flake + overlay，非 nixpkgs 主线），做到：

1. `nix build` 一次成功、纯离线、哈希锁定，不修改 `app.asar` 内容；
2. 在 NixOS 上正常启动、核心功能可用（窗口、对话、工具运行、深度链接、桌面图标）；
3. 有可重复执行的验证方案与验收报告。

## 文档索引

| 文档 | 作用 |
| --- | --- |
| [docs/01-project-plan.md](docs/01-project-plan.md) | 项目计划：现状结论、技术路线选型、阶段里程碑、风险登记、验收标准 |
| [docs/02-action-plan.md](docs/02-action-plan.md) | 行动文件：分阶段操作清单（命令草案、检查点、失败回退）；Phase 1–5 已执行，详见进度记录 |
| [docs/03-verification-plan.md](docs/03-verification-plan.md) | 验证文件：验证策略、环境矩阵、测试用例表、自动检查项、通过判定 |
| [docs/04-project-files.md](docs/04-project-files.md) | 项目文件：目标仓库目录树、各文件职责、核心 Nix/包装脚本设计草案、deb→Nix 映射 |
| [docs/05-progress-log.md](docs/05-progress-log.md) | 进度记录：Phase 1–5 及 3.3.0/3.4.0 更新的执行时间线、踩坑与修复、门禁结果、验证证据索引 |
| [docs/06-branching-release-ci.md](docs/06-branching-release-ci.md) | 分支模型（main / dev / release / tag）、GitHub Actions 工作流、云端产物与长期自动跟踪机制 |
| [CHANGELOG.md](CHANGELOG.md) | 版本更新记录（v3.4.0、v3.3.0、v3.2.0）与验证锚点 |
| [docs/releases/3.4.0.md](docs/releases/3.4.0.md) / [3.3.0.md](docs/releases/3.3.0.md) / [3.2.0.md](docs/releases/3.2.0.md) | 各版本 Release 说明与上游差异/验证结果 |
| [TeleAgent-NixOS-验收报告.pdf](TeleAgent-NixOS-验收报告.pdf) | 3.2.0 的 14 页 PDF 验收报告（历史归档；3.3.0/3.4.0 验证结果见 release 说明与 CHANGELOG） |
| [test_environment.md](test_environment.md) | 测试环境记录：NixOS 测试机图形界面搭建步骤、耗时、验证证据与使用备忘（含测试机配置样例） |

## 勘察关键结论（已实测）

- 实际形态：**Electron 43.1.0（Chrome 150）应用**。3.4.0 中主程序 `teleagent` 约 221 MB、`app.asar` 约 273 MB，内嵌 **Python 3.12.13**、**Node 24.18.0**、静态 `ripgrep 14.1.1`、原生模块 `uiohook-napi` 与 `node-pty`（3.3.0 新增 Linux x64/arm64 pty 预编译）。
- 3.4.0 共 **27 个 ELF 文件**（x86_64 25 个进入静态扫描），其余为 JS/资源；修 ELF 依赖的工程量可控（11 个白名单 ELF 被 patchelf 改写）。
- 主程序 RPATH 为 `$ORIGIN`，依赖约 34 个系统库；`chrome-sandbox` 依赖 deb postinst 设 setuid（root 4755），**Nix store 内不能保留 setuid**，需要包装脚本策略处理。
- deb 的 postinst 生成 `/opt/TeleAgent/teleagent-launcher`，内含三段逻辑：Wayland 强制 XWayland、GTK 输入法模块补齐、aarch64 Mali `libgbm` 修复。Nix 包必须把这套逻辑搬进包装脚本。
- 应用带 `app-update.yml`（electron-updater，generic 源），在 NixOS 上**自更新路径不可用**（不可写 store、无 dpkg），需在验证阶段确认其触发条件并关闭或隔离。
- 捆绑 Python `ssl/sqlite3/ctypes` 等可正常导入，`ldd` 仅依赖基础 glibc 库；但 `resources/` 在 Nix store 内是**只读**目录，凡运行时可能写入 `resources/` 的功能都列为重点验证项。
- 主进程含 bytenode 字节码（`.jsc`），与 Electron/V8 版本强绑定 → **不能替换成 nixpkgs 的 electron 运行时**，应沿用包内自带的 `teleagent` 二进制并做 ELF 修补。
- 许可标注 `unknown`（厂商：中电信人工智能科技（北京）有限公司），属非自由软件 → 只能放在**私有 flake / overlay**，不进入 nixpkgs 官方仓库。

## 当前状态

- **3.4.0（当前主线）**：`/nix/store/8sc6gk0zrawypx74952nsf57mksxrcw5-teleagent-3.4.0`（derivation `/nix/store/kqv9kg645wmz72qycrba4wsvpbz8bfci-teleagent-3.4.0.drv`，NAR `sha256-70WUuWpsjGsAn1q26yGtYO/AJqOXbTWYu/RIXXc5NaE=`，包体 1.2 GiB / 闭包 2,102,076,520 字节，Release 资产 `closure.zst` 771,083,474 字节）；新基线 `tests/baseline-3.4.0.filelist`（5528 项：826 目录 / 4691 文件 / 11 软链）与 `tests/asar-3.4.0.sha256`（`b4a7bce4…`）；静态检查 10 项 PASS、`tests/repro-build.sh` PASS（1 m 8 s）；测试机 `nixos-rebuild switch --offline` 切换、应用启动冒烟与 HTML→PDF 端到端（20.3 s）验证通过。
- **3.3.0（已归档）**：分支 `release/3.3` 冻结于 `e80827f`（含 HTML→PDF Playwright 修复 #1）；tag `v3.3.0` 为修复前发布锚点（`/nix/store/xdamimiabnz3i3zvndf8rx4jxlx77ipm-teleagent-3.3.0`，NAR `sha256-S43fyAnuZMNZgywrhr4lMQkn33B3YqncTaCc90M0Jik=`）；归档前主线锚点 `/nix/store/wirx7vax7s26pkwn4gq0c8k3bb3sz5jn-teleagent-3.3.0`（NAR `sha256-hi+ne+BQl5VnbXwOPwGbOyw0SKI4KLny+QIHnE+tvhg=`）。
- **3.2.0（已归档）**：tag `v3.2.0`、分支 `release/3.2`；产物 `/nix/store/5pfpqrg6mggb3xamkms7zv3m2zr65pg3-teleagent-3.2.0`，NAR `sha256-HaF//+f5rInEnSj2LbgqX8r13/+v7AbqApeToGcjjZQ=`；验收报告 `TeleAgent-NixOS-验收报告.pdf` 保留为历史归档。
- **工程化**：`scripts/update.sh`、`tests/gen-baseline.sh`（自动生成 baseline + asar 校验）、`scripts/check-upstream.sh`、`.github/workflows/{ci,release,upstream-watch}.yml`、NixOS/Home-Manager 可选模块。
- **可选未做**：Wayland 会话（T41）需另装 compositor；未来版本 in-app 自更新实测；Home-Manager 模块未在真实 HM 环境执行；3.4.0 的独立 PDF 验收报告（当前沿用 3.2 历史报告 + release 说明）。
- **仓库说明**：`TeleAgent-*.deb`、`result*`、`.temp/` 与 `evidence/` 已在 `.gitignore` 中排除；源码/脚本/基线/文档/工作流随仓库提交。

> AI生成
