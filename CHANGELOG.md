# Changelog

## v3.4.0 — 2026-12-29

Upstream: `TeleAgent-3.4.0-amd64.deb` (410,243,500 bytes, sha256 `6c4c96a640165ce1b9466bd7fdc12c08cffadaf0f1824e90d01dc6c67a524460`).
Highlights per upstream changelog: 2026 annual report with posters, 21-day check-in (desktop 3.4.0+ / web / mobile 1.2.0+), context-management details; skill search & ranking rework; 15 new experts (incl. 创新创业, 课程准备, 智慧芽专利与法务) and 19 new connectors (天眼查, 法大大睿契, 189邮箱 …).

### Packaging
- Bump package version/hash to 3.4.0 (SRI `sha256-bEyWpkAWXOG5RmvX/cEsCM/62vDxgk6Q0B3GxnpSRGA=`); fix `scripts/update.sh` sed delimiter (SRI base64 may contain `/`, which broke the in-place replacement).
- New baseline `tests/baseline-3.4.0.filelist` (5528 entries: 826 dirs / 4691 files / 11 symlinks; +21 / -3 vs 3.3.0) and `tests/asar-3.4.0.sha256` (`b4a7bce4adc6ffb302e10b7ec193f136cf70161c300e0d23b4a3b2b812cefc05`).
- No whitelist / autoPatchelf / launcher changes needed (25 x86_64 ELFs scanned, 11 patched); runtime unchanged (Electron 43.1.0, Python 3.12.13, Node 24.18.0); skills still pin `playwright==1.45.0`, so the `chromium-1124` Playwright mapping is unchanged.
- Branches: `release/3.3` archived (frozen at `e80827f`; tag `v3.3.0` unchanged); new `release/3.4` + tag `v3.4.0`; `main` points to 3.4.0.

### Verification anchors
- Output: `/nix/store/8sc6gk0zrawypx74952nsf57mksxrcw5-teleagent-3.4.0`
- Derivation: `/nix/store/kqv9kg645wmz72qycrba4wsvpbz8bfci-teleagent-3.4.0.drv`
- NAR: `sha256-70WUuWpsjGsAn1q26yGtYO/AJqOXbTWYu/RIXXc5NaE=`
- Sizes: `du` 1.2 GiB; `path-info -Sh` 2.0 GiB; closure 2,102,076,520 bytes; Release asset `closure.zst` **678,855,857 bytes** (`zstd -T0 -19`; local measurement 678,437,244 bytes; with `-6` it was 771,083,474 bytes)
- CI (`dev/3.4` 52423521469, `main` 52423818889, `release/3.4` 52423819121) and Release (run 52423819821) all success; cloud build-info matches local anchors; GitHub Release v3.4.0 published 2026-12-29
- Release assets re-exported with `zstd -T0 -19` (workflow_dispatch on v3.4.0, run 52434667961 success): closure asset 771,083,474 → 678,855,857 bytes (-12%)
- `tests/static-check.sh` 10/10 PASS; `tests/repro-build.sh` PASS (online/offline/clean-dir rebuilds + `nix flake check --offline`, 1 m 8 s)
- Test VM: `nixos-rebuild switch --offline` OK (15.5 s); app launches with launcher env (`--password-store=basic`); clean first-run HTML→PDF 20.3 s (59 KB report HTML → 2-page PDF, 369,410 bytes)

## v3.3.0 — 2026-12-23

Upstream: `TeleAgent-3.3.0-amd64.deb` (443,726,744 bytes, sha256 `7dc0a79d2c85250684374da7709758dfb90117d31fb7ef4b5a667fbba428c818`).

### Packaging
- Bump package version/hash to 3.3.0; deb fetched via `fetchurl` with locked SHA-256.
- Regenerate `tests/baseline-3.3.0.filelist` (5510 entries: 824 dirs / 4675 files / 11 links) and `tests/asar-3.3.0.sha256` (`5689ecb016520c26092f91abf2a19e983914780cbd11b272db777797e56340e4`).
- Add new Linux x64 node-pty prebuild `resources/app.asar.unpacked/node_modules/node-pty/prebuilds/linux-x64/pty.node` to the autoPatchelf whitelist (11 ELF patched total; x86_64 ELF scan 25).
- `tests/gen-baseline.sh` now also generates `tests/asar-<version>.sha256`; `tests/static-check.sh` / `tests/compare-baseline.sh` resolve the baseline/metadata by current package version (no hard-coded version).
- New `scripts/check-upstream.sh`: probes the official CDN version URL pattern for newer releases.
- New GitHub Actions workflows: `CI` (build + static checks + `nix flake check`), `Release` (cloud build, offline reproducibility rebuild, closure export + GitHub Release assets), `Upstream Watch` (weekly upstream probe → `dev/<version>` PR with `scripts/update.sh` validation).
- Branch/release model: `main` = latest stable; `dev/<version>` = per-upstream-version development; `release/<major.minor>` = delivery branches; tags `v<version>` (`v3.2.0`, `v3.3.0`). See `docs/06-branching-release-ci.md`.

