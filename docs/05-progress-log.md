# 进度记录：Phase 1–4 执行（2026-12-21）

> 状态：**Phase 1–5 全部完成**：可复现 Nix Flake 包、系统安装、运行验证、升级脚本、可选模块与 14 页 PDF 验收报告均已交付；核心用例全部通过，仅余可选后续（Wayland T41、未来版本自更新、HM 实机验证）。
> 测试机：`<TEST_USER>@<TEST_HOST>`（NixOS 26.11.937.dd3cfcafd316，图形桌面已就绪，见 `test_environment.md`）
> 测试机仓库路径：`<REPO_DIR>`（与本机仓库文件逐字节一致，已校验 sha256）

## 1. 时间线

| UTC | 本地（+08:00） | 事件 | 耗时 |
| --- | --- | --- | --- |
| 06:46:32 | 14:46:32 | P1 开始：勘察测试机 nixpkgs 渠道（rev `dd3cfcafd3168dacca0c76edcb40f60247041ade`）、CDN 测速（39 MB/s）、GitHub 慢（codeload 132 KB/s） | — |
| 06:51:24 → 06:51:59 | 14:51:24 → 14:51:59 | P1 首次 `nix build` 成功（耗时 35.3 s；下载 deb + 依赖 + 拷贝 1.2 GB） | 35 s |
| 06:51:38 → 06:52:58 | — | 修复 Nixpkgs 26.11 `substituteAll` 移除（改用 `replaceVars`→再改 `substituteInPlace`）；修复占位符 `@out@` 误指中间 derivation 路径 | ~80 s |
| 06:53:46 → 06:54:48 | — | 发现 stdenv fixup 改动 payload（strip / patchShebangs / patchELF）→ 设 `dontStrip`/`dontPatchShebangs`/`dontPatchELF`；两轮重建 | ~62 s |
| ~06:54:58 | ~14:54:58 | **门禁 G1 通过**（compare-baseline：5330 项、4523 md5、11 软链全一致） | P1 总计约 8.5 分钟 |
| 06:56:49 → 06:57:43 | — | P2 首次带 autoPatchelf 构建：缺 `libcrypt.so.1` → 换 `libxcrypt-legacy` 后构建成功（24.2 s） | ~54 s |
| 06:58:35 → 06:59:03 | — | 清除 libtcl9.0.so / libtcl9tk9.0.so 残留 RPATH `/tools/deps/lib` | 28 s |
| 07:00:09 → 07:00:41 | — | 修正 CA 证书路径 `ca-bundle.crt`（nss-cacert 实际布局）+ 静态检查脚本解析 OUT；**静态检查全部 PASS** | 32 s |
| 07:03:53 → 07:04:20 | — | 把 `libGL` 加入 `runtimeDependencies`（尝试修 ANGLE 的 `dlopen libGL.so.1`）；重建 + 静态检查 PASS | 27 s |
| 07:04:23 → 07:05:00 | — | 图形界面冒烟：登录窗口出现、截图；关闭后进程清零 | ~40 s |
| 07:06:13 | 15:06:13 | 文件同步回本机、证据归档 | — |

**总耗时**：P1 约 8.5 分钟 + P2 约 9 分钟（含 5 轮重建与冒烟）≈ **17.5 分钟**（06:46:32 → 07:05:00 约 18.5 分钟）。

## 2. 新增/修改的工程文件（本机与测试机一致）

| 文件 | 说明 |
| --- | --- |
| `flake.nix` | 锁定 `github:NixOS/nixpkgs/dd3cfcafd3168dacca0c76edcb40f60247041ade`；输出 `packages.x86_64-linux.teleagent`（`default` 别名）与 `overlays.default`；flake 内 `allowUnfree = true` |
| `flake.lock` | github 类型锁定 rev + narHash `sha256-T8KUB70oTLD9fjeCP0yS2gNVD4FiVTParnFUtZy42oI=`（2026-12-23 GitHub Actions 首次构建时发现早期误用渠道源树哈希 `49tG…` 导致 NAR mismatch，已修正）；测试机曾用渠道源树预置 store 路径离线求值（3.3.0 验证） |
| `pkgs/teleagent/default.nix` | `fetchurl`（hash `sha256-r5RlQ1J25vGmn4eBxQTmbvnvGogNU5lgYpjxAZm1rHQ=`）→ `dpkg-deb -x` → 拷贝到 `$out/lib/teleagent` → 9 档图标 → desktop（Exec 指向包装器）→ 包装脚本 → postFixup 白名单 autoPatchelf → 移除 tcl 陈旧 RPATH |
| `pkgs/teleagent/launcher.sh` | 移植 deb postinst launcher：Wayland→`--ozone-platform=x11`、`GTK_IM_MODULE` 推导、`SSL_CERT_FILE`（`ca-bundle.crt`）、userns 不可用回退 `--no-sandbox` |
| `pkgs/teleagent/teleagent.desktop` | 桌面入口模板（`Exec=@out@/bin/teleagent %U` 等字段照抄原包） |
| `tests/baseline-3.2.0.filelist` | deb 的 `opt/TeleAgent` 清单基线：5330 项（796 目录 / 4523 文件 / 11 软链），含 md5 |
| `tests/compare-baseline.sh` | 逐项比对类型/路径/可执行位/软链目标/md5（G1 与 T23 用） |
| `tests/static-check.sh` | 静态检查（T20–T26、T01、T23）：解释器、RPATH、NEEDED 可解析、asar 哈希、desktop、图标、包装器、基线 md5 白名单 |

## 3. 关键实现决策与踩坑（已修复）

1. **不替换 Electron 运行时**：沿用包内 `teleagent`（Electron 43.1.0），`app.asar` 零改动（sha256 与 deb 一致）。
2. **`substituteAll` 已在 Nixpkgs 26.11 移除**：先改 `replaceVars`，但 `placeholder "out"` 在 `replaceVars` 子 derivation 里被解析成中间产物路径（desktop 指向 `...-teleagent.desktop/bin/teleagent`）→ 改为 `install` 后 `substituteInPlace --replace-fail "@out@" "$out"`，正确指向最终输出。
3. **stdenv fixup 会自动改动 payload**：首次 G1 比对发现 strip 改了全部 ELF、`patchShebangs` 改了 123 个脚本、`patchELF` 改了 4 个带 RPATH 的 ELF（主程序、python3.12、libtcl9.0.so、libtcl9tk9.0.so）。设置 `dontStrip = true; dontPatchShebangs = true; dontPatchELF = true;` 后 G1 全量一致；ELF 只由白名单 autoPatchelf 定点修改。
4. **Nix store 权限归一化**：store 内目录 0555、文件 0444/0555，比对脚本忽略写位、只比对类型/路径/可执行位。
5. **autoPatchelf 白名单**：`dontAutoPatchelf = true`，postFixup 手工调用 `autoPatchelf <14 个 x86_64 目标 ELF 路径>`，`--preserve-origin` 保留 `$ORIGIN`；随包 `libEGL/libGLESv2/libvulkan/libffmpeg`、静态 rg、外架构预编译件（arm64 rg、arm64 uiohook）保持零改动（实际被改写 10 个 ELF，其余 4 个白名单文件无字节变化）。
6. **依赖补齐**：`libxcrypt-legacy` 提供 `libcrypt.so.1`（`libxcrypt` 只有 .so.2）；`runtimeDependencies = [ libsecret libnotify libGL ]` 提供 dlopen 目标；`libtcl9*.so` 原 RPATH `/tools/deps/lib` 用 `patchelf --remove-rpath` 清掉。
7. **`nix` 缓存与离线**：测试机渠道 `/nix/store/lzw...-nixos-26.11.../nixos` 与 GitHub rev 同树；用 `nix store add-path --name source <渠道源>` 得到 `/nix/store/kw554...-source`，恰为 github 锁定输入所需 store 路径，`nix build .#teleagent` 无需再访问 GitHub 即可离线构建（全新机器仍会按 lock 从 GitHub 拉取 rev）。
8. **CA 证书**：nixpkgs `cacert`（nss-cacert）内是 `etc/ssl/certs/ca-bundle.crt`（非 `ca-certificates.crt`），包装脚本已改用前者。

