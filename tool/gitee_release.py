#!/usr/bin/env python3
"""Stage and verify a stable release mirror using only the Gitee Open API."""

import hashlib
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")
MAX_ASSET = 100_000_000
RETRYABLE = {408, 429, 500, 502, 503, 504}


class InsecureRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        target = urlsplit(newurl)
        if target.scheme != "https" or target.username or target.password:
            raise RuntimeError("Gitee returned an invalid download redirect")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class Mirror:
    def __init__(self, owner, repo, tag, directory, token):
        if not all(re.fullmatch(r"[A-Za-z0-9_.-]+", part) and part not in (".", "..")
                   for part in (owner, repo)):
            raise ValueError("Invalid Gitee repository coordinates")
        if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag) or not token:
            raise ValueError("A stable tag and GITEE_TOKEN are required")
        self.base = f"https://gitee.com/api/v5/repos/{owner}/{repo}"
        self.download = f"https://gitee.com/{owner}/{repo}/releases/download/{tag}"
        self.tag = tag
        self.directory = directory
        self.token = token
        self.anonymous = build_opener(InsecureRedirect())

    def api(self, path="", *, method="GET", form=None, file=None, authenticated=True):
        headers = {"Accept": "application/json", "User-Agent": "NG-Accounting-Release"}
        if authenticated:
            headers["Authorization"] = f"Bearer {self.token}"
        data = None
        if file:
            return self.send_attachment(path, file)
        if form is not None:
            headers["Content-Type"] = "application/x-www-form-urlencoded"
            data = urlencode(form).encode()
        request = Request(self.base + path, headers=headers, method=method, data=data)
        # Never forward the authenticated request or its header to a different host.
        class Direct(HTTPRedirectHandler):
            def redirect_request(self, req, fp, code, msg, headers, newurl):
                return None

        with build_opener(Direct()).open(request, timeout=90) as response:
            return json.load(response)

    def send_attachment(self, path, file):
        # Supply the documented form credential via stdin, outside argv and logs.
        config = "form-string = " + json.dumps(f"access_token={self.token}") + "\n"
        # Hosted runners can sustain low throughput to the regional upload endpoint.
        # Allow that transfer to finish while bounding connections with no useful progress.
        deadline = max(120, min(7200, 120 + file.stat().st_size // 8500))
        result = subprocess.run(
            ["curl", "--config", "-", "--silent", "--connect-timeout", "15",
             "--max-time", str(deadline), "--speed-time", "120", "--speed-limit", "4096",
             "--write-out", "\n%{http_code} %{size_upload}", "--output", "-",
             "--form", f"file=@{file}", self.base + path],
            input=config, text=True, encoding="utf8", errors="replace", capture_output=True,
            timeout=deadline + 15, check=False,
        )
        response, _, stats = result.stdout.rpartition("\n")
        fields = stats.split()
        code = int(fields[0]) if len(fields) == 2 and fields[0].isdigit() else 0
        sent = fields[1] if len(fields) == 2 and fields[1].isdigit() else "unknown"
        if result.returncode or not code:
            print(f"Gitee upload transport code {result.returncode}, sent {sent} bytes", flush=True)
            raise URLError("Upload transport unavailable")
        if not 200 <= code < 300:
            print(f"Gitee upload HTTP {code}, sent {sent} bytes", flush=True)
            raise HTTPError(self.base + path, code, "Upload refused", {}, None)
        return json.loads(response)

    def get_release(self):
        try:
            return self.api(f"/releases/tags/{self.tag}")
        except HTTPError as error:
            if error.code == 404:
                return None
            raise

    def release(self, github_sha, notes):
        marker = f"<!-- GitHub source: {github_sha} -->"
        for attempt in range(4):
            try:
                release = self.get_release()
                if release is None:
                    branch = self.api("/branches/main")
                    release = self.api("/releases", method="POST", form={
                        "tag_name": self.tag, "name": self.tag,
                        "target_commitish": branch["commit"]["sha"],
                        "prerelease": "true", "body": notes + "\n\n" + marker,
                    })
                if release["tag_name"] != self.tag or marker not in release.get("body", ""):
                    raise RuntimeError("Existing Gitee release refers to different source")
                return release
            except (HTTPError, URLError, TimeoutError) as error:
                self.retry(error, attempt, conflict=True)
        raise AssertionError()

    @staticmethod
    def retry(error, attempt, *, conflict=False):
        if attempt == 3 or (isinstance(error, HTTPError) and error.code not in RETRYABLE and
                            not (conflict and error.code in (400, 409, 422))):
            raise error
        time.sleep(2 ** attempt)

    def verify(self, artifact):
        url = self.download + "/" + quote(artifact.name)
        expected_size = artifact.stat().st_size
        with artifact.open("rb") as local:
            digest = hashlib.file_digest(local, "sha256").hexdigest()
        for attempt in range(4):
            try:
                request = Request(url, headers={"Accept-Encoding": "identity",
                                                "User-Agent": "NG-Accounting-Release"})
                with self.anonymous.open(request, timeout=120) as response:
                    if response.headers.get("Content-Encoding", "identity") != "identity":
                        raise RuntimeError("Unexpected Gitee encoding")
                    remote = hashlib.sha256()
                    received = 0
                    while chunk := response.read(1024 * 1024):
                        received += len(chunk)
                        if received > expected_size:
                            raise RuntimeError(f"Gitee size mismatch for {artifact.name}")
                        remote.update(chunk)
                    if received != expected_size or remote.hexdigest() != digest:
                        raise RuntimeError(f"Gitee bytes differ for {artifact.name}")
                return
            except HTTPError as error:
                if error.code == 404 and attempt < 3:
                    time.sleep(2 ** attempt)
                else:
                    self.retry(error, attempt)
            except (URLError, TimeoutError) as error:
                self.retry(error, attempt)

    def upload(self, release_id, artifact):
        path = f"/releases/{int(release_id)}/attach_files"
        if not 0 < artifact.stat().st_size <= MAX_ASSET:
            raise RuntimeError(f"{artifact.name} exceeds Gitee's individual attachment limit")
        for attempt in range(4):
            try:
                assets = self.api(path + "?per_page=100")
                matches = [asset for asset in assets if asset.get("name") == artifact.name]
                if len(matches) > 1:
                    raise RuntimeError(f"Duplicate Gitee attachment {artifact.name}")
                if not matches:
                    print(f"Uploading Gitee attachment {artifact.name} ({artifact.stat().st_size} bytes)", flush=True)
                    self.api(path, method="POST", file=artifact)
                break
            except (HTTPError, URLError, TimeoutError) as error:
                self.retry(error, attempt, conflict=True)
        self.verify(artifact)
        print(f"Verified Gitee attachment {artifact.name}", flush=True)

    def prepare(self, source, notes):
        info = self.api(authenticated=False)
        if info.get("private") is not False:
            raise RuntimeError("Gitee distribution repository must allow anonymous access")
        release = self.release(source, notes)
        def publish_variant(abi):
            for suffix in (".apk", ".apk.sha256"):
                self.upload(release["id"], self.directory / f"ng-jizhang-{abi}{suffix}")

        # Separate filenames make retries independent. Wait for all three verified
        # variants before making any stable discovery data public.
        with ThreadPoolExecutor(max_workers=len(ABIS)) as workers:
            list(workers.map(publish_variant, ABIS))
        return release

    def promote(self, release_id):
        self.upload(release_id, self.directory / "stable.json")
        for attempt in range(4):
            try:
                current = self.get_release()
                if not current or current["id"] != release_id:
                    raise RuntimeError("Gitee release disappeared during promotion")
                if current["prerelease"]:
                    # Gitee's edit endpoint requires the existing release fields even
                    # when the prerelease flag is the only field being changed.
                    self.api(f"/releases/{release_id}", method="PATCH", form={
                        "tag_name": current["tag_name"], "name": current["name"],
                        "body": current["body"], "prerelease": "false",
                    })
                live = self.api("/releases/latest", authenticated=False)
                if live.get("tag_name") != self.tag or live.get("prerelease") is not False:
                    raise RuntimeError("Anonymous Gitee latest release not yet promoted")
                return
            except (HTTPError, URLError, TimeoutError) as error:
                self.retry(error, attempt)
            except RuntimeError:
                if attempt == 3:
                    raise
                time.sleep(2 ** attempt)


def main():
    mode = sys.argv[1]
    mirror = Mirror(os.environ["GITEE_OWNER"], os.environ["GITEE_REPO"], os.environ["TAG"],
                    Path(os.environ["RELEASE_DIR"]), os.environ["GITEE_TOKEN"])
    marker = mirror.directory / "gitee-release-id"
    if mode == "prepare":
        sha = os.environ["RELEASE_SOURCE_SHA"]
        if not re.fullmatch(r"[0-9a-f]{40}", sha):
            raise ValueError("Expected a full GitHub source commit SHA")
        release = mirror.prepare(sha, (mirror.directory / "notes.md").read_text(encoding="utf8"))
        marker.write_text(str(release["id"]), encoding="ascii")
        (mirror.directory / "gitee-download-url").write_text(mirror.download, encoding="ascii")
    elif mode == "promote":
        mirror.promote(int(marker.read_text(encoding="ascii")))
    else:
        raise ValueError("Invalid release command")


if __name__ == "__main__":
    try:
        main()
    except HTTPError as error:
        sys.exit(f"Gitee request failed with HTTP {error.code}")
    except URLError:
        sys.exit("Gitee network request failed")
