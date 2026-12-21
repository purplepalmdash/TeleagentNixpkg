# 项目文件：目标仓库结构、文件职责与设计草案

> 状态：设计稿；本文件描述**计划创建**的工程文件，当前工作目录只有文档与原始 deb。
> 所有 Nix/脚本片段均为草案，未落盘、未构建、未验证。

## 1. 计划仓库目录树

```
teleagent_nixpkg/
├── README.md                         # 已有：项目入口与文档索引
├── docs/
│   ├── 01-project-plan.md            # 已有：项目计划
│   ├── 02-action-plan.md             # 已有：行动清单
│   ├── 03-verification-plan.md       # 已有：验证用例
│   └── 04-project-files.md           # 本文：工程文件与设计草案
├── flake.nix                         # 计划：输出 packages/default/overlay/(可选)nixosModules
├── flake.lock                        # 计划：锁定 nixpkgs rev（跟随测试机版本）
├── pkgs/
│   └── teleagent/
│       ├── default.nix               # 计划：主推导（解包、安装、ELF 修补、desktop、图标）
│       ├── launcher.sh               # 计划：包装脚本模板（postinst 逻辑移植）
│       ├── teleagent.desktop         # 计划：desktop 模板（Exec 占位）
│       └── deps.nix                  # 计划（可选）：runtimeDependencies 清单，便于审阅
├── modules/                          # 计划（P5 可选）
│   ├── nixos/teleagent.nix
│   └── home-manager/teleagent.nix
├── scripts/
│   └── update.sh                     # 计划：版本升级脚本
├── tests/
│   ├── baseline-3.2.0.filelist       # 计划：deb 文件清单基线（5368 行）
│   ├── static-check.sh               # 计划：L2 自动检查
│   ├── compare-baseline.sh           # 计划：T23 清单比对
│   ├── repro-build.sh                # 计划：T11 双构建比对
│   ├── collect-evidence.sh           # 计划：测试机取证
│   └── vm-runtime-test.sh            # 计划（可选）：nixosTest 冒烟
├── artifacts/
│   └── TeleAgent-3.2.0-amd64.deb     # 现状：已在根目录；决定是否移入（默认保留原位并 .gitignore）
└── evidence/                         # 计划：测试日志/截图（按时间戳子目录）
```

> `.temp/` 只放一次性解包/试验产物，不进版本库。

## 2. 各文件职责

| 文件 | 职责 | 关键约定 |
| --- | --- | --- |
| `flake.nix` | 暴露 `packages.x86_64-linux.teleagent`（`default` 别名）、`overlays.default`、可选 `nixosModules.teleagent` | 仅 `x86_64-linux`；`allowUnfree` 由使用方自行声明或 overlay 内处理 |
| `pkgs/teleagent/default.nix` | 主推导：`fetchurl` → 解包 → 安装 → patchelf → desktop/图标 → 包装脚本 | `src.hash` 必须锁定；不写 `--version` 等假设；`meta.mainProgram = "teleagent"`；`meta.license = lib.licenses.unfree` |
| `pkgs/teleagent/launcher.sh` | 入口包装：设 `TELEAGENT_*` 环境变量、Wayland x11 兼容、GTK_IM_MODULE、SSL_CERT_FILE、沙箱决策、`exec` | 用 `substituteAll` 注入 `teleagentBin` / `cacertPath`；不依赖 `bash` 之外的工具；行为逐条对应 deb postinst |
| `pkgs/teleagent/teleagent.desktop` | 桌面入口模板 | 保留原 `Name/Icon/StartupWMClass/MimeType/Categories/Comment`；`Exec=@out@/bin/teleagent %U`（构建期替换） |
| `pkgs/teleagent/deps.nix` | 记录并审阅 ELF 依赖→nixpkgs 属性映射 | 每个条目注释来源二进制，便于排错 |
| `scripts/update.sh` | 下载新 deb→取 hash→改写 `version` 文件→构建→调检查 | 失败时保留旧版本文件；不自动覆盖已测试版本 |
| `tests/*.sh` | 见验证文件第 4 节 | 非零退出即失败；输出 PASS/FAIL 行 |
| `modules/nixos/teleagent.nix` | 一开关安装包并确保 desktop/mime 数据库可用 | 可选；默认不创建 `/opt/TeleAgent` 软链 |
| `evidence/` | 测试记录与截图 | 文件名带用例 ID 与时间戳 |

