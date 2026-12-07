"""Exercise release retries with a disposable tap and in-memory GitHub assets."""
import hashlib
import io
import json
import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
from formula import NAME
from resume_draft import resume
from verify_installed import verify


class Candidate(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.dist = self.root / "candidate"
        self.dist.mkdir()
        self.version = "1.2.0"
        self.tag = "v" + self.version
        self.archive = self.dist / f"{NAME}-{self.version}-macos-arm64.tar.gz"
        self.binary = b"test executable"
        with tarfile.open(self.archive, "w:gz") as package:
            member = tarfile.TarInfo(NAME)
            member.size = len(self.binary)
            package.addfile(member, io.BytesIO(self.binary))
        self.digest = hashlib.sha256(self.archive.read_bytes()).hexdigest()
        subprocess.run([sys.executable, TOOLS / "formula.py", "prepare", self.version,
                        self.dist], check=True)


class PublicationTests(Candidate):
    def run_publication(self, tap_version, identical=False):
        tap = self.root / "tap"
        tap.mkdir()
        subprocess.run(["git", "-C", tap, "init", "-q"], check=True)
        dest = tap / "Formula" / f"{NAME}.rb"
        dest.parent.mkdir()
        if identical:
            dest.write_bytes((self.dist / dest.name).read_bytes())
        else:
            dest.write_text(f'  version "{tap_version}"\n')
        subprocess.run(["git", "-C", tap, "add", "."], check=True)
        subprocess.run(["git", "-C", tap, "-c", "commit.gpgSign=false", "-c", "user.name=test",
                        "-c", "user.email=test@example.invalid", "commit", "-qm", "fixture"], check=True)

        # Run the actual publication script. gh and curl operate solely on fixtures.
        gh = self.root / "gh"
        gh.write_text("""#!/bin/sh
set -eu
case "$1 $2" in
  'repo view') echo PUBLIC ;;
  'release download') cp -R candidate dist ;;
  'release view') case "$*" in *isDraft*) echo true ;; *) echo false ;; esac ;;
  'release edit') touch published ;;
  *) exit 1 ;;
esac
""")
        curl = self.root / "curl"
        curl.write_text('#!/bin/sh\ncp candidate/*.tar.gz downloaded.tar.gz\n')
        for stub in (gh, curl):
            stub.chmod(0o755)
        env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}", GITHUB_REF_NAME=self.tag,
                   GITHUB_REPOSITORY="test/project", EXPECTED_SHA256=self.digest)
        result = subprocess.run(["bash", TOOLS / "publish-release.sh", tap], cwd=self.root,
                                env=env, text=True, capture_output=True)
        self.assertEqual(subprocess.check_output(["git", "-C", tap, "status", "--porcelain"]), b"")
        return result

    def assert_rejected_before_edit(self, version):
        result = self.run_publication(version)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("旧版", result.stderr)
        self.assertFalse((self.root / "published").exists())

    def test_newer_tap_rejects_before_publication(self):
        self.assert_rejected_before_edit("1.10.0")

    def test_same_version_conflict_rejects_before_publication(self):
        self.assert_rejected_before_edit(self.version)

    def test_identical_formula_allows_retry(self):
        result = self.run_publication(self.version, identical=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / "published").exists())