## 4. 门禁结果

### G1（Phase 1）

```
== compare-baseline: OUT=/nix/store/snkn0i5ls7118rshj2cbpj23vag5c56m-teleagent-3.2.0（P1 最终产物）
PASS  meta 类型/路径/可执行位（5330 项）
PASS  软链目标（11 条）
PASS  md5（4523 个文件）
INFO  counts actual(d/f/l)=796/4523/11 baseline(d/f/l)=796/4523/11
RESULT: PASS
```

### G2（Phase 2 静态检查，`tests/static-check.sh`）

对最终产物 `/nix/store/0i0gjl2m6lahwdnq3shdpc0z7gklj4v7-teleagent-3.2.0` 全项 PASS（详见 `evidence/p1-p2-20261221/static-check.log`）：

- T20 白名单 ELF 解释器均指向 `/nix/store/...glibc-2.44-57/lib/ld-linux-x86-64.so.2`；全树 ELF 无宿主解释器残留；
- T22 白名单 RPATH 无 `/opt`、`/usr`、`/tools` 宿主路径，`teleagent` 与 `python3.12` 保留 `$ORIGIN`；全树无残留宿主 RPATH；
- T21 白名单 ELF 的全部 NEEDED 可解析（rpath 展开 `$ORIGIN` + glibc 目录 + 捆绑 python/lib）；
- T01 `app.asar` sha256 = `584ea45f…e275966` 与 deb 一致；
- T24 desktop 字段齐全；T25 hicolor 图标 9 档（16/24/32/48/64/96/128/256/512）齐全；T26 包装器占位符已替换、APP_BIN/CACERT_FILE 有效；
- T23 相对基线：非白名单文件 0 改动；白名单内 10 个 ELF 被 patchelf 改动（其余 4 个白名单文件无字节变化）。

产物信息：包体 1.2 GiB（`du -sh`），store 闭包 1.5 GiB（`nix path-info -Sh`）；构建在 SJTUG 镜像下首次 20–35 s，重建 27–32 s。

## 5. 冒烟结果（GUI，非正式 P4 验收）

- 启动方式：SSH 取 Xfce 会话的 `DISPLAY=:0`/`XAUTHORITY` 后直接执行 `result/bin/teleagent`（未安装 profile、未走 desktop 入口）。
- 结果：**主窗口出现**（标题 `TeleAgent 星辰超级智能体`，1208×777），登录界面中文渲染正常（截图 `evidence/p2-smoke-20261221/login-screen.png`）；主进程 + zygote（`--no-zygote-sandbox`/`--type=zygote`，用户命名空间沙箱生效，未触发 `--no-sandbox` 回退）+ utility/gpu/broker 子进程均存活；`wmctrl -ic` 关闭后进程清零（含子进程）。
- 观察到的问题（待 P4 处理/确认）：
  1. GPU 进程启动失败并回退：`Could not dlopen libGL.so.1`（尽管 `runtimeDependencies` 已把 `libglvnd/lib` 放进 teleagent RPATH，ANGLE 侧仍未找到；界面可用，属渲染性能/警告项，非阻断）；
  2. `~/.config/TeleAgent/plugins` 是从 store 拷贝的只读目录（0555），用户无法删除/改写（`rm` 报 Permission denied）——需确认应用是否会尝试更新这些文件（Nix store 只读导致的平台差异，记为 R4-2）；
  3. SSH 环境启动时有一条 `GLib-GIO-CRITICAL g_settings_schema_source_lookup`（SSH 会话缺 `XDG_DATA_DIRS`，真实桌面启动大概率消失，待验证）。
- 冒烟日志：`evidence/p1-p2-20261221/smoke-launch.log`（14 KB）。

## 6. 证据文件

| 文件 | 说明 |
| --- | --- |
| `evidence/p1-p2-20261221/static-check.log` | 最终产物静态检查完整输出（全 PASS） |
| `evidence/p1-p2-20261221/compare-baseline.log` | 最终产物相对 deb 基线比对（meta/软链 PASS，md5 差异 10 个均在白名单） |
| `evidence/p1-p2-20261221/summary.txt` | 最终输出路径、大小、仓库文件列表 |
| `evidence/p1-p2-20261221/smoke-launch.log` | GUI 冒烟启动日志 |
| `evidence/p2-smoke-20261221/login-screen.png` | 冒烟截图（登录界面，1280×800） |

## 7. Phase 3 执行记录（2026-12-21）

> 时间：07:08:40Z → 07:13:06Z（本地 15:08:40 → 15:13:06），约 **4 分 26 秒**；全部在测试机执行。

### 7.1 新增/修改

- `flake.nix`：新增 `checks.x86_64-linux.static-check`（`pkgs.runCommand`，nativeBuildInputs = patchelf + binutils，沙箱内调用 `${./tests}/static-check.sh ${teleagent} ${./tests}/baseline-3.2.0.filelist`，输出 `report.txt`）。
- `tests/repro-build.sh`（新增）：一键执行在线 `--rebuild` → 离线 `--rebuild` → 干净目录离线重建 → `nix flake check --offline` + checks 离线重建 → 体积统计；任一项失败非零退出。
- `tests/static-check.sh`：修复工具解析——构建沙箱内 stdenv 环境自带 `READELF=readelf`（非绝对路径）导致 `[ -x "$READELF" ]` 误判；改为 `resolve_tool()` 依次校验环境变量、`command -v`、`/nix/store` 回退查找。

### 7.2 执行结果

| 检查 | 命令 | 结果 | 耗时 |
| --- | --- | --- | --- |
| flake 检查 | `nix flake check --print-build-logs` | 首次失败（上条 READELF 解析 bug）→ 修复后 **all checks passed!**，`checks.static-check` 沙箱内 10 项 PASS | 17.0 s |
| 在线重建比对 | `nix build .#teleagent --rebuild --no-link` | `checking outputs of '/nix/store/l25ischkk1dzb2gppj4135rds3hghac8-teleagent-3.2.0.drv'...` rc=0，产物路径不变，NAR 哈希前后一致 | 17.5 s |
| 离线重建 | `nix build .#teleagent --rebuild --offline --no-link` | rc=0，无网络/替代源，NAR 哈希一致 | 15.3 s |
| 干净目录离线重建 | 复制 `flake.nix/flake.lock/pkgs/tests` 到临时目录后 `--rebuild --offline` | rc=0，产物路径一致 | 15.8 s |
| flake 离线检查 | `nix flake check --offline --print-build-logs` | all checks passed! rc=0 | ~2 s |
| checks 离线重建 | `nix build .#checks.x86_64-linux.static-check --rebuild --offline --no-link` | rc=0，report.txt 末行 `RESULT: PASS` | 14.3 s |
| 一键脚本 | `bash tests/repro-build.sh` | **RESULT: PASS**（5 个 PASS 段） | 1 m 19.7 s |

复现性锚点：

- 输出路径：`/nix/store/0i0gjl2m6lahwdnq3shdpc0z7gklj4v7-teleagent-3.2.0`
- 包 derivation：`/nix/store/l25ischkk1dzb2gppj4135rds3hghac8-teleagent-3.2.0.drv`
- NAR 哈希（`nix hash path`）：`sha256-kyFcUhB+ofUc4/194XfZG2NyRxGx534fm4WHHp0feAw=`
- 体积（T14）：`du -sh` 1.2 GiB；`nix path-info -Sh` 1.5 GiB；`narSize` 1,231,445,032 字节；闭包 `nix path-info -S` 1,561,909,160 字节（约 1.45 GiB）
- checks 输出：`/nix/store/ak9whfbxs1j1zlhaz52rlc55368ziv2y-teleagent-static-check`（内含 `report.txt`）