## 3. 核心设计草案

### 3.1 `flake.nix`（草案）

```nix
{
  description = "TeleAgent 3.2.0 desktop package for NixOS (private, unfree)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11"; # TODO: 与测试机当前 rev 对齐后锁定

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      teleagent = pkgs.callPackage ./pkgs/teleagent { };
    in {
      packages.${system} = {
        inherit teleagent;
        default = teleagent;
      };
      overlays.default = final: prev: {
        teleagent = final.callPackage ./pkgs/teleagent { };
      };
      # nixosModules.teleagent = import ./modules/nixos/teleagent.nix;
    };
}
```

### 3.2 `pkgs/teleagent/default.nix`（草案，P1 首版）

```nix
{ lib, stdenv, fetchurl, dpkg, autoPatchelfHook, makeWrapper
, gtk3, glib, gobject-introspection, at-spi2-atk, at-spi2-core, cairo, pango
, gdk-pixbuf, libnotify, libappindicator-gtk3, libsecret, libdrm, libgbm
, libxkbcommon, alsa-lib, cups, dbus, expat, nspr, nss, libuuid, libXScrnSaver
, krb5, libpng, zlib, libGL, libglvnd
, xorg, libudev, cacert, hicolor-icon-theme, ...
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "teleagent";
  version = "3.2.0";

  src = fetchurl {
    url = "https://cdn01.teleai.com.cn/packages/3.2.0/TeleAgent-${finalAttrs.version}-amd64.deb";
    hash = "sha256-REPLACE_ME";   # TODO: nix store prefetch-file --json 获取
  };

  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper ];
  buildInputs = [
    gtk3 glib at-spi2-atk at-spi2-core cairo pango gdk-pixbuf libnotify
    libappindicator-gtk3 libsecret libdrm libgbm libxkbcommon alsa-lib cups
    dbus expat nspr nss libuuid libXScrnSaver krb5 libpng zlib libGL libglvnd
    libudev xorg.libX11 xorg.libXcomposite xorg.libXdamage xorg.libXext
    xorg.libXfixes xorg.libXrandr xorg.libXtst xorg.libXt xorg.libxcb
    xorg.libXcursor xorg.libXi xorg.libxshmfence
  ];

  # 不处理随包 GL/Vulkan/ffmpeg 与静态 rg —— 保留原栈
  dontPatchELF = true;

  unpackPhase = ''
    runHook preUnpack
    mkdir source && cd source
    dpkg-deb -x "$src" .
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/teleagent $out/bin $out/share/applications
    cp -a opt/TeleAgent/. $out/lib/teleagent/

    # --- patchelf 白名单（草案）---
    patchelf --set-interpreter "$(patchelf --print-interpreter ${stdenv.cc.bintools}/...)" # TODO: 用 autoPatchelf 或统一工具
    # 实际实现：对白名单 ELF 调 autoPatchelf 或在脚本里逐个处理

    # 图标
    for p in usr/share/icons/hicolor/*/apps/teleagent.png; do
      size=$(basename "$(dirname "$(dirname "$p")")")
      install -Dm644 "$p" "$out/share/icons/hicolor/$size/apps/teleagent.png"
    done

    # desktop（替换 Exec）
    install -Dm644 ${./teleagent.desktop} $out/share/applications/teleagent.desktop  # 需 substituteAll 注入 $out

    # 包装脚本
    substituteAll ${./launcher.sh} $out/bin/teleagent
    chmod +x $out/bin/teleagent

    runHook postInstall
  '';

  # autoPatchelfHook 与白名单的最终组合方式见行动文件 2.2（二选一：白名单目录 / 手工循环）

  meta = {
    description = "TeleAgent 星辰超级智能体桌面版";
    homepage = "https://teleai.com.cn";
    license = lib.licenses.unfree;    # License: unknown（商业闭源）
    platforms = [ "x86_64-linux" ];
    mainProgram = "teleagent";
  };
})
```

