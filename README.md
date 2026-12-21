# TeleAgent 3.2.0（amd64 .deb）→ Nix Flake 打包项目

**简体中文 | [English](README_EN.md)**

> 状态：**Phase 1–5 全部完成**：可复现 Nix Flake 包、系统安装、运行验证、升级脚本、可选模块与 14 页 PDF 验收报告均已交付；核心用例全部通过，仅余可选后续（Wayland T41、未来版本自更新实测、HM 实机验证）。详见 [docs/05-progress-log.md](docs/05-progress-log.md) 与 [TeleAgent-NixOS-验收报告.pdf](TeleAgent-NixOS-验收报告.pdf)。
> 输入物料：官方 `TeleAgent-3.2.0-amd64.deb`（394,738,632 字节，sha256 `af946543…99b5ac74`）；仓库不提交该二进制，构建时由 `fetchurl` 按 SHA256 校验自动下载。
> 验证环境：NixOS 26.11（x86_64，Xfce+SDDM）；环境搭建与耗时记录见 [test_environment.md](test_environment.md)。完整验证证据（日志/截图/DB 快照，含测试机与测试账号信息）在本地 `evidence/`，已从 Git 排除。

## 项目目的

官方目前只提供 `.deb` 安装包（面向 Debian/Ubuntu 系发行版：依赖 `dpkg`、可写的 `/opt` 安装目录、setuid 沙箱等）。而 NixOS 没有 `dpkg`/`apt`，系统和 `/nix/store` 都是只读、声明式管理，因此 NixOS 用户无法直接安装或长期维护这个 `.deb`。

本项目的目的就是把 TeleAgent 3.2.0 的官方 `.deb` **可复现地封装为 NixOS 可用的 Nix Flake 包**：保留官方 Electron / Python / Node / ripgrep 运行时，补齐 ELF 依赖并移植启动器逻辑（Wayland→XWayland、输入法、证书、GPU、沙箱、只读权限修复等），让 NixOS 用户可以像普通 Nix 包一样构建、安装（桌面菜单/图标/`teleai-cowork://` 协议）、升级（`scripts/update.sh`）和验证（静态检查/离线重建/验收报告），而不必手工解包 deb 或维护 FHS 容器。

## 界面预览

![TeleAgent 3.2.0 在 NixOS 26.11 测试机上运行（Xfce 4.20 / X11 + neofetch）](docs/assets/teleagent-nixos-neofetch.jpg)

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
bash scripts/update.sh 3.2.1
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
- **平台**：仅 `x86_64-linux`；包体约 1.2 GiB（闭包约 1.45 GiB）。Electron 43.1.0 运行时不可替换为 nixpkgs 的 electron。
- **Wayland / 输入法**：Wayland 会话下 wrapper 会自动加 `--ozone-platform=x11` 并推导 `GTK_IM_MODULE`；所有命令行/桌面启动均需图形会话。
- **数据位置**：首次启动生成 `~/.config/TeleAgent`、`~/.local/share/TeleAgent`；wrapper 已处理 Nix store 只读权限拷贝问题，卸载包不会删除用户数据。
- **应用运行异常时**：日志在 `~/.local/share/TeleAgent/logs/`；静态自检可用 `bash tests/static-check.sh result tests/baseline-3.2.0.filelist`（需要 `patchelf`、`binutils`，脚本会自动在 `/nix/store` 查找）。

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
| [docs/05-progress-log.md](docs/05-progress-log.md) | 进度记录：Phase 1–5 执行时间线、踩坑与修复、门禁结果、验证证据索引 |
| [TeleAgent-NixOS-验收报告.pdf](TeleAgent-NixOS-验收报告.pdf) | 14 页 PDF 验收报告：结论、方案、构建/复现、静态检查、运行验证（含登录后工具调用）、维护脚本与模块、限制与证据索引 |
| [test_environment.md](test_environment.md) | 测试环境记录：NixOS 测试机图形界面搭建步骤、耗时、验证证据与使用备忘（含测试机配置样例） |

## 勘察关键结论（已实测）

