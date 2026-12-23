# Changelog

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

## v3.2.0 — 2026-12-21

Initial NixOS packaging of `TeleAgent-3.2.0-amd64.deb` (394,738,632 bytes, sha256 `af9465435276e6f1a69f8781c504e66ef9ef1a880d5399606298f10199b5ac74`).
- Flake package + overlay + `checks.static-check`, NixOS/Home-Manager modules, `scripts/update.sh`, `tests/*`.
- Wrapper ports the postinst launcher logic and fixes two NixOS-specific issues (GPU ANGLE `libGL` via `LD_LIBRARY_PATH`; read-only copied permissions via `chmod -R u+w ~/.config/TeleAgent`).
- 3.2 line is archived on branch `release/3.2` (tag `v3.2.0`).

> AI生成
