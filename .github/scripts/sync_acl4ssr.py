#!/usr/bin/env python3
"""Sync the bundled ACL4SSR templates and rule lists from the official repo."""

import io
import os
import shutil
import sys
import tarfile
import tempfile
import time
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEFAULT_URL = (
    "https://codeload.github.com/ACL4SSR/ACL4SSR/tar.gz/refs/heads/master"
)
ASSET_ROOT = os.path.join(ROOT, "assets", "acl4ssr")
CONFIG_DIR = os.path.join(ASSET_ROOT, "config")
RULES_DIR = os.path.join(ASSET_ROOT, "rules")
PUBSPEC = os.path.join(ROOT, "pubspec.yaml")


def download(url, dest, attempts=4):
    last = None
    for attempt in range(1, attempts + 1):
        try:
            req = urllib.request.Request(
                url, headers={"User-Agent": "flclash-acl4ssr-sync"}
            )
            with urllib.request.urlopen(req, timeout=90) as resp, io.open(
                dest, "wb"
            ) as out:
                shutil.copyfileobj(resp, out)
            if os.path.getsize(dest) > 0:
                return
        except Exception as exc:  # noqa: BLE001
            last = exc
            print(
                "download attempt %d/%d failed: %s" % (attempt, attempts, exc),
                flush=True,
            )
            time.sleep(3 * attempt)
    raise SystemExit("failed to download %s: %s" % (url, last))


def extract_safe(archive, dest):
    with tarfile.open(archive, "r:*") as tar:
        for member in tar.getmembers():
            target = os.path.abspath(os.path.join(dest, member.name))
            if not target.startswith(os.path.abspath(dest) + os.sep):
                raise SystemExit("unsafe archive path: %s" % member.name)
        try:
            tar.extractall(dest, filter="data")
        except TypeError:
            tar.extractall(dest)


def update_pubspec():
    with io.open(PUBSPEC, encoding="utf-8") as handle:
        lines = handle.read().splitlines()

    entries = ["    - assets/acl4ssr/", "    - assets/acl4ssr/config/", "    - assets/acl4ssr/rules/"]
    rules_dirs = []
    for base, dirs, files in os.walk(RULES_DIR):
        dirs.sort()
        if any(name.endswith(".list") for name in files):
            rel = os.path.relpath(base, RULES_DIR)
            if rel != ".":
                rules_dirs.append(rel.replace(os.sep, "/"))
    for rel in sorted(rules_dirs):
        entries.append("    - assets/acl4ssr/rules/%s/" % rel)

    out = []
    inserted = False
    skipping = False
    for line in lines:
        if line.startswith("    - assets/acl4ssr/"):
            if not inserted:
                out.extend(entries)
                inserted = True
            skipping = True
            continue
        if skipping:
            skipping = False
        out.append(line)
    if not inserted:
        for index, line in enumerate(out):
            if line.strip() == "assets:":
                out[index + 1 : index + 1] = entries
                inserted = True
                break
    if not inserted:
        raise SystemExit("could not find flutter assets list in pubspec.yaml")
    with io.open(PUBSPEC, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(out) + "\n")


def main():
    url = os.environ.get("ACL4SSR_TARBALL_URL", DEFAULT_URL)
    with tempfile.TemporaryDirectory() as tmp:
        archive = os.path.join(tmp, "acl4ssr.tar.gz")
        print("downloading", url, flush=True)
        download(url, archive)
        extract_dir = os.path.join(tmp, "src")
        os.makedirs(extract_dir)
        extract_safe(archive, extract_dir)
        tops = [os.path.join(extract_dir, n) for n in os.listdir(extract_dir)]
        tops = [p for p in tops if os.path.isdir(p)]
        if not tops:
            raise SystemExit("empty ACL4SSR archive")
        top = tops[0]
        clash = os.path.join(top, "Clash")
        config = os.path.join(clash, "config")
        if not os.path.isdir(config):
            raise SystemExit("CLASH config dir missing in ACL4SSR archive")

        if os.path.isdir(CONFIG_DIR):
            shutil.rmtree(CONFIG_DIR)
        if os.path.isdir(RULES_DIR):
            shutil.rmtree(RULES_DIR)
        os.makedirs(CONFIG_DIR)
        os.makedirs(RULES_DIR)

        ini_count = 0
        for name in sorted(os.listdir(config)):
            if name.endswith(".ini"):
                shutil.copy2(os.path.join(config, name), os.path.join(CONFIG_DIR, name))
                ini_count += 1

        list_count = 0
        for base, dirs, files in os.walk(clash):
            rel_dir = os.path.relpath(base, clash).replace(os.sep, "/")
            if rel_dir == "config" or rel_dir.startswith("config/"):
                dirs[:] = []
                continue
            for name in sorted(files):
                if not name.endswith(".list"):
                    continue
                source = os.path.join(base, name)
                rel = os.path.relpath(source, clash)
                target = os.path.join(RULES_DIR, rel)
                os.makedirs(os.path.dirname(target), exist_ok=True)
                shutil.copy2(source, target)
                list_count += 1

        licence = os.path.join(top, "LICENCE")
        if os.path.isfile(licence):
            shutil.copy2(licence, os.path.join(ASSET_ROOT, "LICENCE"))

        update_pubspec()
        print("synced %d configs, %d rule lists" % (ini_count, list_count), flush=True)
        if ini_count == 0 or list_count == 0:
            raise SystemExit("ACL4SSR sync produced no files")


if __name__ == "__main__":
    main()
