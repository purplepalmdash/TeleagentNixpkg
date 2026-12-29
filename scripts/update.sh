#!/usr/bin/env bash
# 升级 TeleAgent Nix 包到新版本（版本号 + deb 哈希 + 基线 + 构建 + 静态检查 + flake check）
# 用法: scripts/update.sh <version> [deb-url]
# 示例: scripts/update.sh 3.2.1
#       scripts/update.sh 3.2.1 https://cdn01.teleai.com.cn/packages/3.2.1/TeleAgent-3.2.1-amd64.deb
# 说明: 任一步失败会自动回滚 pkgs/teleagent/default.nix 与本次新生成的 baseline 文件。
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
version=${1:?usage: update.sh VERSION [DEB_URL]}
url=${2:-"https://cdn01.teleai.com.cn/packages/${version}/TeleAgent-${version}-amd64.deb"}

default_nix="$repo/pkgs/teleagent/default.nix"
baseline="$repo/tests/baseline-${version}.filelist"

work=$(mktemp -d)
backup="$work/default.nix.bak"
cp "$default_nix" "$backup"
had_baseline=0
if [ -f "$baseline" ]; then
  had_baseline=1
  cp "$baseline" "$work/baseline.bak"
fi
done_ok=0
rollback() {
  if [ "$done_ok" != 1 ]; then
    cp "$backup" "$default_nix"
    if [ "$had_baseline" = 1 ]; then cp "$work/baseline.bak" "$baseline"; else rm -f "$baseline"; fi
    echo "update.sh: 失败，已回滚 default.nix 与 baseline" >&2
  fi
  rm -rf "$work"
}
trap rollback EXIT

echo "== [1/6] 下载并预取 TeleAgent ${version}"
echo "   url: $url"
info=$(nix store prefetch-file --json --name "TeleAgent-${version}-amd64.deb" "$url")
hash=$(printf '%s' "$info" | grep -o '"hash"[[:space:]]*:[[:space:]]*"sha256-[^"]*"' | sed 's/.*"\(sha256-[^"]*\)".*/\1/' | head -1)
deb=$(printf '%s' "$info" | grep -o '"storePath"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/.*"\(\/nix\/store\/[^"]*\)".*/\1/' | head -1)
if [ -z "${hash:-}" ]; then
  echo "update.sh: 无法从 prefetch 输出解析 sha256，输出如下：" >&2
  printf '%s\n' "$info" >&2
  exit 1
fi
echo "   hash=$hash"
echo "   deb=${deb:-<storePath not reported; baseline will be skipped if missing>}"

echo "== [2/6] 更新 pkgs/teleagent/default.nix 的 version 与 hash"
# 用 | 作 sed 分隔符：SRI 哈希（base64）里可能包含 /，不能用 / 作分隔符
sed -i -E "s|^([[:space:]]*version = \")[^\"]+(\";)|\1${version}\2|" "$default_nix"
sed -i -E "s|^([[:space:]]*hash = \")[^\"]+(\";)|\1${hash}\2|" "$default_nix"
if ! grep -q "^[[:space:]]*version = \"${version}\";" "$default_nix" || ! grep -q "^[[:space:]]*hash = \"${hash}\";" "$default_nix"; then
  echo "update.sh: default.nix 中 version/hash 替换校验失败" >&2
  exit 1
fi
grep -n -E "^[[:space:]]*(version|hash) =" "$default_nix"

echo "== [3/6] 基线 tests/baseline-${version}.filelist"
if [ -f "$baseline" ]; then
  echo "   已存在，沿用"
elif [ -n "${deb:-}" ] && [ -f "$deb" ]; then
  bash "$repo/tests/gen-baseline.sh" "$deb" "$version"
else
  echo "update.sh: 缺少 baseline 且 prefetch 未返回 storePath，无法生成基线；请手动运行 tests/gen-baseline.sh <deb> ${version}" >&2
  exit 1
fi

echo "== [4/6] 构建 teleagent ${version}"
out=$(cd "$repo" && nix build .#teleagent --print-out-paths -o result 2>/dev/null | tail -1)
echo "   out=$out"

echo "== [5/6] 静态检查（tests/static-check.sh）"
bash "$repo/tests/static-check.sh" "$out" "$baseline" | tee "$work/static-check.log"

echo "== [6/6] nix flake check --offline"
(cd "$repo" && nix flake check --offline)

done_ok=1
echo "== 完成：version=${version} hash=${hash}"
echo "   out=${out}"
echo "   下一步建议：更新 docs/ 与 README 中的产物锚点，并在测试机 nixos-rebuild switch 后复跑应用验证。"

echo "$out" >&2
exit 0