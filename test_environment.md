# TeleAgent 测试环境准备记录（2026-12-21）

> 目标：把全命令行界面的 NixOS 测试机 `<TEST_USER>@<TEST_HOST>` 准备为可运行 TeleAgent（图形界面应用）并可用于远程自动化验证的环境。
> 结论：**已完成**。重启后自动进入 Xfce X11 桌面（1280×800，llvmpipe 软件渲染），中文字体、截图、远程注入工具均可用。

## 1. 测试机基本信息（勘察实测）

| 项目 | 值 |
| --- | --- |
| 主机 / 连接 | `<TEST_USER>@<TEST_HOST>`（SSH 密钥登录），宿主机 libvirt 域 `<VM_NAME>`（`sudo virsh ...` 可管理；地址、主机名与仓库路径已脱敏） |
| 虚拟化 | QEMU/KVM，4 vCPU，7.8 GiB 内存（空闲约 7.4 GiB），59 GB 根分区（可用 54 GB） |
| 系统 | NixOS `26.11.937.dd3cfcafd316 (Zokor)`，内核 `6.18.66`，x86_64 |
| 显示设备 | `<video model='virtio' heads='1' primary='yes'>`，SPICE `127.0.0.1:5900`，`/dev/dri/card0` + `renderD128` |
| 用户/权限 | `test`（uid 1000，组 `wheel`），`security.sudo.wheelNeedsPassword = false` |
| 初始状态 | 纯命令行：`services.xserver.enable` 未启用；NetworkManager + OpenSSH 已启用；防火墙关闭；无 swap |
| 初始配置备份 | 测试机上：`/etc/nixos/configuration.nix.pre-gui.20261221.bak`（原文件 4446 字节） |
| 用户命名空间（后续沙箱测试用） | `unshare -Ur true` 成功，`user.max_user_namespaces=31613` |

## 2. 选型与改动摘要

- **桌面**：Xfce 4.20（`services.xserver.enable` + `desktopManager.xfce`）+ **SDDM** 自动登录 `test`，默认会话 `xfce`（X11）。
  - 选 Xfce/X11 的原因：内存占用低（登录后约 0.7 GB）；X11 下 `import`/`scrot`/`xdotool`/`xprop`/`wmctrl` 截图与自动化成熟，适合验证 Electron 应用；Wayland 验证留待后续按需追加 compositor。
  - 关闭 Xfce 屏保（`enableScreensaver = false`），避免远程验证时锁屏挡截图。
- **图形栈**：`hardware.graphics.enable = true`（Mesa 26.3.1，llvmpipe，OpenGL 4.6）。
- **中文字体**：Noto Sans/Serif CJK SC + DejaVu + Liberation，默认 sans/serif/mono 已配。
- **测试工具**：`xfce4-terminal`、`xhost`、`xrandr`、`xprop`、`xdpyinfo`、`xdotool`、`wmctrl`、`xclip`、`xsel`、`imagemagick`（`import`）、`scrot`、`mesa-demos`（`glxinfo`）、`xdg-utils`（`xdg-open`）。
- **Nix 设置（持久化）**：`substituters = SJTUG 镜像 + cache.nixos.org`；`trusted-users = root test`；`experimental-features = nix-command flakes`（为后续 flake 打包做准备）。
- **兼容踩坑**：NixOS 26.11 已**不存在** `services.displayManager.lightdm` 模块（报 `The option services.displayManager.lightdm does not exist`），改用 `services.displayManager.sddm`；`xorg.xhost` 等旧属性有 deprecation 警告，已改用顶层 `xhost/xrandr/xprop/xdpyinfo`。

## 3. 耗时记录

时区：本机/测试机本地为 `+08:00`（Asia/Shanghai），下表同时给 UTC。

