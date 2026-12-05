import hashlib
import importlib.util
import tempfile
import unittest
from pathlib import Path
from urllib.error import HTTPError

MODULE = Path(__file__).resolve().parents[1] / "tool/gitee_release.py"
spec = importlib.util.spec_from_file_location("gitee_release", MODULE)
gitee = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gitee)


class MirrorFixture(gitee.Mirror):
    def __init__(self, directory):
        super().__init__("owner", "mirror", "v0.2.0", directory, "synthetic")
        self.release_state = None
        self.assets = {}
        self.uploads = 0
        self.fail_after_writing = True

    def api(self, path="", *, method="GET", form=None, file=None, authenticated=True):
        if path == "":
            return {"private": False}
        if path == "/branches/main":
            return {"commit": {"sha": "d" * 40}}
        if path == "/releases" and method == "POST":
            self.release_state = {"id": 34, **form, "prerelease": True}
            return self.release_state
        if path == "/releases/tags/v0.2.0":
            if self.release_state is None:
                raise HTTPError("", 404, "", {}, None)
            return self.release_state
        if path == "/releases/34" and method == "PATCH":
            expected = {key: self.release_state[key] for key in ("tag_name", "name", "body")}
            if form != {**expected, "prerelease": "false"}:
                raise HTTPError("", 400, "Missing or changed release fields", {}, None)
            self.release_state["prerelease"] = False
            return self.release_state
        if path == "/releases/latest":
            return self.release_state
        if path == "/releases/34/attach_files?per_page=100":
            return [{"name": key} for key in self.assets]
        if path == "/releases/34/attach_files" and file:
            self.assets[file.name] = file.read_bytes()
            self.uploads += 1
            if self.fail_after_writing:
                self.fail_after_writing = False
                raise TimeoutError()
            return {"name": file.name}
        raise AssertionError(path)

    def verify(self, artifact):
        if self.assets[artifact.name] != artifact.read_bytes():
            raise RuntimeError("Remote bytes differ")

    @staticmethod
    def retry(error, attempt, **kwargs):
        if attempt == 3:
            raise error


class ReleaseMirrorTest(unittest.TestCase):
    def test_retry_reuses_uploaded_files_and_publishes_only_after_validation(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            fixture = MirrorFixture(directory)
            for abi in gitee.ABIS:
                apk = directory / f"ng-jizhang-{abi}.apk"
                apk.write_text(f"Synthetic {abi}", encoding="utf8")
                apk.with_suffix(".apk.sha256").write_text(hashlib.sha256(apk.read_bytes()).hexdigest())
            release = fixture.prepare("e" * 40, "Synthetic release")
            self.assertTrue(release["prerelease"])
            self.assertEqual(fixture.uploads, 6)
            fixture.prepare("e" * 40, "Synthetic release")
            self.assertEqual(fixture.uploads, 6)

            asset = "ng-jizhang-arm64-v8a.apk"
            fixture.assets[asset] = b"corrupt"
            with self.assertRaisesRegex(RuntimeError, "bytes differ"):
                fixture.prepare("e" * 40, "Synthetic release")
            self.assertTrue(release["prerelease"])
            self.assertNotIn("stable.json", fixture.assets)

            fixture.assets[asset] = (directory / asset).read_bytes()
            fixture.prepare("e" * 40, "Synthetic release")
            (directory / "stable.json").write_bytes(b"Synthetic signed envelope")
            fixture.promote(release["id"])
            self.assertFalse(release["prerelease"])
            fixture.promote(release["id"])
            self.assertEqual(fixture.uploads, 7)


if __name__ == "__main__":
    unittest.main()