### 7.3 证据

| 文件 | 说明 |
| --- | --- |
| `evidence/p3-20261221/repro-build.log` | `tests/repro-build.sh` 完整输出（RESULT: PASS，含各阶段 PASS 与耗时） |
| `evidence/p3-20261221/flake-check.log` | `nix flake check --offline --print-build-logs` 输出（all checks passed，rc=0） |
| `evidence/p3-20261221/summary.txt` | 输出路径、NAR 哈希、体积与闭包大小 |

## 8. 菜单可见性修复与 Phase 4 测试安装（初步，2026-12-21 15:15:54–15:18:21，本地时间）

### 8.1 现象与原因

- 你在测试机 Applications 菜单里看不到 TeleAgent。原因**不是包缺 desktop 文件**，而是 Phase 1–3 只把包装进 `/nix/store`，**还没有安装到任何 profile**：`/run/current-system/sw/bin/teleagent` 与 `/run/current-system/sw/share/applications/teleagent.desktop` 均不存在，Xfce 菜单只扫描 profile 的 `share/applications`，自然看不到。

### 8.2 处理（overlay 写入测试机系统配置）

1. 备份：`/etc/nixos/configuration.nix.pre-teleagent.20261221.bak`（装 GUI 后的版本，sha256 `3a3b0554…`）。
2. 在 `/etc/nixos/configuration.nix` 增加：
   ```nix
   nixpkgs.config.allowUnfree = true;
   nixpkgs.overlays = [
     (final: prev: {
       teleagent = final.callPackage /path/to/teleagent_nixpkg/pkgs/teleagent { };
     })
   ];
   ```
   并把 `teleagent` 加入 `environment.systemPackages`。
3. `sudo nixos-rebuild switch --offline`：**19.5 s** 成功，新 system 闭包 `/nix/store/q1w4xy39gm5iqqciirzkp8qm3akdvchr-nixos-system-nixos-26.11.937.dd3cfcafd316`。因为全部构建输入已在 store，离线切换即可完成。
4. 生效检查：`/run/current-system/sw/bin/teleagent` → `/nix/store/0i0gjl2m6lahwdnq3shdpc0z7gklj4v7-teleagent-3.2.0/bin/teleagent`；`/run/current-system/sw/share/applications/teleagent.desktop` 存在且字段正确；9 档图标位于 profile 的 `share/icons/hicolor`。

### 8.3 菜单刷新与启动验证

- 安装后首次打开菜单**仍未立即刷新**（面板菜单插件缓存未更新）；执行 `xfce4-panel -r`（重启面板进程，仅刷新面板/菜单显示，不影响其他窗口）后再打开：顶层出现 **Development** 分类，子菜单为 **TeleAgent**（图标正确）。这是官方 `.desktop` 的 `Categories=Development` 决定的，不属于主菜单顶层；如需在 Accessories 等顶层显示，可后续在 desktop 模板额外加分类，当前保持与官方一致。
- 用鼠标点击菜单中的 TeleAgent 启动成功：窗口标题 `TeleAgent 星辰超级智能体` 出现，登录界面中文渲染与图标正常，主进程 + zygote/utility/gpu 等共 13 个子进程存活，沙箱生效。**当前实例保持打开**，便于你在测试机上查看；不用时直接关闭窗口即可。
- 截图：`evidence/p4-20261221/menu-development.png`（Applications → Development → TeleAgent）、`evidence/p4-20261221/menu-launch-login.png`（从菜单启动后的登录界面）。
- 配置存档：`evidence/p4-20261221/configuration.nix`（与测试机 `/etc/nixos/configuration.nix` 逐字节一致，sha256 `07e69505…`）。

### 8.4 当时待继续的 P4 项

`teleai-cowork://` 协议唤端、从终端 `teleagent` 命令启动、正式登录/对话/工具链（Python/Node/终端/ripgrep）、GPU 回退告警与 plugins 只读拷贝复核、退出清理、自动更新行为、Wayland 会话（T41）。—— 除 Wayland 与需要账号的登录/工具调用外，其余已在第 9 节完成。

## 9. Phase 4 剩余验证（2026-12-21 15:22–15:35 本地，07:22–07:35 UTC）

### 9.1 结论速览

| 用例 | 结果 | 说明 |
| --- | --- | --- |
| T31/T40 终端命令启动 | PASS | `teleagent` 命令（经 wrapper）启动成功，窗口出现，12 个进程（主进程 + 子进程），stdout 仅 2 行无害输出 |
| T32 菜单/图标 | PASS | Applications → Development → TeleAgent，图标正常（第 8 节） |
| T33 StartupWMClass | PASS | 主窗口 `WM_CLASS(STRING) = "teleagent", "teleagent"`，`_NET_WM_NAME = TeleAgent 星辰超级智能体` |
| T34 协议唤端（运行中） | PASS | `xdg-mime query default x-scheme-handler/teleai-cowork` → `teleagent.desktop`；`xdg-open teleai-cowork://test-arg` 使已有实例聚焦（日志 `Second instance detected, focusing existing window`），主进程仍为 1 |
| T34 协议唤端（冷启动） | PASS | 无实例时 `xdg-open teleai-cowork://probe-arg` 启动新实例，主进程 argv 含 `teleai-cowork://probe-arg`，窗口出现 |
| T42 沙箱 | PASS（默认路径） | wrapper 未追加 `--no-sandbox`；userns 可用，Chromium zygote 正常；`TELEAGENT_NO_SANDBOX=1` 分支未单独实测 |
| T43 登录与对话 | **BLOCKED（需账号）** | 登录页为远程页面：`file://.../app.asar/dist/index.html` → `https://agent.teleai.com.cn/meter/teleagent-login/login` → `https://www.teleai.com.cn/master-auth`；页面要求手机号 + 短信验证码 / 账号登录 / 扫码登录，无测试账号无法进入主界面，因此应用内对话未验证 |
| T44 内置 Python | 组件级 PASS；应用内 BLOCKED | `python3.12` = 3.12.13；`ssl/sqlite3/ctypes/tkinter` 导入 OK；带 wrapper 的 `SSL_CERT_FILE` 访问 `https://www.teleai.com.cn/` 返回 200（不加该变量则证书校验失败，说明 wrapper 注入必要） |
| T45 内置 Node / 终端 | 部分 PASS；应用内 BLOCKED | `node` = 24.18.0 可执行；`node-pty 1.1.0` 仅有 `darwin-arm64/darwin-x64/win32-x64` 预编译，与官方 deb 一致，Linux 终端能力需登录后实测 |
| T46 ripgrep | 组件级 PASS；应用内 BLOCKED | 捆绑 `rg 14.1.1` 搜索命中正常 |
| T47/T48 文件导出与技能 shebang | BLOCKED | 需登录后由应用触发工具任务；桌面会话 PATH 中无系统 `python3`/`node`（`command -v` 无结果），应用运行期将 `runtimes/python`、`runtimes/node` 软链指向包内资源，实际工具调用时的 PATH 注入待登录后确认 |
| T49 store 只读写入 | PASS（修复后） | 见 9.2：发现并修复应用把 store 0555/0444 权限拷贝到 `~/.config/TeleAgent/{plugins,tools}` 导致后续启动 `plugins` 同步 EACCES；修复后每次启动 `Task "plugins" completed successfully`，无新 EACCES；无写 store 尝试 |
| T50 自动更新 | 部分 PASS，风险保留 | 启动自动检查更新：`update-not-available`（latest 3.2.0），未触发下载/安装；`~/.cache/teleagent-updater` 不存在；但日志显示 `Resolved Linux update install mode { mode: 'in-app' }`，未来若有新版仍可能尝试应用内更新（NixOS 不可写 store），需在后续版本升级时验证/隔离 |
| T51 运行时解压 | PASS | `~/.local/share/TeleAgent/runtimes` 解压：`super-agent-code/bin/TeleAgent`（49,987,746 B）、`ais/bin/ais`（36,626,594 B）、`ripgrep/linux-x64/rg`（6,597,984 B），耗时 1028 ms；`python`/`node` 为指向包内资源的软链；两个二进制为静态链接 ELF（无 PT_INTERP），`ais --help` 可运行 |
| T52 托盘 / 文件对话框 | 部分 PASS | 日志 `[Tray] Background tray created { platform: 'linux' }`，面板右上角可见托盘图标；文件对话框需登录后验证 |
| T54 GPU 回退告警 | **发现并修复** | 见 9.2 |
| T55 HTTPS | PASS | Electron 登录窗成功加载 `https://agent.teleai.com.cn/…` 与 `https://www.teleai.com.cn/master-auth`；捆绑 Python 带 `SSL_CERT_FILE` HTTPS 200 |
| T56 退出清理 | PASS | `wmctrl -ic` 关闭后 1 s 内 12/13 个进程全部退出，`SingletonLock/SingletonSocket/SingletonCookie` 被清理；修复后两次启动/关闭复测均通过 |
| T57 多实例 | PASS | 已有实例时 `teleagent` 输出 `[bootstrap] Another instance is running (already-running, deeplink no, pid 95855, version 3.2.0)` 后 rc=0 退出，主进程保持 1，原窗口聚焦 |
| T41 Wayland | 未执行 | 测试机仅有 X11 会话，未装 Wayland compositor |
| T35/T58/T59 | 未执行/跳过 | 系统 overlay 安装不测卸载；桌宠未目检；离线启动未测 |