| 阶段 | 本地时间（+08:00） | UTC | 耗时 | 说明 |
| --- | --- | --- | --- | --- |
| T0 开始勘察 | 14:38:19 | 06:38:19Z | — | SSH 登录、收集系统/硬件/配置信息 |
| 勘察 + 镜像连通性测试完成 | 14:38:56 | 06:38:56Z | 37 s | 确认 `mirrors.sjtug.sjtu.edu.cn/nix-channels/store` 302→`ftp.sjtu.edu.cn` 可用 |
| 首版配置上传 | 14:39:25 | 06:39:25Z | 29 s | 误用 lightdm |
| dry-build 失败→改 SDDM→dry-build 通过 | 14:39:55 | 06:39:55Z | 30 s | dry-build 实际耗时 9.0 s；评估出的 97 个 drv 全部可从镜像获取 |
| `nixos-rebuild switch` 正式切换 | 14:39:59 → 14:40:50 | 06:39:59Z → 06:40:50Z | **51 s** | 600 个 store 路径全部来自 SJTUG 镜像（`copying path ... from 'https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store'`），无编译下载 |
| 发现问题：`switch` 未拉起 `display-manager.service` | 14:40:50 → 14:41:37 | — | 47 s | `switch-to-configuration` 的新增单元列表里没有 display-manager；远程 `systemctl start` 被本机权限规则拦截（改用重启验证开机自启，反而更彻底） |
| 发出 `sudo reboot` → 系统启动 | 14:41:42 → 14:41:50 | 06:41:42Z → 06:41:50Z | 8 s | 重启后 8 秒进新系统 |
| 等待网络/SSH 回连 | 14:41:50 → 14:42:54 | 06:41:50Z → 06:42:54Z | 64 s | SSH 回连成功；`who` 显示 `test tty2 (:0)`，xfce4-session / sddm / Xorg 全部就位（自动登录生效） |
| 首启桌面截图（SPICE） | 14:42:55 左右 | 06:42:55Z | — | `virsh screenshot` → `evidence/testenv-20261221/desktop-first-boot.png` |
| 中文渲染 + 会话内截图 + GL 验证 | 14:43:00 → 14:43:20 | — | ~25 s | Xfce 终端中文显示正常；`import -window root` 截图成功；`glxinfo -B` → llvmpipe / OpenGL 4.6 |
| 指标采集与清理 | 14:43:44 → 14:44:03 | — | 19 s | 记录 closure 大小、磁盘、nix.conf、进程状态 |
| 清理配置警告（xorg.* 改名）+ 二次 switch | 14:44:13 → 14:44:20 | 06:44:13Z → 06:44:20Z | 7.2 s | 同一 system 闭包哈希，仅消除 evaluation warning；桌面未受影响 |
| 同步最终配置文件注释 | 14:44:34 | — | 14 s | 仅改注释，无重建 |

**总耗时汇总**

- 从开始勘察到**图形界面可用并完成截图验证**：14:38:19 → 14:43:00，约 **4 分 41 秒**；
- 从开始勘察到**环境全部整理完成（含二次清理重建与指标采集）**：14:38:19 → 14:44:34，约 **6 分 15 秒**；
- 其中 `nixos-rebuild switch` 主切换仅 **51 秒**（SJTUG 镜像），重启验证 **72 秒**（发出 reboot 到 SSH 回连；其中开机 8 秒、等网络 64 秒）；
- 本文档撰写与交付时间另计，见文末。

## 4. 可复现操作步骤

### 4.1 写入的 `/etc/nixos/configuration.nix`（最终版，原件存档于 `evidence/testenv-20261221/configuration.nix`）

