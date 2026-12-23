{ lib, stdenv, fetchurl, dpkg, cacert, autoPatchelfHook
, glib, gtk3, atk, at-spi2-atk, at-spi2-core, cairo, pango, gdk-pixbuf
, cups, dbus, expat, nspr, nss, libgbm, libGL, libglvnd, alsa-lib, udev
, libnotify, libsecret, libxkbcommon, util-linux, libxcrypt-legacy
, libX11, libXcomposite, libXdamage, libXext, libXfixes, libXrandr
, libXtst, libXt, libxcb
, playwright-driver
}:

let
  # HTML→PDF 等技能锁定 playwright==1.45.0，其期望的浏览器目录为 chromium-1124（127.0.6533.17）。
  # NixOS 无法直接执行 playwright install 下载的通用 Linux 二进制（stub-ld + 缺系统库），
  # 这里映射到 nixpkgs 的 Playwright Chromium（CDP 实测兼容；比整套系统 Chromium 闭包小得多）。
  playwrightChromium = playwright-driver.components.chromium;
in
stdenv.mkDerivation (finalAttrs: {
  pname = "teleagent";
  version = "3.3.0";

  src = fetchurl {
    url = "https://cdn01.teleai.com.cn/packages/${finalAttrs.version}/TeleAgent-${finalAttrs.version}-amd64.deb";
    hash = "sha256-fcCnnSyFJQaEN02ncJdY37kBF9Mft+9LWmZ/u6QoyBg=";
  };

  nativeBuildInputs = [ dpkg autoPatchelfHook ];

  # 运行时库依赖（由 autoPatchelf 解析 DT_NEEDED；随包 GL/Vulkan/ffmpeg 不在此列）
  buildInputs = [
    glib gtk3 atk at-spi2-atk at-spi2-core cairo pango gdk-pixbuf
    cups dbus expat nspr nss libgbm libGL libglvnd alsa-lib udev
    libxkbcommon util-linux libxcrypt-legacy
    libX11 libXcomposite libXdamage libXext libXfixes libXrandr
    libXtst libXt libxcb
    stdenv.cc.cc.lib
  ];

  # 通过 rpath 提供的 dlopen 目标（Electron 运行期按 soname 加载，不在 DT_NEEDED 中）
  runtimeDependencies = [ libsecret libnotify libGL ];

  # 原样保留 deb 内容：关闭 stdenv fixup 的自动 strip / patchShebangs / patchELF。
  #  - strip 会改动全部 ELF，破坏与官方二进制的逐字节对应（并可能影响 Electron）；
  #  - patchShebangs 会把 123 处捆绑脚本 shebang 改写为 store 路径，偏离官方内核；
  #  - patchELF（shrink-rpath）会改写带 RPATH 的 4 个 ELF（teleagent/python3.12/libtcl9*.so）。
  # ELF 仅由下方 postFixup 的白名单 autoPatchelf 定点修改；包装脚本单独显式 patchShebangs。
  dontStrip = true;
  dontPatchShebangs = true;
  dontPatchELF = true;
  dontAutoPatchelf = true;

  # 白名单 patchelf：只处理 x86_64 目标 ELF；随包 libEGL/libGLESv2/libvulkan/libffmpeg、
  # 静态 rg、外架构预编译件（arm64/loong64 rg、arm64/loong64 uiohook/pty）保持原样。
  autoPatchelfFlags = [ "--preserve-origin" ];

  unpackPhase = ''
    runHook preUnpack
    mkdir source
    dpkg-deb -x "$src" source
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib/teleagent" "$out/bin" "$out/share"

    # 应用目录树：与 /opt/TeleAgent 同构；app.asar 零改动
    cp -a source/opt/TeleAgent/. "$out/lib/teleagent/"

    # 图标（hicolor 16..512）
    mkdir -p "$out/share/icons"
    cp -a source/usr/share/icons/hicolor "$out/share/icons/"

    # 桌面入口（Exec 指向 Nix 包装脚本）
    install -Dm644 ${./teleagent.desktop} "$out/share/applications/teleagent.desktop"
    substituteInPlace "$out/share/applications/teleagent.desktop" \
      --replace-fail "@out@" "$out"

    # 启动包装脚本（移植 deb postinst 的 launcher 逻辑）
    install -Dm755 ${./launcher.sh} "$out/bin/teleagent"
    substituteInPlace "$out/bin/teleagent" \
      --replace-fail "@teleagentBin@" "$out/lib/teleagent/teleagent" \
      --replace-fail "@cacertPath@" "${cacert}" \
      --replace-fail "@libglPath@" "${libGL}/lib" \
      --replace-fail "@libstdcppPath@" "${stdenv.cc.cc.lib}/lib" \
      --replace-fail "@teleagentNode@" "$out/lib/teleagent/resources/node/bin/node" \
      --replace-fail "@playwrightBrowsersDir@" "$out/lib/playwright-browsers"
    patchShebangs "$out/bin/teleagent"

    # Playwright 浏览器映射目录（放在 lib/teleagent 之外，保持 deb 目录树与基线逐字节一致）
    install -d "$out/lib/playwright-browsers/chromium-1124/chrome-linux"
    ln -s "${playwrightChromium}/chrome-linux64/chrome" \
      "$out/lib/playwright-browsers/chromium-1124/chrome-linux/chrome"
    : > "$out/lib/playwright-browsers/chromium-1124/INSTALLATION_COMPLETE"

    runHook postInstall
  '';

  postFixup = ''
    # 让 autoPatchelf 能解析同目录/捆绑库（$ORIGIN 由 --preserve-origin 保留）
    addAutoPatchelfSearchPath \
      "$out/lib/teleagent" \
      "$out/lib/teleagent/resources/python/lib" \
      "$out/lib/teleagent/resources/python/lib/thread3.0.4" \
      "$out/lib/teleagent/resources/python/lib/itcl4.3.5"

    autoPatchelf \
      "$out/lib/teleagent/teleagent" \
      "$out/lib/teleagent/chrome-sandbox" \
      "$out/lib/teleagent/chrome_crashpad_handler" \
      "$out/lib/teleagent/resources/node/bin/node" \
      "$out/lib/teleagent/resources/python/bin/python3.12" \
      "$out/lib/teleagent/resources/python/lib/libpython3.12.so.1.0" \
      "$out/lib/teleagent/resources/python/lib/libtcl9.0.so" \
      "$out/lib/teleagent/resources/python/lib/libtcl9tk9.0.so" \
      "$out/lib/teleagent/resources/python/lib/thread3.0.4/libtcl9thread3.0.4.so" \
      "$out/lib/teleagent/resources/python/lib/itcl4.3.5/libtcl9itcl4.3.5.so" \
      "$out/lib/teleagent/resources/python/lib/python3.12/lib-dynload/_crypt.cpython-312-x86_64-linux-gnu.so" \
      "$out/lib/teleagent/resources/python/lib/python3.12/lib-dynload/_tkinter.cpython-312-x86_64-linux-gnu.so" \
      "$out/lib/teleagent/resources/python/lib/python3.12/lib-dynload/_dbm.cpython-312-x86_64-linux-gnu.so" \
      "$out/lib/teleagent/resources/app.asar.unpacked/node_modules/uiohook-napi/prebuilds/linux-x64/uiohook-napi.node" \
      "$out/lib/teleagent/resources/app.asar.unpacked/node_modules/node-pty/prebuilds/linux-x64/pty.node"

    # 捆绑 tcl 库原 RPATH 为构建机陈旧路径 /tools/deps/lib；其依赖仅 libc/libdl/libm/libpthread，
    # autoPatchelf 无需为其生成 rpath，这里显式清掉陈旧 RPATH（$ORIGIN 指向的本地库由加载方解析）
    patchelf --remove-rpath \
      "$out/lib/teleagent/resources/python/lib/libtcl9.0.so" \
      "$out/lib/teleagent/resources/python/lib/libtcl9tk9.0.so"
  '';

  meta = {
    description = "TeleAgent 星辰超级智能体桌面版";
    homepage = "https://teleai.com.cn";
    license = lib.licenses.unfree; # License: unknown（商业闭源，仅私有使用）
    platforms = [ "x86_64-linux" ];
    mainProgram = "teleagent";
  };
})