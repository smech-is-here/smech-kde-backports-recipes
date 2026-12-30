#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Refresh packages/24.04/<source>/ from the public smech-kde PPA.

Usage: python3 -I tools/sync.py <repository directory> [source ...]
Needs no Launchpad account: it only reads public data.
"""
import json, os, shutil, subprocess, sys, tarfile, tempfile, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

PPA = "https://api.launchpad.net/devel/~smech-loves-linux/+archive/ubuntu/smech-kde"
SERIES = "24.04"


def fetch(url):
    for attempt in range(5):
        try:
            with urllib.request.urlopen(url, timeout=120) as r:
                return r.read()
        except Exception:
            if attempt == 4:
                raise
            time.sleep(5 * (attempt + 1))


def sources():
    newest = {}
    for status in ("Published", "Pending"):
        url = PPA + "?" + urllib.parse.urlencode({"ws.op": "getPublishedSources", "status": status, "ws.size": 100})
        while url:
            page = json.loads(fetch(url))
            for s in page["entries"]:
                name = s["source_package_name"]
                if name not in newest or s["date_created"] > newest[name]["date_created"]:
                    newest[name] = s
            url = page.get("next_collection_link")
    return newest


def safe_name(name):
    if not name or name.startswith(".") or "/" in name or "\\" in name:
        raise ValueError("unexpected name %r" % name)
    return name


def recipe(item, root):
    name, entry = item
    out = os.path.join(root, "packages", SERIES, safe_name(name))
    # Only act when the PPA moved. A debian/ edited here but not yet uploaded
    # keeps the old Version in source.txt, so it is not overwritten.
    try:
        with open(os.path.join(out, "source.txt")) as fh:
            if "Version: %s\n" % entry["source_package_version"] in fh.read():
                return name, None
    except FileNotFoundError:
        pass
    urls = json.loads(fetch(entry["self_link"] + "?ws.op=sourceFileUrls"))
    files = {safe_name(urllib.parse.unquote(u.rsplit("/", 1)[1])): u for u in urls}
    tarballs = [f for f in files if ".debian.tar." in f]
    old_format = any(f.endswith(".diff.gz") for f in files)
    if old_format:  # source format 1.0: only dpkg-source can rebuild debian/
        with tempfile.TemporaryDirectory() as tmp:
            for f, u in files.items():
                with open(os.path.join(tmp, f), "wb") as fh:
                    fh.write(fetch(u))
            dsc = next(f for f in files if f.endswith(".dsc"))
            subprocess.run(["dpkg-source", "--no-check", "--skip-patches", "-x", dsc, "x"],
                           cwd=tmp, check=True, capture_output=True)
            shutil.rmtree(out, ignore_errors=True)
            os.makedirs(out)
            shutil.copytree(os.path.join(tmp, "x", "debian"), os.path.join(out, "debian"), symlinks=True)
        write_source(out, name, entry, files)
        return name, None
    if not tarballs:  # native package: debian/ is inside the only tarball
        tarballs = [f for f in files if ".tar." in f and not f.endswith(".asc")]
    if len(tarballs) != 1:
        return name, "no single debian tarball: %s" % sorted(files)
    with tempfile.TemporaryDirectory() as tmp:
        archive = os.path.join(tmp, "a.tar")
        with open(archive, "wb") as fh:
            fh.write(fetch(files[tarballs[0]]))
        dest = os.path.join(tmp, "x")
        with tarfile.open(archive) as tar:
            members = []
            for m in tar.getmembers():
                parts = m.name.split("/")
                if parts[0] != "debian":
                    parts = parts[1:]
                if parts and parts[0] == "debian" and (m.isfile() or m.isdir() or m.issym()):
                    m.name = "/".join(parts)
                    members.append(m)
            if not members:
                return name, "no debian/ directory in " + tarballs[0]
            tar.extractall(dest, members=members, filter="data")
        shutil.rmtree(out, ignore_errors=True)
        os.makedirs(out)
        shutil.move(os.path.join(dest, "debian"), os.path.join(out, "debian"))
    write_source(out, name, entry, files)
    return name, None


def write_source(out, name, entry, files):
    with open(os.path.join(out, "source.txt"), "w", newline="\n") as fh:
        fh.write("Source: %s\nVersion: %s\n" % (name, entry["source_package_version"]))
        fh.write("Files:\n" + "".join(" %s\n" % files[f] for f in sorted(files)))


def main():
    root, wanted = sys.argv[1], set(sys.argv[2:])
    todo = [i for i in sorted(sources().items()) if not wanted or i[0] in wanted]
    print("sources:", len(todo), flush=True)
    failed = []
    with ThreadPoolExecutor(8) as pool:
        def one(item):
            try:
                return recipe(item, root)
            except Exception as e:
                return item[0], repr(e)

        for n, (name, err) in enumerate(pool.map(one, todo), 1):
            if err:
                failed.append((name, err))
            if n % 100 == 0:
                print("done", n, flush=True)
    for name, err in failed:
        print("FAILED", name, err)
    print("finished:", len(todo) - len(failed), "ok,", len(failed), "failed")


if __name__ == "__main__":
    main()