### Verification anchors
- Output: `/nix/store/xdamimiabnz3i3zvndf8rx4jxlx77ipm-teleagent-3.3.0`
- Derivation: `/nix/store/385mrz97njyqi2qf2qwc4w7xsasfrh8c-teleagent-3.3.0.drv`
- NAR: `sha256-S43fyAnuZMNZgywrhr4lMQkn33B3YqncTaCc90M0Jik=`
- Sizes: `du` 1.2 GiB; `path-info -Sh` 1.5 GiB; closure 1,582,444,960 bytes
- `tests/static-check.sh` all PASS; `tests/repro-build.sh` PASS (online/offline/clean-dir rebuilds + `nix flake check --offline`, 1 m 17 s)
- Test VM smoke: system profile switched to 3.3.0; app launches with 0 ANGLE errors; window shown (with `--password-store=basic` to avoid the fresh-session locked keyring dialog).

### Post-release fix — HTML→PDF (Playwright) on NixOS (#1, 2026-12-23)
- Fixed HTML→PDF conversion on NixOS (pdf / html-generator skills). The skill venv installs `playwright==1.45.0`, whose bundled `driver/node` and `playwright install chromium` binary are generic-Linux ELF binaries that cannot run on NixOS (`/lib64/ld-linux-x86-64.so.2` is stub-ld), and pip-installed `greenlet`/`pymupdf` cannot find `libstdc++.so.6`.
- `launcher.sh`: appends `${stdenv.cc.cc.lib}/lib` to `LD_LIBRARY_PATH`; sets `PLAYWRIGHT_NODEJS_PATH` to the bundled Node (v24); creates a writable `~/.cache/TeleAgent/playwright-browsers` directory holding a `chromium-1124` symlink to the in-package browser mapping and exports `PLAYWRIGHT_BROWSERS_PATH` (user-set values are respected).
- `default.nix`: maps Playwright 1.45.0's `chromium-1124` (127.0.6533.17) to `playwright-driver.components.chromium` from nixpkgs as `$out/lib/playwright-browsers/chromium-1124/chrome-linux/chrome` (+ `INSTALLATION_COMPLETE` marker) — outside `lib/teleagent`, so the deb tree stays identical to the baseline.
- Re-verified: `static-check.sh` 10/10 PASS; `tests/repro-build.sh` PASS (1 m 28 s); clean first-run `convert.sh --format pdf` on the NixOS test VM: 32.7 s, 59 KB HTML → 2-page PDF (the 160 MB Chromium download is skipped, only the 2.6 MB ffmpeg is fetched once); launcher env confirmed in app child processes.
- Anchors for the fixed `main` build: output `/nix/store/wirx7vax7s26pkwn4gq0c8k3bb3sz5jn-teleagent-3.3.0`, derivation `/nix/store/salbkiv0ijha073zcv5d90xhrzl9n4ps-teleagent-3.3.0.drv`, NAR `sha256-hi+ne+BQl5VnbXwOPwGbOyw0SKI4KLny+QIHnE+tvhg=`; `du` 1.2 GiB, closure 2,101,498,168 bytes (was 1,582,444,960; +519 MB for the Playwright Chromium closure). Tag `v3.3.0` remains the pre-fix release build (`xdamimi…`, NAR `S43fy…`).

## v3.2.0 — 2026-12-21

Initial NixOS packaging of `TeleAgent-3.2.0-amd64.deb` (394,738,632 bytes, sha256 `af9465435276e6f1a69f8781c504e66ef9ef1a880d5399606298f10199b5ac74`).
- Flake package + overlay + `checks.static-check`, NixOS/Home-Manager modules, `scripts/update.sh`, `tests/*`.
- Wrapper ports the postinst launcher logic and fixes two NixOS-specific issues (GPU ANGLE `libGL` via `LD_LIBRARY_PATH`; read-only copied permissions via `chmod -R u+w ~/.config/TeleAgent`).
- 3.2 line is archived on branch `release/3.2` (tag `v3.2.0`).

> AI生成