### 9.2 本轮发现并修复的两个 NixOS 特有问题（沿用 Phase 2 的包装脚本方案）

1. **GPU 进程 ANGLE `dlopen("libGL.so.1")` 失败（T54）**
   - 现象：每次启动 GPU 进程报 `Could not dlopen libGL.so.1: cannot open shared object file`、`GLDisplayEGL::Initialize failed`、`Exiting GPU process due to errors during initialization`，随后应用回退软件渲染（界面正常）。
   - 根因：仅靠主程序 RPATH 不足以让 ANGLE 在子进程中的 `dlopen` 找到 `libGL.so.1`（libglvnd 位于 rpath 但子进程加载路径未覆盖）。
   - 修复：`launcher.sh` 将 `${libGL}/lib`（libglvnd）加入 `LD_LIBRARY_PATH`（占位符 `@libglPath@`，不重复追加、保留用户已有值）。验证：以修复后 wrapper 启动，stdout 中相关错误 **0 行**，GPU 进程持续存活，总进程数由 13 降为 12，界面渲染一致（`evidence/p4-20261221/gpufix-login.png`）。VM 无真实 GPU，仍为 llvmpipe 软件渲染。
2. **只读权限被拷贝导致插件同步 EACCES（T49）**
   - 现象：首次启动把 `resources/plugins`、`resources/tools` 复制到 `~/.config/TeleAgent` 时沿用了 Nix store 的只读权限（目录 0555、文件 0444）。首次启动正常；**第 2 次起**每次启动日志报 `Task "plugins" failed: Error: EACCES: permission denied, unlink '~/.config/TeleAgent/plugins/watermark-runtime/NotoSerifSC-VF.ttf'`（07:25:29、07:27:10、07:27:43、07:29:31 均复现）。
   - 修复：`launcher.sh` 在 exec 前对已存在的 `~/.config/TeleAgent` 执行 `chmod -R u+w`（仅补属主写位，不改其他权限、不改 store）。验证：修复后启动日志 `Task "plugins" completed successfully`（07:32:12、07:32:45 两次启动），无新增 EACCES；日志中该错误仅存在于修复前的时间段。
   - 说明：每次同步后仍会有 9 个文件带只读位（来自 store 的拷贝），但它们所在目录已属主可写，unlink 可正常工作；wrapper 每次启动都会再次补 `u+w`。

### 9.3 最终产物锚点（两个修复之后，已重跑复现性检查）

- 输出路径：`/nix/store/5pfpqrg6mggb3xamkms7zv3m2zr65pg3-teleagent-3.2.0`
- derivation：`/nix/store/l3dcbl4529g77p8nm2jhihn50f0xfci6-teleagent-3.2.0.drv`
- NAR 哈希：`sha256-HaF//+f5rInEnSj2LbgqX8r13/+v7AbqApeToGcjjZQ=`
- 体积：`du` 1.2 GiB；`path-info -Sh` 1.5 GiB；闭包 1,561,910,480 字节
- `nix flake check --offline` / 在线/离线/干净目录 `--rebuild`：**全 PASS**（`tests/repro-build.sh`，耗时 1 m 30 s，日志 `evidence/p4-20261221/repro-build-final.log`）
- 当前测试机 system 代：`/nix/store/y88ykliahd098jr82y3fm2x5g462m9l0-nixos-system-nixos-26.11.937.dd3cfcafd316`（`nixos-rebuild switch --offline` 两次分别 17.9 s、约 10 s）
- 运行中实例：当前以终端 `teleagent` 启动保持在**登录页**（12 进程），供你手动登录。

### 9.4 证据（`evidence/p4-20261221/`）

`repro-build-final.log`、`final-state.txt`、`gpufix-login.png`、`with-ldpath-login.png`、`current-login.png`、`current-login-crop.png`（登录页远程 UI 放大图）、`logs/main-final-snapshot.log`（含 EACCES 修复前后与 updater/plugin 日志）、`logs/js-final-snapshot.log`、`logs/second-instance.log`、`logs/xdg-open-warm.log`、`logs/xdg-open-cold.log`、`logs/cli-launch-gpufix.log`、`logs/cli-relaunch-permfix.log`、`menu-development.png`、`menu-launch-login.png`、`configuration.nix`。

### 9.5 登录后应用内验证（2026-12-21 15:41–15:58 本地，07:41–07:58 UTC）——用户完成登录后补测

**登录成功标志**：主日志 `[auth] completeLogin start (source=deeplink)`、`fetchUser user_info ok in 146ms`、`[AccountDesktopConnection] Account access { stage: 'online' }`、`[ServerManager] Go backend ready confirmed via HTTP http://127.0.0.1:4397/ready`；主界面显示已登录状态、侧栏任务列表、TeleAgent 工作空间；`~/.local/share/TeleAgent/runtimes` 软链、`ais` 与 `super-agent-code` 后台进程、`npm exec @playwright/mcp@0.0.75` 进程均随登录启动。截图 `after-login.png`。

