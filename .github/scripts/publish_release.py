#!/usr/bin/env python3
"""Publish the fork's build files to the rolling GitHub release."""

import hashlib
import io
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.github.com"
UPLOADS = "https://uploads.github.com"


def env(name, default=""):
    return os.environ.get(name, default).strip()


TOKEN = env("GITHUB_TOKEN") or env("GH_TOKEN")
REPO = env("GITHUB_REPOSITORY") or env("RELEASE_REPO")
TAG = env("RELEASE_TAG", "fork-latest")
TITLE = env("RELEASE_TITLE", "FlClash Fork (latest build)")
SHA = env("BUILD_SHA") or env("GITHUB_SHA")
RUN_URL = env("RUN_URL")
BODY = env("RELEASE_BODY")


def headers(extra=None):
    result = {
        "Authorization": "Bearer " + TOKEN,
        "Accept": "application/vnd.github+json",
        "User-Agent": "flclash-fork-release",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    if extra:
        result.update(extra)
    return result


def request_json(method, url, payload=None, ok=(200, 201), retries=5):
    last = None
    for attempt in range(retries):
        data = None
        extra = {}
        if payload is not None:
            data = json.dumps(payload).encode("utf-8")
            extra["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers(extra), method=method)
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw = resp.read()
                return resp.status, (json.loads(raw) if raw else None)
        except urllib.error.HTTPError as error:
            detail = ""
            try:
                detail = error.read().decode("utf-8", "replace")[:500]
            except Exception:
                pass
            if error.code in ok:
                return error.code, None
            last = "%s %s" % (error, detail)
            if error.code in (401, 403, 404):
                break
        except Exception as error:  # network flake
            last = error
        time.sleep(3 + attempt * 3)
    raise SystemExit("%s %s failed: %s" % (method, url, last))


def sha256_of(path):
    digest = hashlib.sha256()
    with io.open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def delete_release_by_tag():
    status, release = request_json(
        "GET",
        "%s/repos/%s/releases/tags/%s" % (API, REPO, urllib.parse.quote(TAG)),
        ok=(200, 404),
    )
    if status == 200 and release:
        request_json(
            "DELETE",
            "%s/repos/%s/releases/%s" % (API, REPO, release["id"]),
            ok=(204, 404),
        )
        print("deleted old release", release["id"], flush=True)
    request_json(
        "DELETE",
        "%s/repos/%s/git/refs/tags/%s" % (API, REPO, urllib.parse.quote(TAG)),
        ok=(204, 404, 422),
    )


def create_release():
    payload = {
        "tag_name": TAG,
        "name": TITLE,
        "body": BODY,
        "draft": False,
        "prerelease": False,
        "make_latest": "true",
    }
    if SHA:
        payload["target_commitish"] = SHA
    status, release = request_json(
        "POST", "%s/repos/%s/releases" % (API, REPO), payload, ok=(201,)
    )
    if not release:
        raise SystemExit("could not create release %s" % TAG)
    return release


def upload_asset(upload_url, path, name):
    size = os.path.getsize(path)
    for attempt in range(1, 5):
        try:
            with io.open(path, "rb") as handle:
                data = handle.read()
            req = urllib.request.Request(
                upload_url + "?name=" + urllib.parse.quote(name),
                data=data,
                headers=headers(
                    {
                        "Content-Type": "application/octet-stream",
                        "Content-Length": str(size),
                    }
                ),
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=1800) as resp:
                body = json.loads(resp.read())
                print(
                    "uploaded %s (%d bytes) -> %s"
                    % (name, size, body.get("browser_download_url")),
                    flush=True,
                )
                return body
        except Exception as error:
            print("upload attempt %d failed for %s: %s" % (attempt, name, error), flush=True)
            time.sleep(5 * attempt)
    raise SystemExit("failed to upload %s" % name)


def collect_files(paths):
    files = []
    for path in paths:
        if os.path.isdir(path):
            for name in sorted(os.listdir(path)):
                full = os.path.join(path, name)
                if os.path.isfile(full) and name.endswith((".apk", ".exe", ".zip")):
                    if name in (
                        "FlClash-Android-apks.zip",
                        "FlClash-Windows-x64.zip",
                        "FlClash-Windows-arm64.zip",
                    ):
                        continue
                    files.append(full)
        elif os.path.isfile(path):
            files.append(path)
    return files


def main():
    if not TOKEN or not REPO:
        raise SystemExit("GITHUB_TOKEN and GITHUB_REPOSITORY are required")
    paths = sys.argv[1:] or ["dist"]
    files = collect_files(paths)
    if not files:
        raise SystemExit("no release files found in %s" % paths)
    sums_path = os.path.join(os.path.dirname(files[0]), "SHA256SUMS")
    with io.open(sums_path, "w", encoding="utf-8", newline="\n") as out:
        for path in files:
            out.write("%s  %s\n" % (sha256_of(path), os.path.basename(path)))
    files.append(sums_path)

    body = BODY
    if not body:
        lines = [
            "FlClash fork build for Android and Windows.",
            "",
            "- Commit: `%s`" % (SHA or "unknown"),
            "- ACL4SSR templates and rules are synced from `ACL4SSR/ACL4SSR` master on every build.",
        ]
        if RUN_URL:
            lines.append("- Build run: %s" % RUN_URL)
        lines += [
            "",
            "Artifacts include Android APKs (arm64-v8a, armeabi-v7a, x86_64), Windows x64 and Windows ARM64 setup executables and portable zips.",
        ]
        body = "\n".join(lines)

    delete_release_by_tag()
    release = create_release()
    upload_url = release["upload_url"].split("{")[0]
    for path in files:
        upload_asset(upload_url, path, os.path.basename(path))
    print("release ready:", release.get("html_url"), flush=True)


if __name__ == "__main__":
    main()