> 注：草案中的 `dontPatchELF`、解释器路径、autoPatchelf 白名单写法在 P2 会按实测定型，不必照抄；核心约束是「asar/资源不动、随包 GL 栈不动、仅白名单 ELF 被修」。

### 3.3 `pkgs/teleagent/launcher.sh`（草案）

```sh
#!/bin/sh
# 由 Nix 包装器替代 deb postinst 生成的 teleagent-launcher
export TELEAGENT_LAUNCHER_USED=1
export TELEAGENT_OZONE_REASON=default

explicit_ozone=0
for a in "$@"; do
  case "$a" in
    --) break ;;
    --ozone-platform|--ozone-platform=*) explicit_ozone=1; break ;;
  esac
done
session_type=$(printf '%s' "${XDG_SESSION_TYPE:-}" | tr '[:upper:]' '[:lower:]')
if [ "$explicit_ozone" = 1 ]; then
  export TELEAGENT_OZONE_REASON=explicit
elif [ "${TELEAGENT_KEEP_WAYLAND:-}" = 1 ]; then
  export TELEAGENT_OZONE_REASON=keep-wayland
elif [ -z "${DISPLAY:-}" ]; then
  export TELEAGENT_OZONE_REASON=no-x11-display
elif [ "$session_type" = wayland ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
  set -- --ozone-platform=x11 "$@"
  export TELEAGENT_OZONE_REASON=wayland-x11-compat
fi

if [ -z "${GTK_IM_MODULE:-}" ]; then
  case "${XMODIFIERS:-}" in
    *@im=fcitx*) export GTK_IM_MODULE=fcitx ;;
    *@im=ibus*)  export GTK_IM_MODULE=ibus ;;
    *) case "${QT_IM_MODULE:-}" in
         fcitx*) export GTK_IM_MODULE=fcitx ;;
         ibus)   export GTK_IM_MODULE=ibus ;;
       esac ;;
  esac
fi

: "${SSL_CERT_FILE:=@cacertPath@/etc/ssl/certs/ca-certificates.crt}"
export SSL_CERT_FILE

# 沙箱：userns 可用则走命名空间沙箱；否则回退 no-sandbox
sandbox_args=""
if [ "${TELEAGENT_NO_SANDBOX:-}" = 1 ]; then
  sandbox_args="--no-sandbox"
elif [ "${TELEAGENT_FORCE_SANDBOX:-}" != 1 ]; then
  if [ -r /proc/sys/kernel/unprivileged_userns_clone ] && \
     [ "$(cat /proc/sys/kernel/unprivileged_userns_clone)" = 0 ]; then
    sandbox_args="--no-sandbox"
    echo "TeleAgent: 内核禁用非特权 user namespace，已加 --no-sandbox" >&2
  fi
fi

exec "@teleagentBin@" $sandbox_args "$@"
```

### 3.4 `scripts/update.sh`（草案）

```sh
#!/usr/bin/env bash
set -euo pipefail
version="$1"
url="https://cdn01.teleai.com.cn/packages/${version}/TeleAgent-${version}-amd64.deb"
tmp=$(mktemp -d)
curl -fL "$url" -o "$tmp/teleagent.deb"
hash=$(nix store prefetch-file --json --name "TeleAgent-${version}-amd64.deb" "$url" | jq -r .hash)
# TODO: 更新 pkgs/teleagent/version.nix（version/hash/size）
nix build .#teleagent --no-link
tests/static-check.sh "$(nix path-info .#teleagent)"
```

