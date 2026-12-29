# TeleAgent 3.4.0 (amd64 .deb) → Nix Flake for NixOS

**English | [简体中文](README.md)**

> Status: **3.4.0 built and passing static checks / reproducibility**; 3.3.0 is archived (branch `release/3.3`, tag `v3.3.0`), 3.2.0 is archived on branch `release/3.2` (tag `v3.2.0`), while 3.4.0 lives on `main` / `release/3.4` (tag `v3.4.0`). GitHub Actions are configured for cloud CI builds, cloud Release builds + closure assets, and a weekly Upstream Watch that opens PRs for new upstream versions. See [CHANGELOG.md](CHANGELOG.md), [docs/06-branching-release-ci.md](docs/06-branching-release-ci.md) (Chinese), and [docs/05-progress-log.md](docs/05-progress-log.md).
> **Gitee mirror notice**: Gitee's community edition limits release attachments (<= 100 MB per file, <= 1 GiB total per repository), which cannot host this project's release closure assets. **Gitee is provided only as a source/branch/tag mirror; download Release packages and assets from GitHub Releases**: <https://github.com/purplepalmdash/TeleagentNixpkg/releases>.
> Input artifact: official `TeleAgent-3.4.0-amd64.deb` (410,243,500 bytes, sha256 `6c4c96a6…a524460`). This binary is **not** committed to the repo; the build fetches it automatically via `fetchurl` with SHA-256 verification. The 3.3.0 archive is on branch `release/3.3` (tag `v3.3.0`), the 3.2.0 archive on branch `release/3.2`.
> Verification environment: NixOS 26.11 (x86_64, Xfce+SDDM); setup and timing notes: [test_environment.md](test_environment.md) (Chinese). Full verification evidence (logs, screenshots, DB snapshots with test-machine/test-account details) is kept locally in `evidence/` and excluded from Git.

## Project Purpose

The upstream project currently ships only a `.deb` package (built for Debian/Ubuntu-style distributions: it relies on `dpkg`, a writable `/opt` install tree, a setuid sandbox helper, etc.). NixOS has no `dpkg`/`apt`, and both the system and `/nix/store` are read-only and declaratively managed, so NixOS users cannot install or maintain this `.deb` directly.

The purpose of this project is to **reproducibly package the official TeleAgent 3.4.0 `.deb` as a Nix Flake package for NixOS**: keep the bundled Electron / Python / Node / ripgrep runtimes, patch ELF dependencies and port the launcher logic (Wayland→XWayland, input method, certificates, GPU, sandbox, read-only permission fixes, etc.), so NixOS users can build, install (desktop menu/icons/`teleai-cowork://` protocol), upgrade (`scripts/update.sh`) and verify (static checks/offline rebuild/acceptance report) just like any other Nix package — without manually unpacking the deb or maintaining an FHS container.

## Screenshot

![TeleAgent running on a NixOS 26.11 test machine (Xfce 4.20 / X11 + neofetch)](docs/assets/teleagent-nixos-neofetch.jpg)

> Actual screenshot on the NixOS 26.11 (Xfce / X11) test machine: TeleAgent is showing tool-call results in the background, with `neofetch` running in a terminal.

## Quick Start (NixOS)

> **Read this first**: supports `x86_64-linux` only (verified on NixOS 26.11); requires flakes (`nix-command flakes`); the upstream license is unfree (`License: unknown`, private use only), so set `nixpkgs.config.allowUnfree = true`.
> Repository URLs: GitHub `github:purplepalmdash/TeleagentNixpkg`; Gitee `git+https://gitee.com/dash1218/teleagent-nixpkg` (examples below default to GitHub; Gitee users can substitute the Gitee URL as noted). A local checkout can be referenced as `path:/path/to/teleagent_nixpkg`.
> **Important**: `nix run` or `./result/bin/teleagent` runs the app temporarily but **does not add it to the desktop menu**. For menu entry, icons, and the `teleai-cowork://` protocol handler, install it via **Option 2** or **Option 3**. After installation the menu entry appears under **Applications → Development → TeleAgent** (the official desktop file uses `Categories=Development`).

### Option 1: Try it without installing

