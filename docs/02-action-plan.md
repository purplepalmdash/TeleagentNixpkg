# 行动文件：分阶段操作清单

> 执行状态（2026-12-21 更新）：**Phase 1–5 全部完成**（门禁 G1/G2、复现性/离线重建/`nix flake check`、系统安装与运行验证、应用内对话与工具调用、升级脚本/模块/验收报告均已交付；详见 `docs/05-progress-log.md`）。执行记录与实测结果见 `docs/05-progress-log.md`。以下清单保留原始步骤与门禁定义，未逐项勾选。

> 约定：每条行动都有「动作 / 命令草案 / 检查点（门禁） / 失败回退」。
> 状态图例：`[ ]` 未开始　`[~]` 进行中　`[x]` 已完成　`[-]` 不做/跳过。
> 执行原则：先冻结基线（deb 哈希、文件清单），每阶段完成后留证据；不修改原 deb；不在本机安装 nix。

## 基线冻结（执行前必须做）

- [ ] B1 记录 deb 哈希与大小，写入版本文件（草案阶段已实测，执行时复核）：
  ```bash
  sha256sum TeleAgent-3.2.0-amd64.deb
  # 实测：af9465435276e6f1a69f8781c504e66ef9ef1a880d5399606298f10199b5ac74，394738632 字节
  ```
- [ ] B2 导出解包后的文件清单基线（路径 + 权限）：
  ```bash
  dpkg-deb -c TeleAgent-3.2.0-amd64.deb | awk '{print $1, $6}' > tests/baseline-3.2.0.filelist
  dpkg-deb -c TeleAgent-3.2.0-amd64.deb | wc -l   # 基线 5368 行
  ```

---

## Phase 1：仓库骨架与首版推导（P1）

- [ ] 1.1 建立目标目录：
  ```
  flake.nix
  pkgs/teleagent/default.nix
  pkgs/teleagent/launcher.sh
  pkgs/teleagent/teleagent.desktop
  scripts/update.sh
  tests/static-check.sh
  tests/baseline-3.2.0.filelist
  docs/
  ```
- [ ] 1.2 决定 nixpkgs 锁定：读取 74/130 当前 `nixos-version` 与 `nixpkgs` rev，写入 `flake.lock`（需先确认测试机型号与版本）。
- [ ] 1.3 写 `fetchurl`：锁定 URL、`hash`（用 `nix store prefetch-file --json` 或 `nix-prefetch-url --type sha256` 获取 SRI/hex）。
- [ ] 1.4 `unpackPhase`：用 `dpkg-deb -x` 解包（`nativeBuildInputs = [ dpkg ]`），或纯 `ar x && tar -xf` 备选；断言 `opt/TeleAgent/teleagent` 与 `app.asar` 存在。
- [ ] 1.5 `installPhase`：
  - `cp -a opt/TeleAgent ${out}/lib/teleagent`（保持权限/软链）；
  - 安装图标：`usr/share/icons/hicolor/*/apps/teleagent.png` → `$out/share/icons/hicolor/...`（或用 `hicolor-icon-theme` hook）；
  - 生成 desktop：照抄原字段，仅把 `Exec` 改为 `$out/bin/teleagent %U`；
  - 生成 `$out/bin/teleagent` 包装脚本（见 Phase 2）；
  - 创建 `$out/bin/teleagent-updater`?（不需要，见 5.2）。
- [ ] 1.6 首版 `nix build .#teleagent`（允许此时 ELF 未修补，仅检查目录/文件数）：
  **门禁 G1**：`$out/lib/teleagent` 内文件数量与基线 `filelist` 中 `opt/TeleAgent/` 条目数一致（5368 行中 `opt/` 部分），md5 与 `md5sums`（对照解包后的实际文件）一致（未修补 ELF 前，用 `diff <(cd ... && md5sum)` 比对，剔除将被 patchelf 的 24 个 ELF 与 11 个软链）。
  **失败回退**：若 cp 后权限/软链异常，改用 `install -d` + `cp -a`；若 `dpkg-deb` 在 build 沙箱不可用，改 `ar`+`tar`。

---

## Phase 2：ELF 修补与包装脚本（P2）

