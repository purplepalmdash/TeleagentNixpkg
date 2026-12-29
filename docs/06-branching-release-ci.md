# 分支模型、Release 流程与自动化

## 1. 分支模型

| 分支 | 用途 | 规则 |
| --- | --- | --- |
| `main` | 最新稳定交付 | 只包含已验证版本；与最新 Release tag 对齐 |
| `dev/<version>` | 某个上游版本的开发分支 | 每次上游发布新版本由 `Upstream Watch` 自动创建（或手动 `git checkout -b dev/3.4`）；完成构建/静态检查/冒烟后合并到 `main` |
| `release/<major.minor>` | 交付分支（按上游次版本线归档） | 已验证的交付快照；例如 `release/3.2`（已归档）、`release/3.3`；只做安全/打包修复，不跨版本混入新上游 |
| tags `v<version>` | 发布点 | 例如 `v3.2.0`、`v3.3.0`、`v3.4.0`；tag 指向的提交必须与 `pkgs/teleagent/default.nix` 版本一致；推送 tag 触发 `Release` 工作流 |

当前状态：

- `v3.2.0`：tag 指向 3.2.0 提交，交付分支 `release/3.2`（已归档）。
- `v3.3.0`：tag 指向 3.3.0 提交；交付分支 `release/3.3` 已归档（冻结于 `e80827f`，包含发布后 HTML→PDF（Playwright）修复 Issue #1，见 `docs/05-progress-log.md` 第 13 节；tag `v3.3.0` 仍指向修复前发布点）。
- `v3.4.0`：tag 指向 3.4.0 提交，交付分支 `release/3.4`，`main` 同步指向 3.4.0（2026-12-29）。
- 未来版本：`dev/<version>` 验证通过后合并到 `main`，从 `main` 创建 `release/<major.minor>`，并打 tag `v<version>`。

## 2. GitHub Actions 工作流

| 工作流 | 触发 | 做什么 |
| --- | --- | --- |
| `.github/workflows/ci.yml` | push（`main`、`dev/**`、`release/**`）、PR、手动 | 云端 `nix build .#teleagent` → `tests/static-check.sh` → `nix flake check --offline` → 上传 `build-info.txt` / `static-check-report.txt` 工件 |
| `.github/workflows/release.yml` | push tag `v*`、手动 `workflow_dispatch`（输入已有 tag） | 校验 tag 与包版本一致 → 云端构建 → 静态检查 + flake check → 离线 `--rebuild` 复现校验 → 导出 Nix 闭包 `teleagent-<version>-x86_64-linux.closure.zst`（`zstd -T0 -19`）→ 创建/更新 GitHub Release 并上传产物（闭包、静态检查报告、重建日志、构建信息、SHA256SUMS、基线、asar 校验） |
| `.github/workflows/upstream-watch.yml` | 每周一 03:17 UTC（cron）、手动 `workflow_dispatch`（可指定版本） | `scripts/check-upstream.sh` 探测官方 CDN 是否有新版本 → 有则创建 `dev/<version>` 分支并运行 `scripts/update.sh <version>`（预取、更新版本/哈希、生成基线、云端构建、静态检查、flake check）→ 提交并自动开 PR；失败时自动开 issue |

### 云端产物（Release assets）

- `teleagent-<version>-x86_64-linux.closure.zst`：`nix-store --export` 的完整 Nix 闭包压缩包，离线导入：
  ```bash
  unzstd teleagent-<version>-x86_64-linux.closure.zst | nix-store --import
  nix build github:purplepalmdash/TeleagentNixpkg?ref=v<version>#teleagent --offline
  ```
  （Gitee 镜像：`git+https://gitee.com/dash1218/teleagent-nixpkg?ref=v<version>`）
- `static-check-report.txt`、`rebuild-check.txt`、`build-info.txt`、`SHA256SUMS.txt`
- `tests/baseline-<version>.filelist`、`tests/asar-<version>.sha256`

## 3. 长期自动跟踪上游机制