```bash
# Enter the repository (or git clone your fork first)
cd teleagent_nixpkg

# Build and run; the first build needs network access for the nixpkgs source and dependencies
nix build .#teleagent
./result/bin/teleagent

# If it gets stuck at downloading github.com/NixOS/nixpkgs/archive/....tar.gz (~53 MiB from GitHub can be slow):
# build against your local NixOS nixpkgs to skip that download (the output path will differ by nixpkgs revision)
nix build .#teleagent \
  --override-input nixpkgs "path:$(nix eval --raw --impure --expr '<nixpkgs>')"
```

Or run it remotely without cloning (same first-build time):

```bash
# GitHub
nix run github:purplepalmdash/TeleagentNixpkg#teleagent
# or Gitee
nix run git+https://gitee.com/dash1218/teleagent-nixpkg#teleagent
```

A graphical session is required (X11, or Wayland + XWayland). The first launch opens a login page; phone SMS / account / QR login is required before using chat and tools.

### Option 2: Install via NixOS configuration (recommended; menu, icons, protocol handler)

**With a NixOS flake configuration** (merge into your existing `flake.nix`):

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    teleagent.url = "github:purplepalmdash/TeleagentNixpkg";   # Gitee: git+https://gitee.com/dash1218/teleagent-nixpkg; local: path:/path/to/teleagent_nixpkg
    teleagent.inputs.nixpkgs.follows = "nixpkgs";   # reuse your existing nixpkgs; avoids fetching another 53 MiB source archive
  };

  outputs = { self, nixpkgs, teleagent, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        teleagent.nixosModules.default
        ({ ... }: {
          programs.teleagent.enable = true;            # installs package + desktop file + icons + protocol handler
          nixpkgs.config.allowUnfree = true;           # upstream license is unfree
        })
      ];
    };
  };
}
```

```bash
sudo nixos-rebuild switch --flake .#myhost
```

> After installation, the `teleagent` command is at `/run/current-system/sw/bin/teleagent`, and the desktop file is at `/run/current-system/sw/share/applications/teleagent.desktop`.
> If the Xfce menu does not refresh immediately, run `xfce4-panel -r` once (only restarts the panel) and look under Applications → Development.

**Without the module — overlay / `configuration.nix` (channel or flake setups)**:

```nix
{ config, lib, pkgs, ... }:
{
  nixpkgs.config.allowUnfree = true;
  nixpkgs.overlays = [
    (final: prev: {
      teleagent = final.callPackage /path/to/teleagent_nixpkg/pkgs/teleagent { };
    })
  ];
  environment.systemPackages = [ pkgs.teleagent ];
  # Explicit protocol association (the module does this automatically; recommended for manual installs)
  xdg.mime.defaultApplications = {
    "x-scheme-handler/teleai-cowork" = "teleagent.desktop";
  };
}
```

```bash
sudo nixos-rebuild switch
```

> For the remote flake overlay instead: set `nixpkgs.overlays = [ teleagent.overlays.default ];` and `environment.systemPackages = [ pkgs.teleagent ];` (in a module function where `pkgs` is in scope).

### Option 3: Home-Manager (per-user install, optional)

Add `teleagent.url = "github:purplepalmdash/TeleagentNixpkg";` (Gitee: `git+https://gitee.com/dash1218/teleagent-nixpkg`; local: `path:...`) to your flake inputs, preferably with `teleagent.inputs.nixpkgs.follows = "nixpkgs";` to reuse your nixpkgs, then in your Home-Manager configuration:

```nix
modules = [
  teleagent.homeModules.default
  ({ ... }: {
    programs.teleagent.enable = true;   # home.packages + xdg.mimeApps protocol association
    nixpkgs.config.allowUnfree = true;
  })
];
```

> The Home-Manager module passes syntax checks; it has not been exercised in a real Home-Manager environment (the system-level install path is fully verified).

### Common operations

```bash
# Launch (after installation)
teleagent

# Test protocol activation (focuses an existing instance; starts one if none is running)
xdg-open 'teleai-cowork://test'

# Upgrade to a new official version (download deb → update hash → generate baseline → build → static check → flake check)
bash scripts/update.sh 3.4.1
sudo nixos-rebuild switch --flake .#myhost    # or your own rebuild command (nixos-rebuild switch for overlay/channel setups)

# Self-check: online/offline/clean-dir rebuilds + nix flake check + size (run from repo root)
bash tests/repro-build.sh
```

> Do not rely on in-app auto-update (the Nix store is read-only and in-app updates do not work on NixOS); always upgrade with `scripts/update.sh` plus a system rebuild.