| 用例 | 结果 | 实测证据 |
| --- | --- | --- |
| T43 对话 | **PASS** | 在输入框发送 `Reply with exactly one line: TELEAGENT_OK_42`（07:47:03Z），约 1.5 秒后界面显示回复 `TELEAGENT_OK_42`；会话 ID 已脱敏（标题「TELEAGENT_OK_42确认」）；DB：user 消息 07:47:04、assistant 文本 07:47:05。截图 `chat-latest-crop.png`、`tools-msg2-final.png`（界面渲染了回复中的 Mermaid/卡片表格） |
| T44 内置 Python | **PASS** | 应用内工具 `exec_command`（bash）执行 `python3 --version` → **Python 3.12.13**（捆绑版）；`command -v python3` → `~/.local/share/TeleAgent/runtimes/python/bin/python3`（指向 store 内捆绑 Python） |
| T45 Node / 命令执行 | **PASS**（exec_command 路径） | `node -v` → **v24.18.0**；`command -v node` → `~/.local/share/TeleAgent/runtimes/node/bin/node`；登录后 `npm exec @playwright/mcp@0.0.75` 成功拉起；工具调用元数据 `metadata.backgroundTerminal = { shell: 'bash', tty: false, exitCode: 0 }`。**node-pty**：`/proc/<各 teleagent 进程>/maps` 无 `pty.node` 映射，Linux 无预编译的问题未影响本次命令执行路径；交互式 PTY（若存在）未单独验证 |
| T46 ripgrep | **PASS** | `exec_command` 内 `rg --version` → `ripgrep 14.1.1`；`rg -l --fixed-strings TOOLTEST_OK_2026 .`（workdir=TeleAgent的工作空间）→ `./tool-test-output.txt`，`rg -n` 命中 `./tool-test-output.txt:1:TOOLTEST_OK_2026` |
| T47 文件读写/落地 | **PASS** | `exec_command` `printf TOOLTEST_OK_2026 > tool-test-output.txt && cat ...` → 输出 `TOOLTEST_OK_2026`（exit 0）；文件实际落在 `~/.local/share/TeleAgent/TeleAgent的工作空间/tool-test-output.txt`（16 B），不写 store；`write` 工具创建 `shebang-test.py`（548 B，+x）成功 |
| T48 技能/脚本 shebang | **PASS** | 创建 `#!/usr/bin/env python3` 脚本并 `./shebang-test.py` 直接执行：exit 0；输出 `HTTPS status for https://www.teleai.com.cn/: 200`、python3/node/rg 路径均为 `runtimes/...` 捆绑运行时、`SSL_CERT_FILE=/nix/store/59xj…-nss-cacert-3.131.1/etc/ssl/certs/ca-bundle.crt`（wrapper 环境被工具子进程继承）。脚本存档 `evidence/p4-20261221/workspace/shebang-test.py` |
| T55 HTTPS（应用内） | **PASS** | 登录页远程加载成功；应用内 Python（经 `SSL_CERT_FILE`）访问 `https://www.teleai.com.cn/` 返回 200；无证书错误 |
| T49/T56 回归 | **PASS** | 对话/工具调用后主日志 07:50 之后无新增 `EACCES`/`EROFS`；进程稳定 12 个；测试产物只写入用户工作空间 |
| T50 自动更新 | 同前 | 登录后再次检查仍 `update-not-available`（3.2.0 最新），未下载/安装；`mode: 'in-app'` 风险仍保留（未来版本需验证） |

**工具调用链详情（DB `teleagent.db` 会话 dump：`evidence/p4-20261221/session-dump.txt`）**：
- 会话共 10 条 message / 29 个 part；本轮工具调用 5 个 part 全部 `status=completed`：
  1. `exec_command`：`python3 --version && node -v && rg --version | head -1` → 14 字节输出（三版本号）；
  2. `exec_command`：`printf TOOLTEST_OK_2026 > tool-test-output.txt && cat tool-test-output.txt` → `TOOLTEST_OK_2026`；
  3. `exec_command`：`rg -l --fixed-strings TOOLTEST_OK_2026 . ; echo ... ; rg --fixed-strings -n ...` → 命中文件；
  4. `write`：写 `shebang-test.py`（含 shebang、ssl/urllib、路径/环境变量打印）→ `Wrote file successfully.`；
  5. `exec_command`：`chmod +x shebang-test.py && ./shebang-test.py` → 上述 90 字节输出、exit 0。
- 助手最终回复文本包含结果表格/卡片，界面正常渲染（`tools-msg2-final.png`、`tools-msg3.png`）。
- 测试产物留在工作空间供复核：`tool-test-output.txt`（16 B）、`shebang-test.py`（548 B）；对应副本在 `evidence/p4-20261221/workspace/`。
- 后端日志 `super-agent-server` 中 2 条 `[Error] [SkillService] LoadSources no SKILL.md` 出现在 15:40:56（登录完成前 skills 尚未同步，启动期良性噪声），之后无新增 error/panic。
- 备注（UI 自动化踩坑）：首次用 `xdotool` 直接点击/输入未生效（焦点未进入输入框）；先 `windowactivate` + 点击输入框并逐键发送/粘贴后正常，后续两次消息均成功发送。与 Nix 打包无关。

### 9.6 证据补充（本轮新增）

`after-login.png`、`chat-latest-crop.png`、`tools-msg2-final.png`、`tools-msg3.png`、`workspace/tool-test-output.txt`、`workspace/shebang-test.py`、`session-dump.txt`、`userdb/teleagent.db{,-wal,-shm}`（测试账号会话 DB 快照）、`logs/ais-2026-12-21-v-3.2.0.000.log`、`logs/super-agent-server-2026-12-21.log`。

## 10. Phase 5 执行记录（2026-12-21 16:16–16:29 本地，08:16–08:29 UTC）

> 耗时约 13 分钟（含报告生成与文档同步）。新增交付：版本升级脚本、基线生成器、可选 NixOS/Home-Manager 模块、14 页 PDF 验收报告。

### 10.1 新增/修改文件

| 文件 | 说明 |
| --- | --- |
| `scripts/update.sh` | 版本升级：`nix store prefetch-file` 取 SRI SHA256 → 改写 `default.nix` 的 version/hash → 缺基线时调用 `tests/gen-baseline.sh` → `nix build .#teleagent` → `static-check.sh` → `nix flake check --offline`；trap 失败自动回滚 default.nix/baseline |
| `tests/gen-baseline.sh` | 纯 bash+awk 从任意版本 deb 生成 `tests/baseline-<version>.filelist`（`type|mode|size|relpath|md5`），dpkg-deb 自动定位（PATH / DPKG_DEB / 本项目 flake 锁定 nixpkgs） |
| `modules/nixos/teleagent.nix` | NixOS 模块：`programs.teleagent.{enable,package,registerProtocolHandler}`；启用时加 systemPackages + `xdg.mime.defaultApplications` 协议注册；默认 package `pkgs.callPackage ../../pkgs/teleagent { }` |
| `modules/home-manager/teleagent.nix` | Home-Manager 模块：`programs.teleagent.{enable,package,registerProtocolHandler}`；home.packages + xdg.mimeApps |
| `flake.nix` | checks.static-check 改为按 `teleagent.version` 选择 `tests/baseline-${version}.filelist`（升级版本无需改 flake）；新增 `nixosModules.{teleagent,default}` 与 `homeModules.{teleagent,default}` |
| `TeleAgent-NixOS-验收报告.pdf` | 14 页（1 封面 + 13 正文，1,165,615 字节，约 1.1 MiB），含 12 张表、4 张截图；PDF 合并 QA 无问题 |

### 10.2 验证结果

| 检查 | 结果 |
| --- | --- |
| `tests/gen-baseline.sh` 重生成 3.2.0 基线 | 与既有 `baseline-3.2.0.filelist` **逐字节一致**（5330 项） |
| `scripts/update.sh 3.2.0` 全流程演练 | exit 0，25.6 s：prefetch/解析 hash、version+hash 校验、构建（缓存命中）、静态检查 10 项 PASS、`nix flake check --offline` all checks passed（日志 `evidence/p5-20261221/update-dryrun.log`） |
| `scripts/update.sh 0.0.0 <不存在 URL>` 失败回滚演练 | exit 1；`pkgs/teleagent/default.nix` 与基线 sha256 均未变；未残留 `baseline-0.0.0.filelist`（日志 `evidence/p5-20261221/update-rollback.log`） |
| 模块语法 | `nix-instantiate --parse` 两个模块均通过 |
| NixOS 模块求值 | `nixosSystem` 求值结果：systemPackages 含 `teleagent-3.2.0`，`xdg.mime.defaultApplications = { "x-scheme-handler/teleai-cowork" = "teleagent.desktop"; }` |
| NixOS 模块实机 dry-build | 测试机临时配置（import 模块 + `programs.teleagent.enable = true` + allowUnfree）`nixos-rebuild dry-build -I nixos-config=… --offline`：exit 0，14.6 s（日志 `evidence/p5-20261221/module-dry-build.log`，配置 `module-test-config.nix`） |
| Home-Manager 模块 | 仅语法检查通过；测试机无 HM 环境，未做真实 HM 求值/切换 |
| `nix flake check --offline` | 新增 `nixosModules` / `homeModules` 输出检查通过，all checks passed（未知输出 `homeManagerModules` 别名已移除） |
| 验收报告生成 | PDF Skill 流水线（`--type report`，accent `#2D5F8A`）；Playwright 不可用自动走 Canvas 封面；14 页；merge QA `[OK] No issues detected` |

