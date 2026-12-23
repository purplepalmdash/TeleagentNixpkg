#!/usr/bin/env bash
# 检查官方 CDN 是否有比当前打包版本更新的 TeleAgent deb。
# 用法: scripts/check-upstream.sh [version]
#   传入 version 时仅校验该版本是否存在（用于手动 dispatch / CI 测试）；
#   不传时基于当前版本探测 CDN 上邻近候选版本（patch+1..+3、minor+1..+4、major+1）。
# 输出:
#   current=<x.y.z>
#   latest=<x.y.z>
#   update=true|false
#   url=<deb 地址>            （仅 update=true 时输出）
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)

current=$(sed -n 's/^[[:space:]]*version = "\([^"]*\)";/\1/p' "$repo/pkgs/teleagent/default.nix" | head -1)
if [ -z "$current" ]; then
  echo "check-upstream: 无法从 pkgs/teleagent/default.nix 解析当前版本" >&2
  exit 2
fi

url_template='https://cdn01.teleai.com.cn/packages/%s/TeleAgent-%s-amd64.deb'
probe() {
  local v=$1
  curl -fsSIL --max-time 15 -o /dev/null "$(printf "$url_template" "$v" "$v")" 2>/dev/null
}

explicit=${1:-${UPSTREAM_VERSION:-}}
if [ -n "$explicit" ]; then
  if ! probe "$explicit"; then
    echo "check-upstream: 指定版本 $explicit 的 deb 不存在" >&2
    exit 2
  fi
  latest=$explicit
else
  major=${current%%.*}
  rest=${current#*.}
  minor=${rest%%.*}
  patch=${rest#*.}
  candidates=""
  for p in $(seq $((patch + 1)) $((patch + 3))); do candidates="$candidates $major.$minor.$p"; done
  for m in $(seq $((minor + 1)) $((minor + 4))); do
    for p in 0 1 2; do candidates="$candidates $major.$m.$p"; done
  done
  candidates="$candidates $((major + 1)).0.0"
  if [ -n "${UPSTREAM_EXTRA_CANDIDATES:-}" ]; then candidates="$candidates ${UPSTREAM_EXTRA_CANDIDATES}"; fi

  latest=$current
  for v in $(printf '%s\n' $candidates | sort -u -V); do
    # 只考虑严格大于当前版本的候选
    if [ "$(printf '%s\n%s\n' "$current" "$v" | sort -V | tail -1)" != "$v" ] || [ "$v" = "$current" ]; then
      continue
    fi
    if probe "$v"; then
      if [ "$latest" = "$current" ] || [ "$(printf '%s\n%s\n' "$latest" "$v" | sort -V | tail -1)" = "$v" ]; then
        latest=$v
      fi
    fi
  done
fi

update=false
if [ "$latest" = "$current" ]; then
  update=false
elif [ "$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -1)" = "$latest" ]; then
  update=true
else
  echo "check-upstream: 指定/发现的版本 $latest 低于当前版本 $current" >&2
  exit 2
fi

echo "current=$current"
echo "latest=$latest"
echo "update=$update"
if [ "$update" = true ]; then
  echo "url=$(printf "$url_template" "$latest" "$latest")"
else
  echo "up_to_date=true"
fi