### FAQ

- **Stuck downloading the nixpkgs source (`unable to download 'https://github.com/NixOS/nixpkgs/archive/dd3cfcafd316….tar.gz'` / `[x/52.9 MiB DL]`)**: `--option substituters` only accelerates binary caches; the nixpkgs source archive (~53 MiB) is still fetched directly from GitHub and is often slow or times out in China. Three workarounds:
  1. **NixOS configuration install (Options 2/3)**: add `teleagent.inputs.nixpkgs.follows = "nixpkgs";` to the flake input (already in the examples above) so it reuses your existing nixpkgs and never downloads this source archive.
  2. **Direct build inside the repo**: override the input with your local channel nixpkgs (also shown in Option 1):
     ```bash
     nix build .#teleagent \
       --override-input nixpkgs "path:$(nix eval --raw --impure --expr '<nixpkgs>')"
     ```
     Verified: building against the local NixOS 26.11 channel nixpkgs (rev `278fc0985ac9`, not the locked `dd3cfcafd316`) succeeded in 41.7 s with dependencies from the SJTUG mirror and all 10 static checks passing. Because the nixpkgs revision differs, the output hash differs from the report anchor.
  3. **Strictly reproduce the locked rev (`dd3cfcafd316…`)**: if your local channel source is exactly that rev (`NIXPKGS=$(nix eval --raw --impure --expr '<nixpkgs>'); cat "$NIXPKGS/.git-revision"`), seed it into the store and build offline:
     ```bash
     NIXPKGS=$(nix eval --raw --impure --expr '<nixpkgs>')
     nix store add-path --name source "$NIXPKGS"        # creates the expected xxxx-source store path
     nix build .#teleagent --offline
     ```
     Or copy the cached source path from any machine that has it (if reachable over SSH/Nix): `nix copy --from ssh://user@HOST --no-check-sigs /nix/store/kw554h84r2jl4ih5ansqrqyv81andc5s-source`.
- **Slow builds/downloads in China**: add a domestic substituter (and enable flakes) in your NixOS configuration, then rebuild:
  ```nix
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    substituters = [
      "https://mirrors.sjtug.sjtu.edu.cn/nix-channels/store"
      "https://cache.nixos.org/"
    ];
  };
  ```
  `flake.lock` pins the nixpkgs rev (`dd3cfcafd316…`); the first build still fetches the nixpkgs source from GitHub. See `test_environment.md` for the offline seeding method.
- **License**: the upstream app is proprietary (`License: unknown`). This repository only provides private flake/overlay packaging; do not redistribute the app binary publicly. Set `allowUnfree = true` or override `package` yourself.
- **Platform**: `x86_64-linux` only; package is ~1.2 GiB (closure ~2.0 GiB, including the Playwright Chromium mapping). The bundled Electron 43.1.0 runtime cannot be replaced with nixpkgs' electron.
- **HTML→PDF (Playwright)**: the launcher points Playwright at the bundled Node and an in-package Chromium mapping (nixpkgs `playwright-driver` Chromium) and appends libstdc++ to `LD_LIBRARY_PATH`, so the skill's venv (`~/.html-convert-env`) can render PDFs directly — no `nix-ld` and no manual browser install. User-set `PLAYWRIGHT_NODEJS_PATH` / `PLAYWRIGHT_BROWSERS_PATH` are respected. See [Issue #1](https://github.com/purplepalmdash/TeleagentNixpkg/issues/1).
- **Wayland / input method**: under a Wayland session the wrapper adds `--ozone-platform=x11` and infers `GTK_IM_MODULE`. A graphical session is required for all launch paths.
- **Data locations**: first launch creates `~/.config/TeleAgent` and `~/.local/share/TeleAgent`; the wrapper handles read-only permission copies from the Nix store, and removing the package does not delete user data.
- **Launch at login**: the in-app "start on login" toggle writes `~/.config/autostart/teleai-super-agent.desktop` whose `Exec` is the raw `/nix/store/.../lib/teleagent/teleagent` path (bypasses the wrapper env — PLAYWRIGHT/CA/ANGLE/permission fixes — and still points to an old version after upgrades). Change that `Exec` to `/run/current-system/sw/bin/teleagent` or remove the file in favour of a session-level autostart.
- **Troubleshooting**: logs are under `~/.local/share/TeleAgent/logs/`; static self-check: `bash tests/static-check.sh result` (automatically picks the baseline and asar metadata for the current package version; requires `patchelf` and `binutils`; the script locates them in `/nix/store` automatically).