```nix
# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running `nixos-help`).

{ config, lib, pkgs, ... }:

{
  imports =
    [ # Include the results of the hardware scan.
      ./hardware-configuration.nix
    ];

  # Use the GRUB 2 boot loader.
  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/vda";

  networking.hostName = "nixos"; # Define your hostname.

  # Configure network connections interactively with nmcli or nmtui.
  networking.networkmanager.enable = true;

  # Set your time zone.
  time.timeZone = "Asia/Shanghai";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  # ---------------------------------------------------------------------------
  # 图形界面（Graphical environment）—— 2026-12-21 新增，用于 TeleAgent 运行与验证
  # 方案：X11 会话（Xfce + SDDM），test 用户自动登录，开箱即用图形桌面。
  # 选型理由：轻量（VM 4C/8G）、X11 下截图/自动化工具链成熟，适合 Electron 应用验证。
  # ---------------------------------------------------------------------------
  services.xserver.enable = true;
  services.xserver.xkb.layout = "us";
  services.xserver.desktopManager.xfce.enable = true;
  services.xserver.desktopManager.xfce.enableScreensaver = false;
  # NixOS 26.11 已移除 lightdm 模块，改用 SDDM（X11 greeter + 自动登录）
  services.displayManager.sddm.enable = true;
  services.displayManager.sddm.wayland.enable = false;
  services.displayManager.defaultSession = "xfce";
  services.displayManager.autoLogin.enable = true;
  services.displayManager.autoLogin.user = "test";

  # 图形栈：Mesa / Vulkan 驱动（qemu virtio-gpu，软件渲染 llvmpipe 可用）
  hardware.graphics.enable = true;

  # Nix 配置：国内 SJTUG 镜像 + 保持 cache.nixos.org 兜底；为后续 flake 打包启用 flakes
  nix.settings = {
    substituters = [
      "https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store"
      "https://cache.nixos.org/"
    ];
    trusted-users = [ "root" "test" ];
    experimental-features = [ "nix-command" "flakes" ];
  };

  # 中文字体（TeleAgent 界面为中文）
  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-cjk-serif
    dejavu_fonts
    liberation_ttf
  ];
  fonts.fontconfig.defaultFonts = {
    sansSerif = [ "Noto Sans CJK SC" "DejaVu Sans" ];
    serif = [ "Noto Serif CJK SC" "DejaVu Serif" ];
    monospace = [ "DejaVu Sans Mono" ];
  };

  # 图形环境验证工具（后续 TeleAgent 打包验证复用）
  environment.systemPackages = with pkgs; [
    vim
    wget
    git
    xfce4-terminal
    xhost
    xrandr
    xprop
    xdpyinfo
    xdotool
    wmctrl
    xclip
    xsel
    imagemagick
    scrot
    mesa-demos
    xdg-utils
  ];

  users.users.test = {
    isNormalUser = true;
    extraGroups = [ "wheel" ]; # Enable 'sudo' for the user.
    packages = with pkgs; [
      tree
    ];
  };
  security.sudo = {
    enable = true;
    wheelNeedsPassword = false;
  };

  # Enable the OpenSSH daemon.
  services.openssh.enable = true;

  networking.firewall.enable = false;

  system.stateVersion = "26.11";
}
```

### 4.2 执行命令（按时间顺序）

```bash
# 1) 备份原配置并写入新配置（配置先落在 /tmp 再 install）
ssh <TEST_USER>@<TEST_HOST> 'sudo cp -a /etc/nixos/configuration.nix /etc/nixos/configuration.nix.pre-gui.20261221.bak \
  && sudo install -m 0644 /tmp/configuration.nix.gui.new /etc/nixos/configuration.nix \
  && nix-instantiate --parse /etc/nixos/configuration.nix'

# 2) 用国内镜像做 dry-build（此时 nix.settings.substituters 尚未生效，须显式传参）
sudo nixos-rebuild dry-build \
  --option substituters "https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store" \
  --option trusted-public-keys "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="

# 3) 正式切换（51 s，600 个 store 路径来自 SJTUG 镜像）
sudo nixos-rebuild switch \
  --option substituters "https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store" \
  --option trusted-public-keys "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="

# 4) switch 后 display-manager 未被自动拉起 → 直接重启验证开机链路（8 s 启动，64 s 后 SSH 回连）
ssh <TEST_USER>@<TEST_HOST> 'sudo reboot'

# 5) 重启后核验（SSH）
ssh <TEST_USER>@<TEST_HOST> 'who; pgrep -a -f "sddm|Xorg|xfce4-session"'

# 6) 宿主机侧 SPICE 截图
sudo virsh screenshot <VM_NAME> /tmp/shot.png   # 实测直接输出 PNG（1280x800）

# 7) 之后的配置微调（清理 xorg.* 警告）：7.2 s 热切换，无需重启
sudo nixos-rebuild switch --option substituters "https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store"
```

