#!/usr/bin/env bash
# 构建可复现性 + 离线重建检查（Phase 3 / 验证计划 T11、T12、T13）
# 用法: tests/repro-build.sh
# 说明: 需在仓库根目录（含 flake.nix）运行；要求当前机器的 nix 已能解析该 flake（依赖已缓存）。
set -uo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"
fail=0
pass() { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; fail=1; }
section() { echo; echo "==== $* ===="; }

section "0) 基线产物"
out=$(nix build .#teleagent --no-link --print-out-paths 2>/dev/null) || { echo "FAIL  初始 nix build 失败"; exit 1; }
nar_before=$(nix hash path "$out")
echo "out=$out"
echo "narHash(before)=$nar_before"

section "1) 在线重建比对（nix build .#teleagent --rebuild）"
if nix build .#teleagent --rebuild --no-link 2>&1 | tail -5; then
  rc=${PIPESTATUS[0]}
else
  rc=${PIPESTATUS[0]}
fi
if [ "$rc" = 0 ]; then
  out2=$(nix build .#teleagent --no-link --print-out-paths 2>/dev/null)
  nar2=$(nix hash path "$out2")
  if [ "$out2" = "$out" ] && [ "$nar2" = "$nar_before" ]; then
    pass "T11 在线 --rebuild 通过，产物路径与 NAR 哈希不变（$nar2）"
  else
    bad "T11 在线重建后产物/哈希变化：out2=$out2 nar=$nar2"
  fi
else
  bad "T11 在线 --rebuild 失败（rc=$rc）"
fi

section "2) 离线重建比对（--offline --rebuild）"
nix build .#teleagent --rebuild --offline --no-link 2>&1 | tail -5
rc=${PIPESTATUS[0]}
if [ "$rc" = 0 ]; then
  out3=$(nix build .#teleagent --no-link --print-out-paths 2>/dev/null)
  nar3=$(nix hash path "$out3")
  if [ "$out3" = "$out" ] && [ "$nar3" = "$nar_before" ]; then
    pass "T13 离线 --rebuild 通过（无需网络/替代源），产物与 NAR 哈希不变"
  else
    bad "T13 离线重建后产物/哈希变化：out3=$out3 nar=$nar3"
  fi
else
  bad "T13 离线 --rebuild 失败（rc=$rc）"
fi

section "3) 干净目录离线重建（复制 flake 文件到临时目录，不带 result 与缓存产物链接）"
tmp=$(mktemp -d)
cp -a flake.nix flake.lock pkgs tests "$tmp"/
out4=$(cd "$tmp" && nix build .#teleagent --rebuild --offline --no-link --print-out-paths 2>/dev/null)
rc=$?
out4=$(printf '%s\n' "$out4" | tail -1)
if [ "$rc" = 0 ] && [ "$out4" = "$out" ]; then
  pass "T13 干净目录离线重建通过，产物路径一致"
else
  bad "T13 干净目录离线重建失败（rc=$rc out4=${out4:-<empty>}）"
fi
rm -rf "$tmp"

section "4) nix flake check --offline 与 checks 离线重建"
nix flake check --offline 2>&1 | tail -4
rc=${PIPESTATUS[0]}
if [ "$rc" = 0 ]; then pass "T12 nix flake check --offline 通过"; else bad "T12 nix flake check --offline 失败（rc=$rc）"; fi

check_out=$(nix build .#checks.x86_64-linux.static-check --rebuild --offline --no-link --print-out-paths 2>/dev/null)
rc=$?
check_out=$(printf '%s\n' "$check_out" | tail -1)
if [ "$rc" = 0 ] && [ -n "$check_out" ] && [ -f "$check_out/report.txt" ]; then
  tail -1 "$check_out/report.txt"
  pass "T12 checks.x86_64-linux.static-check 离线 --rebuild 通过（$check_out）"
else
  bad "T12 checks.static-check 离线 --rebuild 失败（rc=$rc）"
fi

section "5) 体积（T14）"
nix path-info -Sh "$out"
echo "closure_bytes=$(nix path-info -S "$out" | awk '{print $2}')"
echo "du=$(du -sh "$out" | awk '{print $1}')"

echo
if [ "$fail" = 0 ]; then echo "RESULT: PASS"; else echo "RESULT: FAIL"; fi
exit "$fail"