## Branches, Releases & Automation

| Branch / Tag | Purpose |
| --- | --- |
| `main` | Latest stable (currently 3.4.0) |
| `release/3.2` | Archived 3.2.0 delivery branch (tag `v3.2.0`) |
| `release/3.3` | 3.3.0 delivery branch, archived (frozen at `e80827f`, includes the HTML→PDF fix #1; tag `v3.3.0`) |
| `release/3.4` | 3.4.0 delivery branch (tag `v3.4.0`) |
| `dev/<version>` | Per-upstream-version development branches; `Upstream Watch` creates them and opens a PR after `scripts/update.sh` builds and validates the update |

GitHub Actions:

- **CI**: on push/PR, cloud `nix build .#teleagent` + `tests/static-check.sh` + `nix flake check --offline`;
- **Release**: on `v*` tag push (or manual `workflow_dispatch` with a tag), cloud build + offline rebuild check + Nix closure export `teleagent-<version>-x86_64-linux.closure.zst` + GitHub Release creation/update with assets;
- **Upstream Watch**: weekly (Mon 03:17 UTC) probes the official CDN via `scripts/check-upstream.sh`; on a newer version it runs `scripts/update.sh` on `dev/<version>` and opens a PR.

- **Releases**: [v3.4.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.4.0) (cloud-built with Nix closure asset), [v3.3.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.3.0), [v3.2.0](https://github.com/purplepalmdash/TeleagentNixpkg/releases/tag/v3.2.0) (archived)

See [docs/06-branching-release-ci.md](docs/06-branching-release-ci.md) (Chinese) for details.

## Project Goals

Reproducibly package the official deb release as a Nix package for NixOS (private flake + overlay, not in nixpkgs mainline):

1. `nix build` succeeds with hash-locked, offline-capable inputs and leaves `app.asar` untouched;
2. the app launches on NixOS with working core features (window, chat, tool execution, deep links, desktop icon);
3. a repeatable verification suite and acceptance report are provided.

## Documentation Index

> Most design/verification documents and the acceptance report are written in Chinese; this English README covers installation and usage.

| Document | Purpose |
| --- | --- |
| [docs/01-project-plan.md](docs/01-project-plan.md) | Project plan: findings, technical route selection, milestones, risk register, acceptance criteria |
| [docs/02-action-plan.md](docs/02-action-plan.md) | Action plan: phased checklists, gates, rollback steps (Phases 1–5 executed) |
| [docs/03-verification-plan.md](docs/03-verification-plan.md) | Verification plan: strategy, environment matrix, T00–T63 test cases, automated checks |
| [docs/04-project-files.md](docs/04-project-files.md) | Project files: repo layout, file responsibilities, Nix/wrapper design drafts, deb→Nix mapping |
| [docs/05-progress-log.md](docs/05-progress-log.md) | Progress log: Phase 1–5 + 3.3.0/3.4.0 timelines, pitfalls and fixes, gate results, evidence index |
| [docs/06-branching-release-ci.md](docs/06-branching-release-ci.md) | Branch model (main / dev / release / tag), GitHub Actions workflows, cloud artifacts, long-term upstream tracking |
| [CHANGELOG.md](CHANGELOG.md) | Version history (v3.4.0, v3.3.0, v3.2.0) and verification anchors |
| [docs/releases/3.4.0.md](docs/releases/3.4.0.md) / [3.3.0.md](docs/releases/3.3.0.md) / [3.2.0.md](docs/releases/3.2.0.md) | Release notes with upstream changes and verification results |
| [TeleAgent-NixOS-验收报告.pdf](TeleAgent-NixOS-验收报告.pdf) | 14-page PDF acceptance report for 3.2.0 (historical archive; see release notes/CHANGELOG for 3.3.0/3.4.0) |
| [test_environment.md](test_environment.md) | Test environment record: NixOS test machine GUI setup, timing, verification evidence and usage notes |

## Key Package Findings (verified)

- Form factor: **Electron 43.1.0 (Chrome 150) app**. In 3.4.0, main binary `teleagent` is ~221 MB, `app.asar` ~273 MB, bundling **Python 3.12.13**, **Node 24.18.0**, static `ripgrep 14.1.1`, plus native modules `uiohook-napi` and `node-pty` (3.3.0 adds Linux x64/arm64 pty prebuilds).
- 3.4.0 contains **27 ELF files** (25 x86_64 files scanned); everything else is JS/resources, so ELF patching is manageable (11 whitelisted ELF files patched).
- The main binary's RPATH is `$ORIGIN` and it needs ~34 system libraries; `chrome-sandbox` expects setuid (root 4755) set by the deb postinst, which **cannot be preserved in the Nix store**, so the wrapper handles sandbox policy instead.
- The deb postinst generates `/opt/TeleAgent/teleagent-launcher` with three pieces of logic: forcing XWayland on Wayland, filling in the GTK input method module, and an aarch64 Mali `libgbm` fix. All of this is ported into the Nix wrapper.
- The app ships `app-update.yml` (electron-updater, generic provider); on NixOS the **in-app update path is unusable** (read-only store, no dpkg), so upgrade via `scripts/update.sh` instead.
- Bundled Python imports (`ssl`, `sqlite3`, `ctypes`, `tkinter`) work and only needs base glibc libraries; however `resources/` is **read-only** in the Nix store, so any runtime writes must be checked (the wrapper also handles copied read-only permissions under `~/.config/TeleAgent`).
- The main process contains bytenode bytecode (`.jsc`) tightly coupled to the Electron/V8 version, so the **bundled `teleagent` binary is kept and patched** rather than replacing it with nixpkgs' electron.
- License is `unknown` (proprietary, China Telecom AI), so this is a **private flake / overlay**, not intended for nixpkgs mainline.

## Current Status

- **3.4.0 (current mainline)**: `/nix/store/8sc6gk0zrawypx74952nsf57mksxrcw5-teleagent-3.4.0` (derivation `/nix/store/kqv9kg645wmz72qycrba4wsvpbz8bfci-teleagent-3.4.0.drv`, NAR `sha256-70WUuWpsjGsAn1q26yGtYO/AJqOXbTWYu/RIXXc5NaE=`, package 1.2 GiB / closure 2,102,076,520 bytes, Release asset `closure.zst` 678,855,857 bytes); baseline `tests/baseline-3.4.0.filelist` (5528 entries: 826 dirs / 4691 files / 11 symlinks) and `tests/asar-3.4.0.sha256` (`b4a7bce4…`); static checks 10/10 PASS, `tests/repro-build.sh` PASS (1 m 8 s); test-machine `nixos-rebuild switch --offline`, app launch smoke and HTML→PDF end-to-end (20.3 s) verified.
- **3.3.0 (archived)**: `release/3.3` branch frozen at `e80827f` (includes the HTML→PDF Playwright fix #1); tag `v3.3.0` is the pre-fix release anchor (`/nix/store/xdamimiabnz3i3zvndf8rx4jxlx77ipm-teleagent-3.3.0`, NAR `sha256-S43fyAnuZMNZgywrhr4lMQkn33B3YqncTaCc90M0Jik=`); last mainline anchor `/nix/store/wirx7vax7s26pkwn4gq0c8k3bb3sz5jn-teleagent-3.3.0` (NAR `sha256-hi+ne+BQl5VnbXwOPwGbOyw0SKI4KLny+QIHnE+tvhg=`).
- **3.2.0 (archived)**: tag `v3.2.0`, branch `release/3.2`; artifact `/nix/store/5pfpqrg6mggb3xamkms7zv3m2zr65pg3-teleagent-3.2.0`, NAR `sha256-HaF//+f5rInEnSj2LbgqX8r13/+v7AbqApeToGcjjZQ=`; the PDF acceptance report `TeleAgent-NixOS-验收报告.pdf` is retained as a historical archive.
- **Engineering**: `scripts/update.sh`, `tests/gen-baseline.sh` (baseline + asar metadata), `scripts/check-upstream.sh`, `.github/workflows/{ci,release,upstream-watch}.yml`, optional NixOS/Home-Manager modules.
- **Optional / not covered**: Wayland session (T41) needs another compositor; future-version in-app auto-update verification; Home-Manager module not run in a real HM environment; standalone 3.4.0 PDF report (currently 3.2 historical report + release notes).
- **Repo notes**: `TeleAgent-*.deb`, `result*`, `.temp/`, and `evidence/` are excluded via `.gitignore`; source/scripts/baselines/docs/workflows are committed.

> AI生成