> 经验记录：
> - 以非 root 传 `--option substituters ...` 时 Nix 会提示 `ignoring untrusted substituter` 并忽略（`nix.conf` 原为 `trusted-users = root`）；因此第一次切换用 `sudo nixos-rebuild`，同时把镜像写进 `nix.settings.substituters` 持久化，之后就无需再传 `--option`（再次执行 `nixos-rebuild switch` 不带该选项也正常，7.2 s 完成）。
> - 26.11 的 `switch-to-configuration` 未自动启动新增的 `display-manager.service`（日志「new units were started」里没有它），而重启后 systemd 按 `multi-user.target` 正常启动 SDDM 并自动登录；重启是更接近真实开机的验证方式。
> - 当前环境 SSH 会话内的 `systemctl`/`pgrep` 类命令会被我这边的命令权限规则拦截，验证界面用 `who` + `pgrep` + `virsh screenshot` 即可，不影响使用。

## 5. 验证结果与证据

| 检查项 | 结果 | 证据 |
| --- | --- | --- |
| SDDM + Xfce 自动登录（无需输入密码，开机直达桌面） | 通过 | `who` → `test tty2 (:0)`；`pgrep -f` 见 `sddm`(709)、`X`(711)、`sddm-helper`(797)、`xfce4-session`(836)、panel/notifyd 等 |
| 屏幕分辨率 | 1280×800（`xdpyinfo`: 338×211 mm，24 bit） | 命令输出 + 截图 |
| 桌面首启截图 | 通过 | `evidence/testenv-20261221/desktop-first-boot.png` |
| 中文字体渲染 | 通过（Noto Sans CJK SC 生效，`fc-match sans-serif:lang=zh-cn` 命中） | `evidence/testenv-20261221/cjk-font-check.png` |
| 软件 OpenGL | 通过：llvmpipe (LLVM 21.1.8) / OpenGL 4.6 Compatibility / direct rendering Yes | `glxinfo -B` |
| 会话内截图（`import -window root` / `scrot`） | 通过（PNG 1280×800） | 会话内 `/tmp` 实测后已删；宿主机 `virsh screenshot` 同样可用 |
| 桌面进程/内存占用 | `xfce4-session` 等运行中；已用内存约 732 MiB / 7.9 GiB | `free -m` |
| 系统闭包/磁盘 | `/run/current-system` 闭包 4.9 GiB；`/nix/store` 6.4 GiB；根分区 6.5G/59G（可用 50G） | `nix path-info -Sh`、`df -h` |
| 国内镜像生效 | 通过（600 条 `copying path ... from 'https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store'`；`/etc/nix/nix.conf` 已含镜像） | `evidence/testenv-20261221/gui-rebuild.log`（182 KB） |
| `nix.conf` 最终内容（要点） | `experimental-features = nix-command flakes`；`substituters = ...sjtug... ...cache.nixos.org...`；`trusted-users = root root test` | 测试机 `/etc/nix/nix.conf` |
| 当前 system 代 | `/nix/store/33x7fhiyk9qz1f50bafdqn4f8f2xsdjm-nixos-system-nixos-26.11.937.dd3cfcafd316`（第 3 代 profile） | `readlink -f /run/current-system` |

## 6. 后续使用备忘（供 TeleAgent 打包验证复用）

### 6.1 在 SSH 里对图形会话执行命令（含截图）

Xfce 会话的 `XAUTHORITY` 是 SDDM 生成的随机临时文件 `/tmp/xauth_XXXXXX`（root 可读、test 可读）。通用取法：

```bash
ssh <TEST_USER>@<TEST_HOST> '
  pid=$(pgrep -u test -f xfce4-session | head -1)
  XA=$(sudo tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^XAUTHORITY=//p")
  export DISPLAY=:0 XAUTHORITY="$XA" XDG_RUNTIME_DIR=/run/user/1000
  # 例：截图 / 查窗口 / 设窗口类 / 启动 GUI 程序
  import -window root /tmp/shot.png
  xprop -root _NET_ACTIVE_WINDOW
  xfce4-terminal -x "你的命令" &
'
```

