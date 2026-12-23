#!/usr/bin/env bash
# 将 Nix 输出中的 lib/teleagent 目录树与 deb 基线逐项比对（门禁 G1 / 验证项 T23）
# 用法: compare-baseline.sh [OUT] [BASELINE]
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$(readlink -f result)}
pkg_version=$(sed -n 's/^[[:space:]]*version = "\([^"]*\)";/\1/p' "$here/../pkgs/teleagent/default.nix" | head -1)
base=${2:-"$here/baseline-${pkg_version}.filelist"}
root="$out/lib/teleagent"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0

echo "== compare-baseline: OUT=$out"
echo "   baseline=$base"

if [ ! -d "$root" ]; then
  echo "FAIL: 缺少目录 $root"
  exit 2
fi

# 1) 类型 / 路径 / 可执行位（Nix store 会把目录/文件统一为只读权限，故不逐位比对写权限）
find "$root" -printf '%y|%M|%P\n' | awk -F'|' '
  $1 == "l" { print "l|-|" $3; next }
  { p = ($3 == "") ? "." : $3; x = (substr($2, 4, 1) == "x") ? "x" : "-"; print $1 "|" x "|" p }
' | sort > "$work/actual.meta"
awk -F'|' '
  $1 == "l" { split($4, a, " -> "); print "l|-|" a[1]; next }
  { p = $4; sub(/\/$/, "", p); x = (substr($2, 4, 1) == "x") ? "x" : "-"; print $1 "|" x "|" p }
' "$base" | sort > "$work/base.meta"
if diff -u "$work/base.meta" "$work/actual.meta" > "$work/meta.diff"; then
  echo "PASS  meta 类型/路径/可执行位（$(wc -l < "$work/base.meta") 项）"
else
  echo "FAIL  meta 类型/路径/可执行位（差异 $(grep -c '^[+-][^+-]' "$work/meta.diff") 行，前 20 行）:"
  head -20 "$work/meta.diff"
  fail=1
fi

# 2) 软链目标
awk -F'|' '$1 == "l" { split($4, a, " -> "); print a[1] "|" a[2] }' "$base" | sort > "$work/base.links"
find "$root" -type l -printf '%P|%l\n' | sort > "$work/actual.links"
if diff -u "$work/base.links" "$work/actual.links" > "$work/links.diff"; then
  echo "PASS  软链目标（$(wc -l < "$work/base.links") 条）"
else
  echo "FAIL  软链目标:"; cat "$work/links.diff"; fail=1
fi

# 3) 文件 md5
awk -F'|' '$1 == "f" && $5 != "-" { print $5 "  " $4 }' "$base" > "$work/base.md5"
if (cd "$root" && md5sum -c "$work/base.md5" --quiet > "$work/md5.out" 2>&1); then
  echo "PASS  md5（$(wc -l < "$work/base.md5") 个文件）"
else
  echo "FAIL  md5（不一致文件 $(grep -c 'FAILED$' "$work/md5.out") 个，前 20 行）:"; head -20 "$work/md5.out"; fail=1
fi

# 4) 分类计数
echo "INFO  counts actual(d/f/l)=$(find "$root" -type d | wc -l)/$(find "$root" -type f | wc -l)/$(find "$root" -type l | wc -l) baseline(d/f/l)=$(awk -F'|' '$1=="d"' "$base" | wc -l)/$(awk -F'|' '$1=="f"' "$base" | wc -l)/$(awk -F'|' '$1=="l"' "$base" | wc -l)"

if [ "$fail" = 0 ]; then
  echo "RESULT: PASS"
else
  echo "RESULT: FAIL"
fi
exit "$fail"