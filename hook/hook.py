#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""GitHub push webhook: upload every recipe whose changelog version is new.

Runs the upload.sh installed next to this file, never the one in the repository,
so a push cannot change the code that holds the signing key.
"""
import hashlib, hmac, http.server, json, os, queue, subprocess, threading

REPO = "https://github.com/smech-is-here/smech-kde-backports-recipes.git"
DATA = "/data"
CLONE = DATA + "/repo"
STATE = DATA + "/last-commit"
KEY = "/key/lp.asc"
HERE = os.path.dirname(os.path.abspath(__file__))
jobs = queue.Queue()


def git(*args):
    return subprocess.run(["git", "-C", CLONE, *args], check=True, capture_output=True, text=True).stdout.strip()


def process():
    if not os.path.isdir(CLONE + "/.git"):
        subprocess.run(["git", "clone", "-q", REPO, CLONE], check=True)
    git("fetch", "-q", "origin", "main")
    git("reset", "-q", "--hard", "origin/main")
    head = git("rev-parse", "HEAD")
    if not os.path.exists(STATE):
        with open(STATE, "w") as fh:
            fh.write(head)
        print("starting at", head, flush=True)
        return
    with open(STATE) as fh:
        last = fh.read().strip()
    if head == last:
        return
    changed = git("diff", "--name-only", last, head, "--", "packages").split("\n")
    dirs = sorted({"/".join(p.split("/")[:3]) for p in changed if p.count("/") >= 3})
    dirs = [d for d in dirs if os.path.isdir(os.path.join(CLONE, d))]
    print("push", head[:12], "packages:", len(dirs), flush=True)
    env = dict(os.environ, UPLOADED_LOG=DATA + "/uploaded.log")
    have_key = os.path.exists(KEY)
    if have_key:
        with open(KEY) as fh:
            env["LP_SIGNING_KEY"] = fh.read()
    ok = True
    if len(dirs) > 20:
        print("more than 20 packages changed: not uploading, do them by hand", flush=True)
    elif dirs:
        ok = subprocess.run(["bash", HERE + "/upload.sh", *dirs], cwd=CLONE, env=env).returncode == 0
    subprocess.run(["rm", "-rf", CLONE + "/out"], check=True)
    # Without a key, or after a failure, the same range is tried again on the next push.
    if ok and have_key:
        with open(STATE, "w") as fh:
            fh.write(head)


def worker():
    while True:
        jobs.get()
        try:
            process()
        except Exception as e:
            print("ERROR", repr(e), flush=True)


class Handler(http.server.BaseHTTPRequestHandler):
    timeout = 30

    def reply(self, code, text):
        self.send_response(code)
        self.end_headers()
        self.wfile.write(text.encode())

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        if not 0 < length <= 25 * 1024 * 1024:
            return self.reply(400, "bad length")
        body = self.rfile.read(length)
        want = "sha256=" + hmac.new(os.environb[b"WEBHOOK_SECRET"], body, hashlib.sha256).hexdigest()
        if not hmac.compare_digest(want.encode(), (self.headers.get("X-Hub-Signature-256") or "").encode()):
            return self.reply(403, "bad signature")
        event = self.headers.get("X-GitHub-Event")
        if event == "push" and json.loads(body).get("ref") == "refs/heads/main":
            jobs.put(1)
            return self.reply(202, "queued")
        self.reply(200, "ignored")


if __name__ == "__main__":
    threading.Thread(target=worker, daemon=True).start()
    jobs.put(1)
    http.server.ThreadingHTTPServer(("0.0.0.0", 8924), Handler).serve_forever()