### 10.3 验收报告内容概要

`TeleAgent-NixOS-验收报告.pdf` 章节目录：验收结论 / 1 项目背景与交付范围 / 2 技术方案（路线、约束、包装脚本六职责）/ 3 构建与可复现性（最终锚点、复现性表）/ 4 静态检查结果 / 5 运行验证（环境安装、功能验证矩阵、应用内对话与工具调用、两个 NixOS 特有问题及修复）/ 6 工程化与维护（update.sh、模块）/ 7 已知限制与风险 / 8 结论与后续建议 / 附录证据索引。报告中的截图：菜单入口、登录后主界面、应用内工具调用结果、GPU 修复后登录界面。

### 10.4 证据（`evidence/p5-20261221/`）

`summary.txt`（gen-baseline 一致性、模块 parse/eval、dry-build/update/rollback 汇总）、`update-dryrun.log`、`update-rollback.log`、`module-dry-build.log`、`module-test-config.nix`。

## 11. 下一步

- **P1–P5 交付完成**；验收报告见根目录 `TeleAgent-NixOS-验收报告.pdf`。
- **可选后续**：Wayland 会话（T41）补测、未来版本升级用 `scripts/update.sh` 实操并验证 in-app 自更新隔离、把 `tests/repro-build.sh` 纳入 CI 定时任务、搭建私有 binary cache。

> AI生成

## 12. 3.3.0 更新、分支/Release 与自动化（2026-12-23）

- 上游发布 `TeleAgent-3.3.0-amd64.deb`（443,726,744 字节，sha256 `7dc0a79d2c85250684374da7709758dfb90117d31fb7ef4b5a667fbba428c818`）。
- 打包适配：`version = "3.3.0"`、新 SRI `sha256-fcCnnSyFJQaEN02ncJdY37kBF9Mft+9LWmZ/u6QoyBg=`；白名单新增 `node-pty/prebuilds/linux-x64/pty.node`；新基线 `tests/baseline-3.3.0.filelist`（5510 项：824 目录/4675 文件/11 软链）与 `tests/asar-3.3.0.sha256`；`tests/gen-baseline.sh` 自动生成 asar 校验，`static-check.sh`/`compare-baseline.sh` 自动按版本解析基线。
- 验证：`nix build .#teleagent` 34 s 成功 → `/nix/store/xdamimiabnz3i3zvndf8rx4jxlx77ipm-teleagent-3.3.0`（NAR `sha256-S43fyAnuZMNZgywrhr4lMQkn33B3YqncTaCc90M0Jik=`，闭包 1,582,444,960 B）；静态检查 10 项 PASS（全树 x86_64 ELF 25 个，白名单 11 个被替换）；`tests/repro-build.sh` PASS（1 m 17 s）；测试机 `nixos-rebuild switch --offline` 15.7 s 切换至 3.3.0并完成窗口冒烟（新会话 keyring 弹窗用 `--password-store=basic` 绕过，无 ANGLE 错误）。
- 分支策略：`main`=最新稳定；`release/3.2`=3.2 归档（tag `v3.2.0`）；`release/3.3`=3.3 交付（tag `v3.3.0`）；`dev/<version>`=上游新版本开发分支（自动 PR）。
- 自动化：`.github/workflows/ci.yml`（云端构建+静态检查+flake check）、`release.yml`（tag 触发云端构建/离线重建/导出闭包/发布 GitHub Release 资产）、`upstream-watch.yml`（每周探测上游 CDN，新增版本自动 `update.sh` 并开 PR）；`scripts/check-upstream.sh` 支持候选版本探测/显式版本校验。详细流程见 `docs/06-branching-release-ci.md`。

### 12.1 GitHub Actions 云端验证（2026-12-23）

- 首次云端 CI 失败暴露真实问题：`flake.lock` 中 nixpkgs `narHash` 早期误用了渠道源树哈希 `49tG…`（渠道树含 `.git-revision`/`.version-suffix` 等文件，与 GitHub 归档树不同）；GitHub 上首次真正从 GitHub 拉取时触发 `NAR hash mismatch`。已通过 `nix flake prefetch` 取得正确值 `sha256-T8KUB70oTLD9fjeCP0yS2gNVD4FiVTParnFUtZy42oI=`（lastModified 1796288735）并修正 `flake.lock`。
- 修正后（commit `acff7ae`）：
  - `CI` 在 `main`、`dev/3.3`、`release/3.3` 的 push 运行全部 **success**；
  - `Release` 在 tag `v3.3.0` 上运行 **success**（run 51224123977），云端构建输出与本地一致：`/nix/store/xdamimiabnz3i3zvndf8rx4jxlx77ipm-teleagent-3.3.0`、NAR `sha256-S43fyAnuZMNZgywrhr4lMQkn33B3YqncTaCc90M0Jik=`；发布 GitHub Release v3.3.0，资产：`teleagent-3.3.0-x86_64-linux.closure.zst`（574,413,872 B）、`static-check-report.txt`、`rebuild-check.txt`、`build-info.txt`、`SHA256SUMS.txt`、`baseline-3.3.0.filelist`、`asar-3.3.0.sha256`；
  - `Upstream Watch` 以 `version=3.3.0` 手动 dispatch 运行 **success**（run 51225015545，检测到已是最新、无 PR）；
  - GitHub Release v3.2.0 手动补建（历史 tag 无工作流文件），资产：`TeleAgent-NixOS-Acceptance-Report-3.2.0.pdf`、`baseline-3.2.0.filelist`。

## 13. HTML→PDF（Playwright）修复 — Issue #1（2026-12-23）

### 13.1 问题、复现与根因

- 用户反馈：NixOS 上让助手生成 HTML 再转 PDF 时失败（应用内记录：首次运行创建渲染环境 4 m 28 s → 缺 playwright 浏览器内核 → 补装后 40 s → NixOS 上 Playwright 下载的 Chromium 无法执行（stub-ld）→ 修好 greenlet 后 Chromium 仍缺动态库）。
- 在测试机用包内 Python（`resources/python/bin/python3.12`）手动复现并确认三段失败：
  1. `pip install -r requirements.txt`（含 `playwright==1.45.0`）后 `import greenlet` → `ImportError: libstdc++.so.6: cannot open shared object file`（`pymupdf` 同样）；
  2. Playwright driver 是 wheel 自带 `playwright/driver/node`：`Could not start dynamically linked executable ... NixOS cannot run dynamically linked executables ...` → `Exception: Connection closed while reading from the driver`；
  3. `playwright install chromium` 下载的 Chromium（revision 1124 / 127.6533.17）也是通用 Linux ELF（解释器 `/lib64/ld-linux-x86-64.so.2` 在 NixOS 指向 stub-ld），无法执行。
- 根因：NixOS 非 FHS；pip wheel 自带 Node、下载的 Chromium、以及 manylinux 扩展（greenlet/pymupdf 需 libstdc++）都按通用 Linux 动态链接假设。Playwright 1.45.0 不支持用环境变量指定 Chromium 可执行文件（仅有 `PLAYWRIGHT_BROWSERS_PATH` / `PLAYWRIGHT_NODEJS_PATH` / `PLAYWRIGHT_SKIP_*`），且技能脚本均以 `p.chromium.launch(...)` 默认值调用。
- 已创建 GitHub Issue <https://github.com/purplepalmdash/TeleagentNixpkg/issues/1>（记录现象、复现步骤、根因、临时方案与修复计划）。