### 3.5 `tests/static-check.sh`（检查项草案）

1. `interp_ok`：目标 ELF 列表内每个文件的 `readelf -l` interpreter 为 `/nix/store/.../lib/ld-linux-x86-64.so.2`（静态 `rg` 除外）；
2. `needed_ok`：`patchelf --print-needed` 中非随包 soname 均能在 RPATH 或 store 库映射中找到（用 `ldd --not-found` 或 Nix 的 `patchelf` + `nix-store` 解析）；
3. `rpath_ok`：`teleagent` 含 `$ORIGIN`；各 ELF 无 `/opt/`、`/usr/`、`/tools/deps`；
4. `asar_hash_ok`：`sha256sum $out/lib/teleagent/resources/app.asar` 等于 deb 内解包值（基线常量）；
5. `desktop_ok`：字段逐项断言；
6. `icons_ok`：8 个尺寸存在；
7. `launcher_ok`：`$out/bin/teleagent` 可执行且 `grep -q '^#!'`。

## 4. deb 内容 → Nix 输出映射

| deb 内路径 | Nix 输出路径 | 处理方式 |
| --- | --- | --- |
| `/opt/TeleAgent/**`（5368 项主体） | `$out/lib/teleagent/**` | `cp -a` 原样；仅白名单 ELF 被 patchelf |
| `/opt/TeleAgent/teleagent` | `$out/lib/teleagent/teleagent` | patchelf 解释器/RPATH |
| `/opt/TeleAgent/resources/app.asar` | `$out/lib/teleagent/resources/app.asar` | 不动（哈希校验） |
| `/opt/TeleAgent/chrome-sandbox` | 同树 | patchelf；不设 setuid，运行时由包装脚本决策 |
| `/opt/TeleAgent/libgbm-compat`（postinst 运行时生成） | 不创建 | x86_64 不适用（arm64 Mali 分支） |
| `/opt/TeleAgent/teleagent-launcher`（postinst 生成） | `$out/bin/teleagent` | 由 `launcher.sh` 替代 |
| `/usr/bin/teleagent`（update-alternatives 软链） | `$out/bin/teleagent` | 通过 profile / 模块加入 PATH |
| `/usr/share/applications/teleagent.desktop`（postinst 改写 Exec） | `$out/share/applications/teleagent.desktop` | 模板 + `Exec=$out/bin/teleagent %U` |
| `/usr/share/icons/hicolor/<size>/apps/teleagent.png` | `$out/share/icons/hicolor/<size>/apps/teleagent.png` | 原样安装 |
| `/usr/share/doc/teleagent/*` | 不安装或放 `$out/share/doc/teleagent` | 可选（changelog 体积小，保留亦可） |
| `/etc/apparmor.d/teleagent`（postinst 安装） | 不安装 | profile 写死 `/opt/TeleAgent/teleagent`，NixOS 不适用 |
| postinst 里的 UOS/麒麟桌面快捷方式 | 不移植 | 目标平台为 NixOS |
| electron-updater（`app-update.yml`） | 随包保留文件 | 运行时不可用；升级走 `update.sh`（见 R3） |
| `/usr/share/mime` 数据库更新 | NixOS 自动处理 | 不手工调用 `update-mime-database` |

## 5. 命名与版本约定

- 包名 `teleagent`（与 deb 一致），flake 输出 `teleagent` / `default`；
- 版本文件建议单独放 `pkgs/teleagent/version.nix`（`version`、`hash`、`size`），便于 `update.sh` 定点替换；
- 证据目录 `evidence/YYYYMMDD-HHMM/`；
- 构建产物与 deb 本体不纳入 git（`.gitignore` 含 `result*`、`.temp/`、`evidence/`、`*.deb`）；
- 源码获取只用官方 CDN URL + 锁定 hash，不镜像、不改写 URL。

> AI生成