class DraftTests(Candidate):
    repo = "test/project"

    def setUp(self):
        super().setUp()
        self.files = {path.name: path.read_bytes() for path in self.dist.iterdir()}
        self.releases = []
        self.assets = {}
        self.mutations = []
        self.interrupt = False
        mocked = patch("resume_draft.gh", side_effect=self.gh)
        mocked.start()
        self.addCleanup(mocked.stop)

    def gh(self, *args):
        if args[:3] == ("api", "--paginate", "--slurp"):
            if args[3] == f"repos/{self.repo}/releases?per_page=100":
                return json.dumps([[], self.releases])
            self.assertEqual(args[3], f"repos/{self.repo}/releases/1/assets?per_page=100")
            return json.dumps([[dict(id=i, name=n, state=s, size=len(b))
                                for i, (n, s, b) in self.assets.items()]])
        if args[:3] == ("api", "-H", "Accept: application/octet-stream"):
            return self.assets[int(args[-1].split("/")[-1])][2]
        self.mutations.append(args)
        if args[:2] == ("release", "create"):
            self.assertIn("--draft", args)
            self.releases.append(dict(id=1, tag_name=self.tag, draft=True, prerelease=False))
        elif args[:3] == ("api", "--method", "DELETE"):
            del self.assets[int(args[-1].split("/")[-1])]
        elif args[:2] == ("release", "upload"):
            self.assertEqual(args[2:5], (self.tag, "--repo", self.repo))
            for arg in args[5:]:
                path = Path(arg)
                self.assertNotIn(path.name, [a[0] for a in self.assets.values()])
                key = max(self.assets, default=0) + 1
                if self.interrupt and self.assets:
                    self.assets[key] = (path.name, "starter", b"")
                    raise OSError("interrupted upload")
                self.assets[key] = (path.name, "uploaded", path.read_bytes())
        else:
            self.fail(args)
        return b""

    def test_resume_interrupted_upload_and_replay_complete_draft(self):
        self.interrupt = True
        with self.assertRaises(OSError):
            resume(self.repo, self.tag, self.dist)
        first = self.assets[1]
        self.interrupt = False
        self.mutations.clear()
        resume(self.repo, self.tag, self.dist)
        self.assertEqual(self.assets[1], first)
        self.assertEqual([a[:2] for a in self.mutations], [("api", "--method"), ("release", "upload")])
        self.assertEqual({n: b for n, s, b in self.assets.values() if s == "uploaded"}, self.files)
        self.mutations.clear()
        resume(self.repo, self.tag, self.dist)
        self.assertEqual(self.mutations, [])

    def test_conflict_rejected_before_any_repair(self):
        self.releases = [dict(id=1, tag_name=self.tag, draft=True, prerelease=False)]
        self.assets = {1: (self.archive.name, "starter", b""), 2: ("SHA256SUMS", "uploaded", b"changed")}
        with self.assertRaisesRegex(SystemExit, "異なります"):
            resume(self.repo, self.tag, self.dist)
        self.assertEqual(self.mutations, [])

    def test_ambiguous_or_public_release_rejected(self):
        draft = dict(id=1, tag_name=self.tag, draft=True, prerelease=False)
        for releases in ([draft, {**draft, "id": 2}], [{**draft, "draft": False}]):
            with self.subTest(releases=releases):
                self.releases = releases
                with self.assertRaisesRegex(SystemExit, "一意"):
                    resume(self.repo, self.tag, self.dist)
                self.assertEqual(self.mutations, [])


class InstalledTests(Candidate):
    def setUp(self):
        super().setUp()
        self.keg = self.root / "keg"
        (self.keg / "bin").mkdir(parents=True)
        (self.keg / ".brew").mkdir()
        self.rb = self.keg / ".brew" / f"{NAME}.rb"
        self.rb.write_bytes((self.dist / self.rb.name).read_bytes())
        (self.keg / "bin" / NAME).write_bytes(self.binary)
        self.receipt(self.version)

    def receipt(self, version):
        (self.keg / "INSTALL_RECEIPT.json").write_text(json.dumps({"source": {"versions": {"stable": version}}}))

    def check(self):
        verify(self.version, self.digest, self.dist, self.keg)

    def test_approved_keg(self):
        self.check()

    def test_install_retry_after_newer_release(self):
        self.receipt("1.3.0")
        with self.assertRaisesRegex(SystemExit, "版が異なります"):
            self.check()

    def test_same_version_different_formula_digest(self):
        self.rb.write_text(self.rb.read_text().replace(self.digest, "0" * 64))
        with self.assertRaisesRegex(SystemExit, "Formula の SHA-256"):
            self.check()

    def test_unapproved_archive(self):
        self.archive.write_bytes(b"replacement")
        with self.assertRaisesRegex(SystemExit, "アーカイブの SHA-256"):
            self.check()

    def test_mismatching_executable(self):
        (self.keg / "bin" / NAME).write_bytes(b"other")
        with self.assertRaisesRegex(SystemExit, "バイナリと異なります"):
            self.check()