### 13.2 修复内容

- 浏览器来源选型：nixpkgs `playwright-driver.components.chromium`（Playwright 专用 Chromium，闭包约 0.5 GiB；比整套 nixpkgs `chromium` 闭包 1.7 GiB 小得多）。Playwright 1.45.0 按 `browsers.json` 固定查找 `chromium-1124/chrome-linux/chrome`；实测 Playwright 1.45.0 + 该 Chromium 的 CDP 兼容（简单页与 59 KB 真实报告 HTML 均成功，生成 PDF 字节数与用 Chromium 158 时一致）。
- `pkgs/teleagent/default.nix`：
  - 新增函数入参 `playwright-driver`，`let playwrightChromium = playwright-driver.components.chromium;`；
  - `installPhase` 新增 `$out/lib/playwright-browsers/chromium-1124/chrome-linux/chrome -> ${playwrightChromium}/chrome-linux64/chrome` 软链与 `chromium-1124/INSTALLATION_COMPLETE` 标记（目录在 `lib/teleagent` 之外，deb 目录树/基线保持逐字节一致）；
  - launcher 占位符新增 `@libstdcppPath@`（`${stdenv.cc.cc.lib}/lib`）、`@teleagentNode@`（`$out/lib/teleagent/resources/node/bin/node`）、`@playwrightBrowsersDir@`。
- `pkgs/teleagent/launcher.sh`（新增第 7、8 段，原有 1–6 段不变，均为“用户已设置则不覆盖”）：
  1. `LD_LIBRARY_PATH` 末尾追加 libstdc++ 目录（libglvnd 仍在最前，不影响 ANGLE）；
  2. `PLAYWRIGHT_NODEJS_PATH` → 包内 Node（v24.18.0，可运行 Playwright driver）；
  3. `PLAYWRIGHT_BROWSERS_PATH` → `$HOME/.cache/TeleAgent/playwright-browsers`（`XDG_CACHE_HOME` 遵循），启动时 `mkdir -p` 并 `ln -sfn` 指向包内 `chromium-1124`（该目录已有真实内容时保留不覆盖）。
  - 为什么不用只读 store 目录直接当 `PLAYWRIGHT_BROWSERS_PATH`：`playwright install chromium` 需要在 browsers 目录写 `__dirlock` / `.links`，只读目录会使 lockfile 重试挂住（实测 >3 分钟未返回）；改用可写缓存目录 + 标记后，`playwright install chromium` 跳过 160 MB Chromium 下载（`INSTALLATION_COMPLETE` 命中），仅首次下载 2.6 MB 的 ffmpeg（revision 1009）。

### 13.3 验证结果

| 项目 | 结果 |
| --- | --- |
| 构建 | `nix build .#teleagent` 34 s → `/nix/store/wirx7vax7s26pkwn4gq0c8k3bb3sz5jn-teleagent-3.3.0`（derivation `/nix/store/salbkiv0ijha073zcv5d90xhrzl9n4ps-teleagent-3.3.0.drv`，NAR `sha256-hi+ne+BQl5VnbXwOPwGbOyw0SKI4KLny+QIHnE+tvhg=`） |
| 静态检查 | `tests/static-check.sh` 10 项 PASS（基线 5510 项一致、非白名单 0 改动、ELF 25 个无宿主残留、占位符已替换） |
| 复现性 | `tests/repro-build.sh` PASS（1 m 28 s：在线/离线/干净目录重建 + `nix flake check --offline`） |
| 体积 | 闭包 2,101,498,168 字节（修复前 1,582,444,960，+519 MB）；`du` 1.2 GiB；`path-info -Sh` 2.0 GiB |
| 启动器环境 | 将 launcher 末尾 `exec` 临时换为 `env` 实测导出：`LD_LIBRARY_PATH`（libglvnd + gcc-lib 两段）、`PLAYWRIGHT_NODEJS_PATH`、`PLAYWRIGHT_BROWSERS_PATH=/home/test/.cache/TeleAgent/playwright-browsers`（自动创建 `chromium-1124` 软链） |
| 端到端（清空 `~/.html-convert-env` 与 `~/.cache/TeleAgent/playwright-browsers`） | 用 launcher 导出的环境执行 html-generator 的 `convert.sh --format pdf`（store 内脚本为 CRLF，临时 `tr -d '\r'` 到 /tmp 后运行）：32.7 s 完成；59 KB 报告 HTML → 369,409 字节、2 页 PDF（`pymupdf` 抽取第 1 页 408 字符正常）；日志显示 `playwright install chromium` 只下载了 ffmpeg（2.6 MB），未下载 Chromium |
| 测试机系统切换 | `sudo nixos-rebuild switch --offline` 20.9 s → `/run/current-system/sw/bin/teleagent` 指向 `wirx…`；在图形会话启动应用，窗口出现（`--password-store=basic`，停在登录页） |
| 应用环境传递 | 应用子进程（`chrome_crashpad_handler`）`/proc/<pid>/environ` 含全部三项（Electron 主进程非 dumpable，`/proc/<pid>/environ` 不可读） |
| Issue | Issue #1 已创建；提交信息 `Fixes #1` 关闭；已回写验证评论 |
| GitHub Actions CI | commit `66e6cf2`：`main` run 51283472135 **success**、`release/3.3` run 51283472760 **success**（云端构建 + 静态检查 + flake check） |

> 备注：测试机上原有的 3.3.0 应用实例（旧 `xdamimi…`）在验证时被结束并换为新包启动；应用停在登录页，需重新登录后才能在界面内复测。

> AI生成

## 14. 3.4.0 更新（2026-12-29）

### 14.1 上游与变化

- 官方 `TeleAgent-3.4.0-amd64.deb`（410,243,500 字节，sha256 `6c4c96a640165ce1b9466bd7fdc12c08cffadaf0f1824e90d01dc6c67a524460`，SRI `sha256-bEyWpkAWXOG5RmvX/cEsCM/62vDxgk6Q0B3GxnpSRGA=`）；CDN `https://cdn01.teleai.com.cn/packages/3.4.0/TeleAgent-3.4.0-amd64.deb` 可取，与用户提供的本地 `/home/test/TeleAgent-3.4.0-amd64.deb` 内容一致（sha256 相同）。
- 更新纪要（<https://www.teleai.com.cn/doc/YMP2z8La01W7T5qIHEww/vl1kQ5tUwikhl5urqiuD>）：上线 2026 年度报告（专属海报）、21 天提效打卡（桌面端 3.4.0+ / 网页 / 移动端 1.2.0+ 三端同步）、上下文管理入口优化（查看组成明细）；技能搜索（名称/描述/开发者，按相关度）与排行榜（开发者榜/飙升榜/实力榜）优化；上新 15 个专家（创新创业、课程准备、智慧芽专利与法务等）与 19 款连接器（天眼查、法大大睿契、189 邮箱等）。
- 包内对比 3.3.0：基线 5510 → 5528（+21 / -3）；新增 `html-generator/scripts/count_words.py`、`values.json`，`teleagent-assistant` 的 `rd-code/*`、`interactive-html-*` 参考与 `scenario-specs.md` 等；移除 `teleagent-assistant/modules/teleagent-self-repair/` 的 `SKILL.md` 与 `fix-proxy.{sh,ps1}`；大量技能脚本/参考资料更新；`app.asar` 273,496,734 字节（哈希 `b4a7bce4…`）；主程序 `teleagent` 220,934,632 字节；运行时不变（Electron 43.1.0 / Python 3.12.13 / Node 24.18.0）；`html-generator`/`pdf`/`docx` 依赖仍锁定 `playwright==1.45.0`，`convert.sh` 仅注释变化（仍为 CRLF），`chromium-1124` 映射继续有效。

