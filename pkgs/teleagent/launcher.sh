#!/bin/sh
# TeleAgent 启动包装脚本（Nix 版本）
#
# 替代 deb postinst 生成 /opt/TeleAgent/teleagent-launcher 的逻辑：
#  1. Wayland 会话强制 --ozone-platform=x11（fcitx4 输入法与 GTK 模态文件对话框兼容）
#  2. 根据 XMODIFIERS / QT_IM_MODULE 补齐 GTK_IM_MODULE
#  3. 注入 CA 证书路径（捆绑 Python/OpenSSL 使用系统 CA）
#  4. 无可用 user namespace 沙箱时回退 --no-sandbox（Nix store 内无法保留 setuid chrome-sandbox）
#  5. 把 libglvnd 的 lib 目录加入 LD_LIBRARY_PATH，修复 ANGLE 子进程 dlopen("libGL.so.1") 失败
#  6. 启动前把 ~/.config/TeleAgent 下已拷贝的只读文件恢复属主可写（Nix store 0555/0444 被应用原样拷贝，
#     否则后续启动插件/工具同步 unlink 覆盖时报 EACCES）
# 占位符由 Nix 构建期 substituteInPlace 注入。

APP_BIN='@teleagentBin@'
CACERT_FILE='@cacertPath@/etc/ssl/certs/ca-bundle.crt'
GL_LIB_DIR='@libglPath@'

# 由启动器进入（与官方 launcher 行为保持一致，供应用内诊断使用）
export TELEAGENT_LAUNCHER_USED=1
export TELEAGENT_OZONE_REASON=default

# 1) Wayland -> XWayland 兼容判断（与 deb postinst 逐条对应）
explicit_ozone=0
for launch_arg in "$@"; do
    case "$launch_arg" in
        --) break ;;
        --ozone-platform|--ozone-platform=*) explicit_ozone=1; break ;;
    esac
done

session_type=$(printf '%s' "${XDG_SESSION_TYPE:-}" | tr 'A-Z' 'a-z')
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

# 2) GTK 输入法模块：已设值一律尊重；只识别 fcitx/fcitx5/ibus（与官方逻辑一致）
if [ -z "${GTK_IM_MODULE:-}" ]; then
    case "${XMODIFIERS:-}" in
        *@im=fcitx*) export GTK_IM_MODULE=fcitx ;;
        *@im=ibus*) export GTK_IM_MODULE=ibus ;;
        *)
            case "${QT_IM_MODULE:-}" in
                fcitx*) export GTK_IM_MODULE=fcitx ;;
                ibus) export GTK_IM_MODULE=ibus ;;
            esac
            ;;
    esac
fi

# 3) CA 证书（独立于用户环境，不覆盖用户显式设置）
if [ -z "${SSL_CERT_FILE:-}" ] && [ -r "$CACERT_FILE" ]; then
    export SSL_CERT_FILE="$CACERT_FILE"
fi
if [ -z "${NIX_SSL_CERT_FILE:-}" ] && [ -r "$CACERT_FILE" ]; then
    export NIX_SSL_CERT_FILE="$CACERT_FILE"
fi

# 4) GPU/ANGLE：Electron 的 ANGLE 在子进程里 dlopen("libGL.so.1")，仅靠主程序 RPATH 未能找到；
#    将 libglvnd 的 lib 目录前置到 LD_LIBRARY_PATH（已包含则不重复），避免 GPU 进程初始化失败回退。
if [ -d "$GL_LIB_DIR" ]; then
    case ":${LD_LIBRARY_PATH:-}:" in
        *":$GL_LIB_DIR:"*) ;;
        *) export LD_LIBRARY_PATH="$GL_LIB_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
    esac
fi

# 5) 沙箱策略（Nix store 无法保留 setuid root 的 chrome-sandbox）
#    默认依赖非特权 user namespace；检测到内核/AppArmor 明确禁用时回退 --no-sandbox。
sandbox_args=""
if [ "${TELEAGENT_NO_SANDBOX:-}" = 1 ]; then
    sandbox_args="--no-sandbox"
elif [ "${TELEAGENT_FORCE_SANDBOX:-}" != 1 ]; then
    userns_disabled=0
    if [ -r /proc/sys/kernel/unprivileged_userns_clone ]; then
        [ "$(cat /proc/sys/kernel/unprivileged_userns_clone)" = 0 ] && userns_disabled=1
    fi
    if [ -r /proc/sys/kernel/apparmor_restrict_unprivileged_userns ]; then
        [ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns)" = 1 ] && userns_disabled=1
    fi
    if [ "$userns_disabled" = 1 ]; then
        sandbox_args="--no-sandbox"
        echo "TeleAgent: 非特权 user namespace 不可用，已回退 --no-sandbox（可设 TELEAGENT_FORCE_SANDBOX=1 覆盖）" >&2
    fi
fi

# 6) 修复 Nix store 只读权限拷贝：应用首次启动会把 resources/{plugins,tools} 按 store 权限
#    （目录 0555 / 文件 0444）复制到用户配置目录，后续启动同步插件时 unlink/覆盖会 EACCES。
#    启动前把已有用户配置目录恢复为属主可写（只加 u+w，不改其他权限位）。
USER_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/TeleAgent"
if [ -d "$USER_CFG_DIR" ]; then
    chmod -R u+w "$USER_CFG_DIR" 2>/dev/null || true
fi

# shellcheck disable=SC2086
exec "$APP_BIN" $sandbox_args "$@"