- 实际形态：**Electron 43.1.0（Chrome 150）应用**。主程序 `teleagent` 219 MB、`app.asar` 244 MB，内嵌 **Python 3.12.13**（341 MB）、**Node 24.18.0**（132 MB）、静态 `ripgrep 14.1.1`（30 MB）、原生模块 `uiohook-napi`、`node-pty`。
- 全包只有 **24 个 ELF 文件**，其余为 JS/资源；修 ELF 依赖的工程量可控。
- 主程序 RPATH 为 `$ORIGIN`，依赖约 34 个系统库；`chrome-sandbox` 依赖 deb postinst 设 setuid（root 4755），**Nix store 内不能保留 setuid**，需要包装脚本策略处理。
- deb 的 postinst 生成 `/opt/TeleAgent/teleagent-launcher`，内含三段逻辑：Wayland 强制 XWayland、GTK 输入法模块补齐、aarch64 Mali `libgbm` 修复。Nix 包必须把这套逻辑搬进包装脚本。
- 应用带 `app-update.yml`（electron-updater，generic 源），在 NixOS 上**自更新路径不可用**（不可写 store、无 dpkg），需在验证阶段确认其触发条件并关闭或隔离。
- 捆绑 Python `ssl/sqlite3/ctypes` 等可正常导入，`ldd` 仅依赖基础 glibc 库；但 `resources/` 在 Nix store 内是**只读**目录，凡运行时可能写入 `resources/` 的功能都列为重点验证项。
- 主进程含 bytenode 字节码（`.jsc`），与 Electron/V8 版本强绑定 → **不能替换成 nixpkgs 的 electron 运行时**，应沿用包内自带的 `teleagent` 二进制并做 ELF 修补。
- 许可标注 `unknown`（厂商：中电信人工智能科技（北京）有限公司），属非自由软件 → 只能放在**私有 flake / overlay**，不进入 nixpkgs 官方仓库。

## 当前状态与下一步

- **已完成**：`flake.nix`/`flake.lock`（锁定 nixpkgs `dd3cfcafd316…`，输出 package/overlay/check/nixosModules/homeModules）、`pkgs/teleagent/{default.nix,launcher.sh,teleagent.desktop}`、`tests/{baseline-3.2.0.filelist,compare-baseline.sh,gen-baseline.sh,static-check.sh,repro-build.sh}`、`scripts/update.sh`、`modules/{nixos,home-manager}/teleagent.nix`；测试机当前产物 `/nix/store/5pfpqrg6mggb3xamkms7zv3m2zr65pg3-teleagent-3.2.0`（包体 1.2 GiB，闭包 1.5 GiB，NAR `sha256-HaF//+f5rInEnSj2LbgqX8r13/+v7AbqApeToGcjjZQ=`，含 GPU 与只读权限两个 wrapper 修复），静态检查与 flake check 全 PASS。
- **已完成（P3/复现）**：`flake.nix` 含 `checks.x86_64-linux.static-check`；`tests/repro-build.sh` 一键复现检查（在线/离线/干净目录 `--rebuild`、`nix flake check --offline`）在最终产物上重跑全 PASS（NAR 哈希前后一致）。
- **已完成（P4 主体）**：overlay 安装到系统 profile，菜单/图标/终端启动/`teleai-cowork://` 冷热唤端/单实例/退出清理/托盘/运行时解压/捆绑 Python+Node+ripgrep 组件/HTTPS 全部验证；修复 GPU ANGLE（wrapper 注入 `LD_LIBRARY_PATH` 指向 libglvnd）与只读拷贝 EACCES（wrapper 启动前 `chmod -R u+w ~/.config/TeleAgent`）两个 NixOS 特有问题。
- **已完成（P4 收尾）**：用户登录后补测应用内对话（`TELEAGENT_OK_42` 回复）与工具调用链（`exec_command`/`write`/`rg`：Python 3.12.13、Node 24.18.0、ripgrep 14.1.1、`#!/usr/bin/env python3` 脚本执行、HTTPS 200、文件写入用户工作空间）全部 PASS，证据见本地归档 `evidence/p4-20261221/`（不随 Git 发布）。
- **已完成（P5）**：`scripts/update.sh`（3.2.0 全流程演练 25.6 s、失败回滚演练通过）、`tests/gen-baseline.sh`（重生成基线逐字节一致）、NixOS 模块（求值 + 实机 dry-build 通过）/ Home-Manager 模块（语法通过）、14 页 PDF 验收报告 `TeleAgent-NixOS-验收报告.pdf`。
- **可选未做**：Wayland 会话（T41）需另装 compositor；自动更新未来版本 in-app 模式、文件对话框/桌宠目检未覆盖；Home-Manager 模块未在真实 HM 环境执行。
- **仓库说明**：`TeleAgent-*.deb`、`result*`、`.temp/` 与 `evidence/` 已在 `.gitignore` 中排除；验收报告、文档与源码/脚本/基线随仓库提交。

> AI生成