### 14.2 执行与适配

- `scripts/update.sh 3.4.0`：
  - 第一次运行在 `sed` 步骤失败：SRI base64 中含 `/`，而脚本用 `/` 作 `sed` 分隔符（`unknown option to 's'`）；已把 `scripts/update.sh` 改为 `|` 分隔符后重跑成功（脚本按设计已回滚 default.nix 与基线）。
  - 更新 version / hash；生成 `tests/baseline-3.4.0.filelist`（5528 项：826 目录 / 4691 文件 / 11 软链）与 `tests/asar-3.4.0.sha256`（`b4a7bce4adc6ffb302e10b7ec193f136cf70161c300e0d23b4a3b2b812cefc05`）；构建、静态检查 10/10 PASS、`nix flake check --offline` PASS（1 m 7 s）。
  - 白名单 / autoPatchelf / 启动器无需改动（x86_64 ELF 25 个、白名单 11 个，T01/T20–T26 全部 PASS）。
- 分支与发布：开发分支 `dev/3.4`；合入 `main` 并新建 `release/3.4`、tag `v3.4.0`；`release/3.3` 归档（冻结于 `e80827f`，含 HTML→PDF 修复 #1；tag `v3.3.0` 保持修复前发布点）。

### 14.3 验证结果

| 项目 | 结果 |
| --- | --- |
| 构建 | `/nix/store/8sc6gk0zrawypx74952nsf57mksxrcw5-teleagent-3.4.0`（derivation `/nix/store/kqv9kg645wmz72qycrba4wsvpbz8bfci-teleagent-3.4.0.drv`，NAR `sha256-70WUuWpsjGsAn1q26yGtYO/AJqOXbTWYu/RIXXc5NaE=`） |
| 体积 | `du` 1.2 GiB；`path-info -Sh` 2.0 GiB；闭包 2,102,076,520 字节；`closure.zst`：`zstd -T0 -6` 771,093,832 字节、`zstd -T0 -19` 678,437,244 字节（本机实测，见第 15 节） |
| 静态检查 | 10 项 PASS（基线 5528 项一致、非白名单 0 改动、x86_64 ELF 25 个、白名单 11 个 ELF 被 patchelf、asar 未改动） |
| 复现性 | `tests/repro-build.sh` PASS（1 m 8 s：在线/离线/干净目录重建 + `nix flake check --offline`） |
| 测试机切换 | `nixos-rebuild switch --offline` 15.5 s → `/run/current-system/sw/bin/teleagent` 指向 3.4.0；应用（`--password-store=basic`）窗口出现（登录页）；crashpad 子进程 environ 含 `PLAYWRIGHT_NODEJS_PATH` / `PLAYWRIGHT_BROWSERS_PATH` / `LD_LIBRARY_PATH` |
| HTML→PDF 端到端 | 清空 `~/.html-convert-env` 后用 launcher 环境首次 `convert.sh --format pdf`（PIP_INDEX_URL 用 TUNA）20.3 s 成功：59 KB 报告 HTML → 369,410 字节、2 页 PDF（第 1 页文本 408 字符）；未下载 Chromium（复用缓存中的 ffmpeg-1009） |
| 附带发现 | 测试机 `~/.config/autostart/teleai-super-agent.desktop` 为 3.2.0 时代残留（应用内「开机自启」写入真实 store 路径，绕过包装脚本且升级后指向旧版本）；已清理并在 README/README_EN FAQ 增加说明 |
| GitHub Actions CI | `dev/3.4` run 52423521469、`main` run 52423818889、`release/3.4` run 52423819121 **success**（commit `04e1bda`：云端构建 + 静态检查 + flake check） |
| GitHub Release | [v3.4.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.4.0)（Release run 52423819821 **success**，published 2026-12-29T01:19:36Z）：云端 build-info 与本地锚点一致（OUT `8sc6gk0z…`、NAR `70WUuWps…`、CLOSURE_BYTES `2102076520`）；资产 `teleagent-3.4.0-x86_64-linux.closure.zst` 初版 771,083,474 B（`-6`），后以 `zstd -T0 -19` 重新导出为 **678,855,857 B**（sha256 `4f87741c…`；run 52434667961 success）及 static-check-report / rebuild-check / build-info / SHA256SUMS / baseline / asar |

### 14.4 备注

- 未改动任何既有 Release 与 tag（v3.2.0 / v3.3.0 保持原样）；v3.4.0 Release 由 tag 推送后的 `Release` 工作流在云端构建并发布，闭包资产后以 `zstd -T0 -19` 重新导出为 678,855,857 B（见第 15 节）。
- 后续若上游升级技能依赖的 playwright（超出 1.45.0 的 `chromium-1124`），需同步调整浏览器映射目录。

> AI生成

## 15. 体积评估与 Release 资产改用 zstd -19（2026-12-29）

### 15.1 同口径对比（3.4.0）

| 口径 | 官方 deb | 本仓库 Nix 包 |
| --- | --- | --- |
| 压缩文件 | 410,243,500 B（`data.tar.xz`，xz） | `closure.zst`：`-6` 771,083,474 B → `-19` 678,855,857 B（云端资产） |
| 未压缩内容 | 1,220,985 KiB（dpkg Installed-Size ≈ 1.22 GB） | 闭包 2,102,076,520 B（2.0 GiB）：app 本体 1,252,563,008 B + Nix 运行时依赖 429,087,456 B + playwright-chromium 420,426,056 B |

- app 本体与官方 deb 逐字节一致（基线 5528 项）；`du` 1.2 GiB。
- 多出的约 0.85 GB 未压缩内容 = ① Nix 系统库闭包 ~409 MB（gtk3 44 MB、systemd 51 MB、icu4c 41.6 MB、glibc 35.6 MB、iso-codes 23.7 MB、systemd-minimal 21.3 MB、xkeyboard-config 11 MB、hwdata 10.6 MB、gcc-lib 10.8 MB 等 153 个 store path；Debian 上由发行版系统库提供、不计入 deb）；② Playwright Chromium（约 420 MB，供 NixOS 离线 HTML→PDF；原 deb 是首次运行联网下载，不计入 deb）。
- 压缩算法差异：官方用 xz（压缩比 ≈3.0x），此前我们用 zstd -6。

### 15.2 压缩档位实测（3.4.0 闭包导出）

| 方式 | 大小 | 耗时（测试机 8 核） | 备注 |
| --- | --- | --- | --- |
| zstd -T0 -6（原） | 771,083,474 B（云端资产） | ~14 s | 原 release 资产 |
| zstd -T0 -19 | 678,855,857 B（云端）/ 678,437,244 B（本机） | ~5 min | **已采用**：−12%，解压命令仍为 `unzstd` |
| xz -T0 -6 | 645,834,148 B | ~4.5 min | −16%，但需把导入命令改为 `xz -d` |

### 15.3 改动与结果

- `.github/workflows/release.yml`：`zstd -T0 -6` → `zstd -T0 -19`（commit `2271138`）；原始需求为回应用户「闭包压缩资产约为 deb 包两倍」的体积疑问。
- 以 `workflow_dispatch tag=v3.4.0` 重跑 Release（run 52434667961 **success**，2026-12-29T02:47:28Z 更新资产）：`teleagent-3.4.0-x86_64-linux.closure.zst` 678,855,857 B，sha256 `4f87741c2d…`；`SHA256SUMS.txt` 已同步；Release 说明按最新文档更新。
- 文档同步：README/README_EN、CHANGELOG、docs/releases/3.4.0.md、docs/06 资产尺寸。
- 进一步可选项（未实施）：把 Playwright Chromium 拆为可选输出（默认闭包回到 ~1.68 GB / 压缩后约 0.54 GB 级），HTML→PDF 另装浏览器包；或继续用 xz 压缩资产（再多 −5% 左右）。当前选择保留「零联网开箱可用 PDF」。