- `scripts/check-upstream.sh`：读取当前包版本，按官方 CDN 规则探测候选版本（patch+1..3、minor+1..4、major+1；也可显式指定版本），只探测 `https://cdn01.teleai.com.cn/packages/<v>/TeleAgent-<v>-amd64.deb` 的直接文件地址。
- 调度：每周一 UTC 03:17 自动运行；也可在 Actions 页面 `workflow_dispatch` 手动指定版本（如 `3.4.0`）。
- 发现新版本后自动执行 `scripts/update.sh`（该脚本会：预取 deb + 计算 SRI SHA256、改写 `pkgs/teleagent/default.nix`、生成 `baseline-<version>.filelist` 与 `asar-<version>.sha256`、`nix build`、`static-check`、`nix flake check --offline`，失败自动回滚），并在 `dev/<version>` 分支提交 + 开 PR 等待人工审阅合并。
- 合并后人工/按需创建 tag `v<version>`，`release.yml` 在云端构建并发布 Release 资产。
- 若探测/构建失败，工作流会创建 `Upstream Watch failed` issue（去重）方便跟进。

## 4. 手动流程（无自动触发时）

1. 在 `dev/<version>` 上执行 `bash scripts/update.sh <version>` 并补跑测试机验证；
2. `git merge` 到 `main`，从 `main` 创建/更新 `release/<major.minor>`；
3. `git tag -a v<version> -m "TeleAgent <version> (NixOS)"` 并推送 tag：
   ```bash
   git push origin main release/3.4 v3.4.0
   git push gitee  main release/3.4 v3.4.0
   ```
4. 等待 `Release` 工作流完成（或 Actions 页面手动 `workflow_dispatch` 输入 tag 重跑）。

## 5. 权限与密钥

- `CI`：`permissions: contents: read`，仅读取。
- `Release`：`permissions: contents: write`，使用内置 `GITHUB_TOKEN` 创建 Release 与上传资产（无需额外 PAT）。
- `Upstream Watch`：`contents: write` + `pull-requests: write` + `issues: write`，使用内置 `GITHUB_TOKEN` 推送 `dev/<version>`、开 PR、开 issue；若平台策略限制由 Action 推送的分支触发后续 CI，PR 前已由 `update.sh` 完成构建与静态检查。
- 本地操作（提 issue/触发 workflow/发布 Release）使用维护者放在仓库外 `~/.config/teleagent-github/github.pat` 的 fine-grained PAT；仓库内不保存任何 token。
- Gitee 仅作为代码/分支/tag 镜像（由本地手动 `git push gitee` 同步），不运行 Actions，也不在 Gitee 创建 Release：Gitee 社区版限制单附件 ≤ 100 MB、每仓库附件总量 ≤ 1 GiB，无法承载闭包等 Release 产物；**Release 包与附件统一在 GitHub Releases 下载**（<https://github.com/purplepalmdash/TeleagentNixpkg/releases>）。

## 6. 当前 Releases 与 Actions 实测（2026-12-29）

- `v3.4.0`：<https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.4.0>（Release 工作流云端构建，run 52423819821；云端产物 `/nix/store/8sc6gk0zrawypx74952nsf57mksxrcw5-teleagent-3.4.0`、NAR `sha256-70WUuWpsjGsAn1q26yGtYO/AJqOXbTWYu/RIXXc5NaE=`、闭包 2,102,076,520 B，与本地一致；闭包资产 `teleagent-3.4.0-x86_64-linux.closure.zst` 678,855,857 B（`zstd -T0 -19`，run 52434667961 重新导出））。
- `v3.3.0`：<https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.3.0>（历史发布，修复前锚点，闭包资产 574,413,872 B）；`release/3.3` 分支已归档（冻结于 `e80827f`，含 HTML→PDF 修复 #1）。
- `v3.2.0`：<https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.2.0>（历史归档，手动补建，附验收报告 PDF 与 3.2 基线）。
- Actions 实测：`CI`（main/dev/release，commit `04e1bda`）success（dev/3.4 run 52423521469、main run 52423818889、release/3.4 run 52423819121）；`Release`（v3.4.0 tag，run 52423819821）success；`Release`（workflow_dispatch tag=v3.4.0，run 52434667961，`zstd -19` 重新导出资产）success；此前 `Release`（v3.3.0 tag）、`Upstream Watch`（workflow_dispatch 指定 3.3.0）均 success。

> AI生成
