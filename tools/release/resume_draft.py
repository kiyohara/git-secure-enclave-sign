"""Resume a tag's draft using the original files from the verified build."""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

from formula import NAME, VERSION


def gh(*args):
    return subprocess.check_output(["gh", *args])


def list_pages(endpoint):
    pages = json.loads(gh("api", "--paginate", "--slurp", endpoint))
    return [item for page in pages for item in page]


def matching_releases(repo, tag):
    return [release for release in list_pages(f"repos/{repo}/releases?per_page=100")
            if release["tag_name"] == tag]


def resume(repo, tag, dist):
    if not re.fullmatch("v" + VERSION, tag):
        raise SystemExit("安定版のタグを指定してください")
    names = [f"{NAME}-{tag[1:]}-macos-arm64.tar.gz", "SHA256SUMS", f"{NAME}.rb"]
    expected = {name: hashlib.sha256((dist / name).read_bytes()).digest() for name in names}
    releases = matching_releases(repo, tag)
    if not releases:
        gh("release", "create", tag, "--repo", repo, "--verify-tag", "--draft",
           "--title", tag, "--generate-notes")
        releases = matching_releases(repo, tag)
    if len(releases) != 1 or not releases[0]["draft"] or releases[0]["prerelease"]:
        raise SystemExit("同じタグの安定版ドラフトを一意に特定できません")

    endpoint = f"repos/{repo}/releases"
    assets = list_pages(f"{endpoint}/{releases[0]['id']}/assets?per_page=100")
    missing = dict(expected)
    starters = []
    seen = set()
    # Inspect all assets before making any change. A failed GitHub upload may
    # leave a zero-byte 'starter' that reserves the filename.
    for asset in assets:
        name = asset["name"]
        if name not in expected or name in seen:
            raise SystemExit(f"ドラフトに予期しない添付があります: {name}")
        seen.add(name)
        asset_url = f"{endpoint}/assets/{asset['id']}"
        if asset["state"] == "starter" and asset["size"] == 0:
            starters.append(asset_url)
            continue
        if asset["state"] != "uploaded":
            raise SystemExit(f"添付の状態を確認できません: {name}")
        contents = gh("api", "-H", "Accept: application/octet-stream", asset_url)
        if hashlib.sha256(contents).digest() != expected[name]:
            raise SystemExit(f"既存の添付が検証済みファイルと異なります: {name}")
        del missing[name]

    for url in starters:
        gh("api", "--method", "DELETE", url)
    if missing:
        gh("release", "upload", tag, "--repo", repo, *(str(dist / name) for name in missing))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo")
    parser.add_argument("tag")
    parser.add_argument("dist", type=Path)
    args = parser.parse_args()
    resume(args.repo, args.tag, args.dist)
