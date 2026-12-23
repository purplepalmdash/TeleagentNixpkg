#!/usr/bin/env bash
# TeleAgent Nix 包静态检查（对应验证计划 T20–T26、T01）
# 用法: static-check.sh [OUT] [BASELINE]
# 依赖: bash、coreutils(md5sum/sha256sum)、patchelf、readelf（后两者未在 PATH 时自动在 /nix/store 中查找）
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out=$(readlink -f "${1:-result}")
pkg_version=$(sed -n 's/^[[:space:]]*version = "\([^"]*\)";/\1/p' "$here/../pkgs/teleagent/default.nix" | head -1)
base=${2:-"$here/baseline-${pkg_version}.filelist"}
root="$out/lib/teleagent"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0
pass() { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; fail=1; }

resolve_tool() {
  # $1 = 环境变量名（可被调用方覆盖），$2 = 可执行文件名
  local var=$1 name=$2 v
  v=${!var:-}
  if [ -n "$v" ] && [ -x "$v" ]; then printf '%s' "$v"; return; fi
  v=$(command -v "$name" 2>/dev/null || true)
  if [ -n "$v" ] && [ -x "$v" ]; then printf '%s' "$v"; return; fi
  find /nix/store -maxdepth 4 -type f -name "$name" -path '*/bin/*' 2>/dev/null | head -1
}
PATCHELF=$(resolve_tool PATCHELF patchelf)
READELF=$(resolve_tool READELF readelf)
if [ ! -x "${PATCHELF:-}" ] || [ ! -x "${READELF:-}" ]; then
  echo "FAIL  找不到 patchelf/readelf（PATCHELF=${PATCHELF:-} READELF=${READELF:-}）"
  exit 2
fi
echo "== static-check: OUT=$out"
echo "   tools: patchelf=$PATCHELF readelf=$READELF"

if [ ! -d "$root" ]; then
  echo "FAIL  缺少 $root"
  exit 2
fi

# 白名单：允许被 patchelf 修改的 x86_64 ELF（与 pkgs/teleagent/default.nix postFixup 一致）
whitelist=(
  teleagent
  chrome-sandbox
  chrome_crashpad_handler
  resources/node/bin/node
  resources/python/bin/python3.12
  resources/python/lib/libpython3.12.so.1.0
  resources/python/lib/libtcl9.0.so
  resources/python/lib/libtcl9tk9.0.so
  resources/python/lib/thread3.0.4/libtcl9thread3.0.4.so
  resources/python/lib/itcl4.3.5/libtcl9itcl4.3.5.so
  resources/python/lib/python3.12/lib-dynload/_crypt.cpython-312-x86_64-linux-gnu.so
  resources/python/lib/python3.12/lib-dynload/_tkinter.cpython-312-x86_64-linux-gnu.so
  resources/python/lib/python3.12/lib-dynload/_dbm.cpython-312-x86_64-linux-gnu.so
  resources/app.asar.unpacked/node_modules/uiohook-napi/prebuilds/linux-x64/uiohook-napi.node
  resources/app.asar.unpacked/node_modules/node-pty/prebuilds/linux-x64/pty.node
)
is_whitelisted() {
  local x=$1 w
  for w in "${whitelist[@]}"; do [ "$w" = "$x" ] && return 0; done
  return 1
}

# GLIBC lib 目录（由 teleagent 解释器推导，用于解析 libc.so.6 等）
interp_main=$("$PATCHELF" --print-interpreter "$root/teleagent" 2>/dev/null || true)
GLIBC_LIB=$(dirname "$interp_main")
echo "   glibc lib dir: $GLIBC_LIB"

