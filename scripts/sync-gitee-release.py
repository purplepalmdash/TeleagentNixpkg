#!/usr/bin/env python3
"""Sync one GitHub Release (tag/version) to Gitee, including release attachments.

Usage:
  GITEE_TOKEN=... python3 scripts/sync-gitee-release.py <tag> <version> <assets_dir>

Notes:
- Gitee limits: single attachment <= 100 MiB (100 MB decimal), total attachments per
  repository <= 1 GiB (community edition). The Nix closure asset (~574 MB for 3.3.0)
  is therefore split into 90 MiB parts named
  `teleagent-<version>-x86_64-linux.closure.zst.part-NN`.
- To stay within the Gitee attachment quota, closure parts belonging to *other*
  releases are removed before uploading the current version's closure parts. Small
  assets (reports, baselines, PDFs, ...) are kept on every release.
- Branch/tag Git data itself is synced by .github/workflows/sync-gitee.yml; this
  script also ensures the tag exists on Gitee before creating the release.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request

owner = os.environ.get("GITEE_OWNER", "dash1218")
repo = os.environ.get("GITEE_REPO", "teleagent-nixpkg")
token = os.environ.get("GITEE_TOKEN", "")
if not token:
    sys.exit("GITEE_TOKEN is required")

if len(sys.argv) < 2:
    sys.exit("usage: sync-gitee-release.py TAG [VERSION] [ASSETS_DIR]")
tag = sys.argv[1]
version = sys.argv[2] if len(sys.argv) > 2 else tag.lstrip("v")
assets_dir = sys.argv[3] if len(sys.argv) > 3 else "gitee-assets"
assets_dir = os.path.abspath(assets_dir)

API = f"https://gitee.com/api/v5/repos/{owner}/{repo}"
CLOSURE_RE = re.compile(r"^teleagent-.*\.closure\.zst(\.part-\d+)?$")
PART_SIZE = "90M"
UPLOAD_CLOSURE = os.environ.get("GITEE_UPLOAD_CLOSURE", "0") == "1"
GITHUB_REPO = os.environ.get("GITHUB_REPOSITORY", "purplepalmdash/TeleagentNixpkg")


def redact(text):
    return str(text).replace(token, "<redacted>")


def api(method, path, params=None, json_body=None):
    q = dict(params or {})
    q["access_token"] = token
    url = f"{API}{path}?{urllib.parse.urlencode(q)}"
    if json_body is not None:
        json_body = dict(json_body)
        json_body.setdefault("access_token", token)
        data = json.dumps(json_body).encode()
        headers = {"Accept": "application/json", "Content-Type": "application/json"}
    else:
        data = None
        headers = {"Accept": "application/json"}
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=120) as resp:
            raw = resp.read()
            try:
                body = json.loads(raw.decode()) if raw else None
            except Exception:
                body = raw.decode(errors="replace")
            return resp.status, body
    except urllib.error.HTTPError as e:
        raw = e.read().decode(errors="replace")
        try:
            body = json.loads(raw)
        except Exception:
            body = raw
        return e.code, body


def ensure_tag_on_gitee():
    """Push the release tag to Gitee if we are in a git checkout and have it locally."""
    try:
        subprocess.run(["git", "rev-parse", "--git-dir"], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        return
    subprocess.run(["git", "fetch", "origin", f"refs/tags/{tag}:refs/tags/{tag}", "--force"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    chk = subprocess.run(["git", "rev-parse", "-q", "--verify", f"refs/tags/{tag}"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if chk.returncode != 0:
        print(f"WARN: local tag {tag} not found; skipping git tag push")
        return
    print(f"== push tag {tag} to Gitee")
    env = dict(os.environ)
    env["GITEE_TOKEN"] = token
    cmd = ["git", "-c",
           f"url.https://{owner}:{token}@gitee.com/.insteadOf=https://gitee.com/",
           "push", f"https://gitee.com/{owner}/{repo}.git",
           f"refs/tags/{tag}:refs/tags/{tag}", "--force"]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        print("WARN: git tag push failed:", redact((res.stderr or res.stdout).strip()[-300:]))
    else:
        print((res.stdout or res.stderr).strip()[-300:])


def release_body():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    p = os.path.join(root, "docs", "releases", f"{version}.md")
    if os.path.exists(p):
        body = open(p, encoding="utf-8").read()
    else:
        body = (f"# TeleAgent {version} for NixOS\n\n"
                f"Cloud-built in GitHub Actions; see {tag} release assets.")
    closure = f"teleagent-{version}-x86_64-linux.closure.zst"
    gh_base = f"https://github.com/{GITHUB_REPO}/releases/download/{tag}"
    if not UPLOAD_CLOSURE:
        body += (
            "\n\n---\n\n"
            "### 云端构建闭包下载（GitHub Release）\n\n"
            "Gitee 社区版限制单个附件 ≤ 100 MB、每仓库附件总量 ≤ 1 GiB，且跨区上传 574 MB 闭包不稳定，"
            "因此完整的 Nix 闭包保留在 GitHub Release：\n\n"
            f"- [{closure}]({gh_base}/{closure})\n"
            f"- [build-info.txt]({gh_base}/build-info.txt)\n"
            f"- [SHA256SUMS.txt]({gh_base}/SHA256SUMS.txt)\n\n"
            "如需将完整闭包也保存到国内：可在国内网络机器上设置 `GITEE_TOKEN` 与 "
            "`GITEE_UPLOAD_CLOSURE=1` 后运行 `scripts/sync-gitee-release.py <tag> <version> <assets_dir>` "
            "（会按 90 MiB 分卷上传，并替换旧版本的闭包分卷）。"
        )
    return body


def find_release():
    status, data = api("GET", f"/releases/tags/{urllib.parse.quote(tag)}")
    if status == 200 and isinstance(data, dict) and data.get("id"):
        return data
    print(f"Gitee release for {tag} not found (status={status}); creating")
    payload = {
        "tag_name": tag,
        "name": f"TeleAgent {version} for NixOS",
        "body": release_body(),
        "prerelease": False,
        "target_commitish": "main",
    }
    status, data = api("POST", "/releases", json_body=payload)
    if status not in (200, 201) or not isinstance(data, dict):
        raise RuntimeError(f"create Gitee release failed: status={status} body={redact(str(data)[:500])}")
    print(f"created Gitee release id={data.get('id')} tag={data.get('tag_name')}")
    return data


def update_release(rel):
    payload = {
        "tag_name": tag,
        "name": f"TeleAgent {version} for NixOS",
        "body": release_body(),
        "prerelease": False,
    }
    status, data = api("PATCH", f"/releases/{rel['id']}", json_body=payload)
    if status == 200:
        print("updated Gitee release notes")
    else:
        print(f"WARN: update Gitee release notes failed: status={status} body={redact(str(data)[:300])}")


def list_releases():
    out = []
    page = 1
    while True:
        status, data = api("GET", "/releases", params={"per_page": 100, "page": page})
        if status != 200 or not isinstance(data, list) or not data:
            break
        out.extend(data)
        if len(data) < 100:
            break
        page += 1
    return out


def list_attachments(rid):
    out = []
    page = 1
    while True:
        status, data = api("GET", f"/releases/{rid}/attach_files",
                           params={"per_page": 100, "page": page})
        if status != 200 or not isinstance(data, list) or not data:
            break
        out.extend(data)
        if len(data) < 100:
            break
        page += 1
    return out


def delete_attachment(rid, aid, name):
    status, data = api("DELETE", f"/releases/{rid}/attach_files/{aid}")
    if status in (200, 204):
        print(f"  deleted {name} (release {rid}, id={aid})")
    else:
        print(f"  WARN: delete {name} failed status={status} body={redact(str(data)[:200])}")


def upload_file(rid, path, name):
    url = f"{API}/releases/{rid}/attach_files"
    res = subprocess.run(
        ["curl", "-sS", "-f", "-X", "POST", "-H", "Expect:",
         "--connect-timeout", "30", "--max-time", "900",
         "-F", f"access_token={token}", "-F", f"file=@{path}",
         "-o", "/tmp/gitee-upload.json", "-w", "%{http_code}", url],
        capture_output=True, text=True)
    status = (res.stdout or "").strip()
    try:
        resp = json.loads(open("/tmp/gitee-upload.json").read())
    except Exception:
        resp = {}
    if res.returncode != 0 or status not in ("200", "201"):
        raise RuntimeError(f"upload {name} failed http={status} rc={res.returncode} body={redact(str(resp)[:400])} {redact(res.stderr[-200:])}")
    print(f"  uploaded {name} size={resp.get('size', os.path.getsize(path))} id={resp.get('id')}")


def main():
    if not os.path.isdir(assets_dir):
        sys.exit(f"assets dir not found: {assets_dir}")

    ensure_tag_on_gitee()
    rel = find_release()
    rid = rel["id"]
    update_release(rel)

    existing = {a["name"]: a for a in list_attachments(rid) if isinstance(a, dict) and a.get("name")}

    # 1) Split closure into <=100MB parts (90 MiB chunks) only if explicitly enabled
    closure = os.path.join(assets_dir, f"teleagent-{version}-x86_64-linux.closure.zst")
    part_dir = tempfile.mkdtemp(prefix="gitee-closure-parts-")
    closure_files = []
    try:
        if UPLOAD_CLOSURE and os.path.isfile(closure):
            base = os.path.join(part_dir, os.path.basename(closure) + ".part-")
            subprocess.run(["split", "-b", PART_SIZE, "-d", "-a", "2", closure, base], check=True)
            closure_files = sorted(os.path.join(part_dir, f) for f in os.listdir(part_dir))
            print(f"== closure split into {len(closure_files)} parts (<= {PART_SIZE} each)", flush=True)
        elif os.path.isfile(closure):
            print("== closure upload skipped (default); GitHub link added to release notes", flush=True)
        else:
            print("WARN: closure asset missing in assets dir; only small assets will sync", flush=True)

        # 2) Delete closure parts belonging to any release (quota + refresh)
        if closure_files:
            print("== prune old closure parts on Gitee releases (attachment quota <= 1 GiB/repo)")
            for r in list_releases():
                r_id = r.get("id")
                if not r_id:
                    continue
                for a in list_attachments(r_id):
                    if CLOSURE_RE.match(a.get("name", "")):
                        delete_attachment(r_id, a.get("id"), a.get("name"))

        # 3) Build upload list: small assets + closure parts
        uploads = []
        for fn in sorted(os.listdir(assets_dir)):
            fp = os.path.join(assets_dir, fn)
            if not os.path.isfile(fp):
                continue
            if fn == os.path.basename(closure):
                continue
            if CLOSURE_RE.match(fn):
                continue
            uploads.append((fp, fn))
        for fp in closure_files:
            uploads.append((fp, os.path.basename(fp)))

        # 4) Upload (skip unchanged same-name/size; replace changed)
        for fp, name in uploads:
            size = os.path.getsize(fp)
            old = existing.get(name)
            if old and int(old.get("size", -1)) == size:
                print(f"  skip unchanged {name} ({size} bytes)")
                continue
            if old:
                delete_attachment(rid, old.get("id"), name)
            upload_file(rid, fp, name)

        print("== Gitee release sync done")
        print(f"release: https://gitee.com/{owner}/{repo}/releases/tag/{tag}")
        final = list_attachments(rid)
        print("attachments:")
        for a in final:
            print(f"  - {a.get('name')} ({a.get('size')} bytes)")
    finally:
        shutil.rmtree(part_dir, ignore_errors=True)
        try:
            os.remove("/tmp/gitee-upload.json")
        except OSError:
            pass


if __name__ == "__main__":
    main()