- [ ] 2.1 依赖集（`runtimeDependencies`，按实测 NEEDED 补齐，初始清单）：
  - GTK/图形：`gtk3`、`gdk-pixbuf`、`cairo`、`pango`、`at-spi2-atk`、`at-spi2-core`、`libnotify`、`libappindicator-gtk3`、`libdrm`、`libgbm`、`libxkbcommon`、`libGL`/`libGLX_indirect`（按报错再调）
  - X11：`xorg.libX11`、`libxcb`、`libXcomposite`、`libXdamage`、`libXext`、`libXfixes`、`libXrandr`、`libXtst`、`libXt`、`xorg.libXcursor`、`xorg.libXi`、`xorg.libxshmfence`
  - 其他：`nspr`、`nss`、`libsecret`、`cups`、`dbus`、`expat`、`alsa-lib`、`udev`（libudev）、`util-linux`（libuuid）、`libXScrnSaver`（libXss）、`libatspi`、`libglvnd`、`krb5`、`libpng`、`zlib`
- [ ] 2.2 `autoPatchelfHook` 配置：
  - `autoPatchelfIgnoreMissingDeps = false`（首轮先 `true` 记录缺失再收紧）；
  - 若白名单控制生效：仅对 `lib/teleagent/teleagent`、`chrome-sandbox`、`chrome_crashpad_handler`、`resources/node/bin/node`、`resources/python/bin/python3.12`、`resources/python/lib/**/*.so`、`resources/app.asar.unpacked/node_modules/uiohook-napi/prebuilds/linux-x64/uiohook-napi.node` 执行；**不处理** `resources/ripgrep/linux-x64/rg`（静态）、`libEGL.so`/`libGLESv2.so`/`libvulkan.so.1`/`libvk_swiftshader.so`/`libffmpeg.so`（保留随包、靠 `$ORIGIN` 解析）。
  - 若 autoPatchelf 误伤随包库：改用 `dontAutoPatchelf = true` + `patchelf --set-interpreter ... --set-rpath ...` 手工循环（脚本内白名单）。
- [ ] 2.3 核对 ELF 产物：全部目标 ELF 解释器为 `/nix/store/.../ld-linux-x86-64.so.2`，RPATH/RUNPATH 为 store 库路径（`teleagent` 需保留 `$ORIGIN` 优先）。
- [ ] 2.4 包装脚本 `pkgs/teleagent/launcher.sh`（按 `01-project-plan.md` 第 3 节 5 条职责实现）：
  - 移植 postinst 的 `TELEAGENT_LAUNCHER_USED`、`TELEAGENT_OZONE_REASON`、Wayland→x11、`GTK_IM_MODULE` 推导；
  - 沙箱决策：探测 `/proc/sys/kernel/unprivileged_userns_clone` 或 `unshare -Ur true`，不可用则加 `--no-sandbox` 并 stderr 提示；`TELEAGENT_NO_SANDBOX=1` 强制无沙箱；`TELEAGENT_FORCE_SANDBOX=1` 强制不加参数用于定位；
  - `export SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-certificates.crt`（未设时）；
  - `exec` 真二进制。
- [ ] 2.5 通过 `writeShellApplication` 或 `substituteAll` 嵌入 store 路径，安装到 `$out/bin/teleagent`。
- [ ] 2.6 重新构建并做静态检查（`tests/static-check.sh`）：
  **门禁 G2**：`static-check.sh` 全绿——① 目标 ELF 无 `/lib64/ld-linux` 残留；② 每个目标 ELF `readelf -d` 的 NEEDED 均能在 store 解析或为随包 soname（`libffmpeg.so` 等）；③ 不存在 `not found`；④ `app.asar` 的 md5 与 deb 内一致（未改动）；⑤ desktop 文件字段齐全且 `Exec` 指向 `$out/bin/teleagent`。
  **失败回退**：缺符号/缺库 → 按报错补 `runtimeDependencies`；若某库只能在 FHS 下工作 → 转方案 C（`buildFHSEnv`）并在文档记录原因。

---

## Phase 3：静态与构建验证（P3）