# ---------- 1) 白名单 ELF：解释器 / RPATH / 依赖可解析 ----------
missing=0
unresolved=0
rp_bad=0
interp_bad=0
for rel in "${whitelist[@]}"; do
  f="$root/$rel"
  if [ ! -f "$f" ]; then bad "白名单文件缺失: $rel"; continue; fi
  interp=$("$PATCHELF" --print-interpreter "$f" 2>/dev/null || true)
  if [ -n "$interp" ]; then
    case "$interp" in
      /nix/store/*/lib/ld-linux-x86-64.so.2) [ -x "$interp" ] || { interp_bad=1; echo "  bad interp: $rel -> $interp (missing)"; } ;;
      *) interp_bad=1; echo "  bad interp: $rel -> $interp" ;;
    esac
  else
    case "$rel" in
      teleagent|chrome-sandbox|chrome_crashpad_handler|resources/node/bin/node|resources/python/bin/python3.12)
        interp_bad=1; echo "  missing interp: $rel" ;;
    esac
  fi

  rpath=$("$PATCHELF" --print-rpath "$f" 2>/dev/null || true)
  case "$rpath" in
    */opt/*|*/usr/*|*/tools/*|/lib/*|/lib64/*) rp_bad=1; echo "  bad rpath: $rel -> $rpath" ;;
  esac
  case "$rel" in
    teleagent|resources/python/bin/python3.12)
      case ":$rpath:" in *':$ORIGIN'*) ;; *) rp_bad=1; echo "  missing \$ORIGIN in rpath: $rel -> $rpath" ;; esac ;;
  esac

  # 解析 NEEDED：在展开 $ORIGIN 后的 rpath 目录 + glibc 目录 + 捆绑 python/lib 中查找
  dir="$root/$(dirname "$rel")"
  search=("$dir" "$GLIBC_LIB" "$root/resources/python/lib")
  IFS=':' read -r -a rps <<< "$rpath"
  for p in "${rps[@]}"; do
    [ -n "$p" ] || continue
    p=${p//\$ORIGIN/$dir}
    search+=("$p")
  done
  while IFS= read -r need; do
    [ -n "$need" ] || continue
    case "$need" in
      /nix/store/*) resolved=1; [ -e "$need" ] || resolved=0 ;;
      */*) echo "  unresolved path-like NEEDED: $rel -> $need"; unresolved=1; continue ;;
      *) resolved=0
         for d in "${search[@]}"; do [ -e "$d/$need" ] && { resolved=1; break; }; done ;;
    esac
    if [ "$resolved" != 1 ]; then
      echo "  unresolved NEEDED: $rel -> $need"
      unresolved=1
    fi
  done < <("$PATCHELF" --print-needed "$f" 2>/dev/null)
done
[ "$interp_bad" = 0 ] && pass "T20 白名单 ELF 解释器均为 Nix store glibc 路径（5 个可执行文件）" || bad "T20 ELF 解释器存在非 Nix 路径/缺失"
[ "$rp_bad" = 0 ] && pass "T22 白名单 ELF RPATH 无 /opt /usr /tools 等宿主路径，teleagent/python3.12 保留 \$ORIGIN" || bad "T22 RPATH 检查失败"
[ "$unresolved" = 0 ] && pass "T21 白名单 ELF 全部 NEEDED 可解析（rpath/glibc/捆绑库）" || bad "T21 存在无法解析的 NEEDED"

# ---------- 2) 全树 x86_64 ELF 扫描：无残留宿主解释器/RPATH ----------
: > "$work/elf_x86.list"
while IFS= read -r -d '' f; do
  hdr=$("$READELF" -h "$f" 2>/dev/null || true)
  case "$hdr" in *'Advanced Micro Devices X86-64'*) echo "${f#$root/}" >> "$work/elf_x86.list" ;; esac
