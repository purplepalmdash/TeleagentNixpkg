#!/usr/bin/env bash
# 从 deb 生成 tests/baseline-<version>.filelist（格式：type|mode|size|relpath|md5）
# 用法: tests/gen-baseline.sh <deb路径> <version>
# 依赖: dpkg-deb、tar、awk、gzip；未在 PATH 时尝试用本项目 flake 锁定的 nixpkgs 取 dpkg（或设 DPKG_DEB）
set -euo pipefail

deb=${1:?usage: gen-baseline.sh DEB VERSION}
version=${2:?usage: gen-baseline.sh DEB VERSION}
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
out="$here/baseline-${version}.filelist"

DPKG=${DPKG_DEB:-}
if [ -z "$DPKG" ] || [ ! -x "$DPKG" ]; then
  DPKG=$(command -v dpkg-deb 2>/dev/null || true)
fi
if [ -z "$DPKG" ]; then
  dpkg_out=$(cd "$repo" && nix build --no-link --print-out-paths --impure --expr \
    'let f = builtins.getFlake (toString ./.); p = f.inputs.nixpkgs.legacyPackages.x86_64-linux; in p.dpkg' 2>/dev/null | tail -1) || true
  if [ -n "${dpkg_out:-}" ] && [ -x "$dpkg_out/bin/dpkg-deb" ]; then
    DPKG="$dpkg_out/bin/dpkg-deb"
  fi
fi
if [ -z "$DPKG" ] || [ ! -x "$DPKG" ]; then
  echo "gen-baseline: 找不到 dpkg-deb（可设置 DPKG_DEB=/path/to/dpkg-deb 或安装 dpkg）" >&2
  exit 2
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

"$DPKG" -c "$deb" > "$tmp/list"
"$DPKG" -e "$deb" "$tmp/ctrl"
if [ -f "$tmp/ctrl/md5sums" ]; then
  # md5sums 行: "<md5>  <path>"（path 无空格；若出现空格按 $2 起拼回）
  awk '{p=$2; for (i=3; i<=NF; i++) p=p" "$i; print p"|"$1}' "$tmp/ctrl/md5sums" > "$tmp/md5map"
else
  : > "$tmp/md5map"
fi

awk '
  FILENAME == ARGV[1] {
    split($0, a, "|"); md5[a[1]] = a[2]; next
  }
  {
    mode = $1; size = $3; path = $6
    for (i = 7; i <= NF; i++) path = path " " $i
    if (path !~ /^\.\/opt\/TeleAgent(\/|$)/) next
    typ = substr(mode, 1, 1)
    if (typ != "d" && typ != "l") typ = "f"
    p = path; sub(/^\.\//, "", p)                 # opt/TeleAgent/...
    rel = substr(p, length("opt/TeleAgent") + 1); sub(/^\//, "", rel)
    if (rel == "") rel = "."
    md = (typ == "f" && (p in md5)) ? md5[p] : "-"
    print typ "|" mode "|" size "|" rel "|" md
  }
' "$tmp/md5map" "$tmp/list" > "$out"

# 同时记录官方 app.asar 的 sha256（static-check T01 用，随版本自动生成）
asar_sha=$("$DPKG" --fsys-tarfile "$deb" | tar -xO ./opt/TeleAgent/resources/app.asar | sha256sum | awk '{print $1}')
asar_file="$here/asar-${version}.sha256"
printf '%s  app.asar\n' "$asar_sha" > "$asar_file"

echo "gen-baseline: wrote $out ($(wc -l < "$out") entries)"
echo "gen-baseline: wrote $asar_file ($asar_sha)"