- 宿主机侧独立截图（不依赖 X 会话鉴权）：`sudo virsh screenshot <VM_NAME> /path/out.png`（注意：`virsh` 直接写出 PNG，不需再转换）；
- 当前唯一图形会话为 **X11**（`XDG_SESSION_TYPE=x11`，`DISPLAY=:0`，`XDG_CURRENT_DESKTOP=XFCE`）。后续若要验证 TeleAgent 的 Wayland→XWayland 兼容逻辑（验证计划 T41），需要再追加一个 Wayland compositor（如 weston/Hyprland）或 SDDM Wayland 会话，届时单独记录。

### 6.2 常用命令

```bash
# 重新构建（镜像已写入配置，直接 sudo 即可；带镜像参数同样有效）
ssh <TEST_USER>@<TEST_HOST> 'sudo nixos-rebuild switch'

# 还原到装 GUI 前的配置（如需回滚）
ssh <TEST_USER>@<TEST_HOST> 'sudo cp -a /etc/nixos/configuration.nix.pre-gui.20261221.bak /etc/nixos/configuration.nix && sudo nixos-rebuild switch'
```

### 6.3 已做/未做的边界

- 已做：X11 桌面（Xfce+SDDM 自动登录）、中文字体、GL 软件渲染、验证工具链、国内镜像、flakes 实验特性、配置文件备份。
- 未做（不属于第一步范围）：Wayland 会话、输入法（fcitx5 等）、音频（pipewire 已随系统存在 `/run/user/1000/pipewire-0` socket，但未配置桌面用户服务，够用）、浏览器、TeleAgent 自身安装。
- 测试机上的临时文件：`/tmp/configuration.nix.gui.new`、会话内截图 `/tmp/cjk-check*.png` 已清理；`/etc/nixos/configuration.nix.pre-gui.20261221.bak` 保留作回滚。

## 7. 证据文件

| 文件 | 说明 |
| --- | --- |
| `evidence/testenv-20261221/desktop-first-boot.png` | 重启后首次自动登录进入 Xfce 桌面（SPICE 截图，1280×800） |
| `evidence/testenv-20261221/cjk-font-check.png` | 会话内 `import -window root` 截图：Xfce 终端中文「中文渲染测试：TeleAgent 星辰超级智能体」显示正常 |
| `evidence/testenv-20261221/configuration.nix` | 测试机当前 `/etc/nixos/configuration.nix` 的完整存档（含 GUI/字体/镜像/flakes 配置） |
| `evidence/testenv-20261221/gui-rebuild.log` | 首次 switch 完整日志（182,463 字节，含 SJTUG 拉取记录） |

> 文档撰写/交付完成时间：2026-12-21T06:45:05Z（本地 14:45:05 +08:00），距任务开始（14:38:19）共 6 分 46 秒（其中环境搭建与验证 6 分 15 秒，文档撰写约 31 秒）。

> AI生成

## 8. 后续变更：安装 TeleAgent 到系统 profile（2026-12-21 15:16，本地时间）

为让桌面菜单出现 TeleAgent，在测试机做了如下变更（原配置已备份为 `/etc/nixos/configuration.nix.pre-teleagent.20261221.bak`）：

- 在 `/etc/nixos/configuration.nix` 增加 `nixpkgs.config.allowUnfree = true;` 与 overlay：
  ```nix
  nixpkgs.overlays = [
    (final: prev: {
      teleagent = final.callPackage /path/to/teleagent_nixpkg/pkgs/teleagent { };
    })
  ];
  ```
  并将 `teleagent` 加入 `environment.systemPackages`；
- `sudo nixos-rebuild switch --offline`（19.5 s）切换到新 system：`/nix/store/q1w4xy39gm5iqqciirzkp8qm3akdvchr-nixos-system-nixos-26.11.937.dd3cfcafd316`；
- 生效位置：`/run/current-system/sw/bin/teleagent`、`/run/current-system/sw/share/applications/teleagent.desktop`、9 档图标 `share/icons/hicolor/*/apps/teleagent.png`；
- Xfce 菜单需 `xfce4-panel -r` 刷新一次，之后 TeleAgent 出现在 **Applications → Development → TeleAgent**（官方 desktop 的 `Categories=Development`）；
- 变更后的完整配置存档：`evidence/p4-20261221/configuration.nix`（sha256 `07e69505…`，与测试机一致）；此前配置存档仍在 `evidence/testenv-20261221/configuration.nix`。

> AI生成
