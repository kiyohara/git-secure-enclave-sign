"""Prepare and publish the Formula for an already-built stable release."""
import argparse
import hashlib
import re
import subprocess
from pathlib import Path

NAME = "git-secure-enclave-sign"
VERSION = r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}"


def git(tap, *args):
    return subprocess.check_output(["git", "-C", tap, *args], text=True).strip()


def update_tap(tap, formula, version, operation):
    if git(tap, "status", "--porcelain"):
        raise SystemExit("tap の作業ツリーに変更があります")
    dest = Path("Formula", formula.name)
    previous = tap / dest
    if previous.exists():
        if previous.read_bytes() == formula.read_bytes():
            print("同じ Formula が登録済みです")
            return
        match = re.search(rf'^  version "({VERSION})"$', previous.read_text(), re.M)
        if not match:
            raise SystemExit("tap にある Formula のバージョンを確認できません")
        if tuple(map(int, match[1].split("."))) >= tuple(map(int, version.split("."))):
            raise SystemExit("同版の内容変更または旧版への更新を拒否しました")

    if operation == "preflight":
        return
    previous.parent.mkdir(exist_ok=True)
    previous.write_bytes(formula.read_bytes())
    git(tap, "add", "--", str(dest))
    if git(tap, "diff", "--cached", "--name-only") != str(dest):
        raise SystemExit("tap の差分が対象 Formula 以外を含んでいます")
    git(tap, "-c", "user.name=github-actions[bot]", "-c",
        "user.email=41898282+github-actions[bot]@users.noreply.github.com",
        "-c", "commit.gpgSign=false", "commit", "-m", f"{NAME} {version}")
    print(git(tap, "show", "--stat", "--oneline", "HEAD"))
    if operation == "push":
        git(tap, "push", "origin", "HEAD:refs/heads/main")
    else:
        print("dry-run 成功: ローカルの tap にコミットしました")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=["prepare", "check", "preflight", "dry-run", "push"])
    parser.add_argument("version")
    parser.add_argument("dist", type=Path)
    parser.add_argument("tap", type=Path, nargs="?")
    args = parser.parse_args()
    if not re.fullmatch(VERSION, args.version):
        parser.error("安定版の x.y.z を指定してください")
    if (args.tap is not None) != (args.operation in ("preflight", "dry-run", "push")):
        parser.error("preflight、dry-run、push には tap の作業ツリーを指定してください")

    archive = args.dist / f"{NAME}-{args.version}-macos-arm64.tar.gz"
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    url = f"https://github.com/kiyohara/{NAME}/releases/download/v{args.version}/{archive.name}"
    template = Path(__file__).with_name(f"{NAME}.rb.in").read_text()
    contents = template.replace("@VERSION@", args.version).replace("@URL@", url).replace("@SHA256@", digest)
    formula = args.dist / f"{NAME}.rb"
    sums = args.dist / "SHA256SUMS"
    checksum = f"{digest}  {archive.name}\n"
    if args.operation == "prepare":
        formula.write_text(contents)
        sums.write_text(checksum)
        return
    if sums.read_bytes() != checksum.encode() or formula.read_bytes() != contents.encode():
        raise SystemExit("アーカイブ、SHA256SUMS、Formula の内容が一致しません")
    if args.tap is not None:
        update_tap(args.tap, formula, args.version, args.operation)


if __name__ == "__main__":
    main()