- [ ] 3.1 `tests/static-check.sh` 固化（输入 `$out`，输出 PASS/FAIL 表与退出码）。
- [ ] 3.2 `nix flake check`、`nix build .#teleagent --no-link` 双次独立构建（不同临时 store 前缀或清构建缓存 `rm -rf ~/.cache/nix`），比对 `nix path-info` 输出哈希：
  **门禁 G3**：两次哈希一致；在断网/`--offline` 模式下仅凭 flake.lock + 已缓存输入也能完成（或说明首次需要联网取 deb 依赖）。
- [ ] 3.3 体积记录：`nix path-info -Sh` 记录 store 闭包大小与包本身大小（预期 1.2 GB+）。

---

## Phase 4：NixOS 运行态验证（P4）

> 前置：经你确认测试机（74 / 130 / 本机 libvirt 新 VM）与授权；测试前保证 SSH/SPICE 清理仅限本次会话使用的窗口。

- [ ] 4.1 在测试机以临时 profile 安装（不改系统配置）：
  ```bash
  nix --extra-experimental-features 'nix-command flakes' profile install .#teleagent
  ```
  或通过 overlay 写入测试配置后 `nixos-rebuild test`/`boot`（按测试机条件选择）。
- [ ] 4.2 启动冒烟（先 X11，后 Wayland）：`teleagent` 命令与 desktop 两入口；收集 stdout/stderr 到日志；观察窗口（SPICE 截图）。
- [ ] 4.3 逐项走查验证文件 `03-verification-plan.md` 的 T 系列用例：核心 UI、登录/对话、Python 工具、Node/终端、ripgrep、文件读写、deeplink、图标/菜单、只读写入、自动更新行为、退出清理。
- [ ] 4.4 失败项归类：打包问题（回 Phase 2 修）、应用上游问题（记录对照 deb 基线）、NixOS 平台差异（给缓解方案或记为已知限制）。
- [ ] 4.5 清理测试安装：
  ```bash
  nix profile remove teleagent   # 或恢复测试配置
  ```
  确认 `~/.config/TeleAgent` 等用户数据未被包管理器触碰。
  **门禁 G4**：P0 用例全过；P1 用例通过率 ≥90% 且有失败结论记录；无进程残留。

---

## Phase 5：打磨与交付（P5）

- [ ] 5.1 `scripts/update.sh <version>`：下载新 deb → `nix store prefetch-file --json` 取哈希 → 更新 `pkgs/teleagent/version.nix`（version、hash、大小）→ 重新 `nix build` → 触发 P3 静态检查。
- [ ] 5.2 自动更新处置：根据 Phase 4 观测（R3）落地一种方案——应用配置关闭 / 包装环境变量屏蔽 / 文档写明已知限制；在 `README.md` 记录。
- [ ] 5.3 可选：`modules/nixos/teleagent.nix` 与 `home-manager` 模块：
  ```nix
  programs.teleagent.enable = true;   # 安装包 + desktop + 图标 + 协议注册
  ```
  用 `lib.hm` / `mkIf` 最小实现，验证 `nixos-rebuild test` 后 desktop/协议生效。
- [ ] 5.4 生成验收报告（按你偏好，可输出 PDF/HTML）：含环境、版本哈希、测试矩阵结果、截图、已知限制、升级说明。
- [ ] 5.5 最终检查：`git` 忽略 `.temp/`；不把 1.2G 解包产物与 deb 本体提交到版本库（deb 可放 `artifacts/` 或由 fetchurl 拉取，按你要求定）。

---

## 暂停点 / 需要你确认的事项

| 编号 | 事项 | 默认建议 |
| --- | --- | --- |
| Q1 | 采用方案 A（原位重打包）还是直接上方案 C（FHS 兜底） | 方案 A，C 留作后备 |
| Q2 | 用哪台 NixOS 机器做验证（74 / 130 / 新建 libvirt VM） | 新建专用测试 VM，避免扰动 74/130 |
| Q3 | 是否要 NixOS 模块 / Home-Manager 模块，还是只交付 flake 包 | 先 flake 包，模块作为 P5 可选 |
| Q4 | 是否接受「自更新在 NixOS 上不可用，用 `update.sh` 升级」 | 接受，并在 UI 说明里提示 |
| Q5 | 报告交付格式（Markdown / HTML / PDF） | 按你偏好 PDF |

> AI生成