done < <(find "$root" -type f -print0)
elf_scan_bad=0
while IFS= read -r rel; do
  [ -n "$rel" ] || continue
  f="$root/$rel"
  i=$("$PATCHELF" --print-interpreter "$f" 2>/dev/null || true)
  if [ -n "$i" ]; then
    case "$i" in /nix/store/*) ;; *) echo "  residual interp: $rel -> $i"; elf_scan_bad=1 ;; esac
  fi
  r=$("$PATCHELF" --print-rpath "$f" 2>/dev/null || true)
  case "$r" in *'/opt/'*|*'/usr/'*|*'/tools/'*) echo "  residual rpath: $rel -> $r"; elf_scan_bad=1 ;; esac
done < "$work/elf_x86.list"
n_x86=$(wc -l < "$work/elf_x86.list")
[ "$elf_scan_bad" = 0 ] && pass "T20/T22 全树 x86_64 ELF 扫描（${n_x86} 个）：无宿主解释器/宿主 RPATH 残留" || bad "T20/T22 全树 ELF 扫描发现残留"

# ---------- 3) app.asar 未改动 ----------
base_tag=$(basename "$base" .filelist); base_tag=${base_tag#baseline-}
asar_expected_file="$here/asar-${base_tag}.sha256"
asar_sha=$(sha256sum "$root/resources/app.asar" 2>/dev/null | awk '{print $1}')
expected_asar=""
if [ -f "$asar_expected_file" ]; then expected_asar=$(awk '{print $1}' "$asar_expected_file"); fi
if [ -z "$expected_asar" ]; then
  bad "T01 缺少 $asar_expected_file（请用 tests/gen-baseline.sh <deb> <version> 重新生成基线/元数据）"
elif [ "$asar_sha" = "$expected_asar" ]; then
  pass "T01 app.asar sha256 与官方 deb 一致（$asar_sha）"
else
  bad "T01 app.asar sha256 不一致: 实际 $asar_sha 期望 $expected_asar"
fi

# ---------- 4) 桌面入口 / 图标 / 包装脚本 ----------
desk="$out/share/applications/teleagent.desktop"
desk_ok=1
for pat in "^Exec=$out/bin/teleagent %U$" '^Icon=teleagent$' '^StartupWMClass=teleagent$' '^MimeType=x-scheme-handler/teleai-cowork;$' '^Name=TeleAgent$'; do
  grep -Eq "$pat" "$desk" 2>/dev/null || { echo "  desktop missing: $pat"; desk_ok=0; }
done
[ "$desk_ok" = 1 ] && pass "T24 desktop 文件字段齐全（Exec 指向包装脚本）" || bad "T24 desktop 文件字段缺失"
icon_missing=0
for size in 16 24 32 48 64 96 128 256 512; do
  [ -f "$out/share/icons/hicolor/${size}x${size}/apps/teleagent.png" ] || { echo "  missing icon ${size}x${size}"; icon_missing=1; }
done
[ "$icon_missing" = 0 ] && pass "T25 hicolor 图标 9 档齐全（16..512）" || bad "T25 图标缺失"

wrap="$out/bin/teleagent"
wrap_ok=1
[ -x "$wrap" ] || { echo "  launcher not executable"; wrap_ok=0; }
grep -q '@[A-Za-z][A-Za-z0-9_]*@' "$wrap" && { echo "  launcher 存在未替换占位符: $(grep -o '@[A-Za-z][A-Za-z0-9_]*@' "$wrap" | tr '\n' ' ')"; wrap_ok=0; }
appbin=$(sed -n "s/^APP_BIN='\(.*\)'$/\1/p" "$wrap" | head -1)
[ -n "$appbin" ] && [ -e "$appbin" ] || { echo "  launcher APP_BIN 无效: ${appbin:-<empty>}"; wrap_ok=0; }
certfile=$(sed -n "s/^CACERT_FILE='\(.*\)'$/\1/p" "$wrap" | head -1)
[ -n "$certfile" ] && [ -r "$certfile" ] || { echo "  launcher CACERT_FILE 无效: ${certfile:-<empty>}"; wrap_ok=0; }
[ "$wrap_ok" = 1 ] && pass "T26 包装脚本可执行、占位符已替换、APP_BIN/CACERT_FILE 存在" || bad "T26 包装脚本检查失败"

# ---------- 5) 相对 deb 基线：类型/权限/软链不变，md5 变化仅限白名单 ----------
cb=$(bash "$here/compare-baseline.sh" "$out" "$base" 2>&1 || true)
base_ok=1
echo "$cb" | grep -q '^PASS  meta' || { echo "$cb" | grep -E '^FAIL  meta' ; base_ok=0; }
echo "$cb" | grep -q '^PASS  软链目标' || { echo "$cb" | grep -E '^FAIL  软链目标'; base_ok=0; }
[ "$base_ok" = 1 ] && pass "T23 类型/路径/可执行位/软链目标与 deb 基线一致（$(wc -l < "$base") 项）" || bad "T23 树结构偏离基线"

changed=0; unexpected=0
awk -F'|' '$1=="f" && $5!="-"{print $5"  "$4}' "$base" > "$work/base.md5"
while IFS= read -r line; do
  case "$line" in
    *': FAILED') rel=${line%': FAILED'}
      if is_whitelisted "$rel"; then changed=$((changed+1)); else unexpected=$((unexpected+1)); [ "$unexpected" -le 10 ] && echo "  unexpected md5 change: $rel"; fi ;;
  esac
done < <(cd "$root" && md5sum -c --quiet "$work/base.md5" 2>&1)
if [ "$unexpected" = 0 ]; then
  pass "T23 基线 md5：非白名单文件 0 改动；白名单内实际被 patchelf 改动 ${changed} 个 ELF"
else
  bad "T23 基线 md5：存在白名单外改动 ${unexpected} 个文件"
fi
[ "$changed" = 0 ] && bad "T23 白名单 ELF 改动数为 0，patchelf 似乎未生效"

if [ "$fail" = 0 ]; then
  echo "RESULT: PASS"
else
  echo "RESULT: FAIL"
fi
exit "$fail"