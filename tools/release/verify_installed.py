"""Check the installed keg against the approved version and archive digest."""
import argparse
import hashlib
import json
import re
import tarfile
from pathlib import Path

from formula import NAME, VERSION


def verify(version, digest, dist, prefix):
    if not re.fullmatch(VERSION, version) or not re.fullmatch("[0-9a-f]{64}", digest):
        raise SystemExit("承認した版または SHA-256 が不正です")
    keg = prefix.resolve(strict=True)
    receipt = json.loads((keg / "INSTALL_RECEIPT.json").read_text())
    if receipt["source"]["versions"]["stable"] != version:
        raise SystemExit("インストールされた版と承認した版が異なります")
    formula = (keg / ".brew" / f"{NAME}.rb").read_text()
    if re.findall(r'^  sha256 "([0-9a-f]{64})"$', formula, re.M) != [digest]:
        raise SystemExit("インストールされた Formula の SHA-256 が承認値と異なります")
    archive = dist / f"{NAME}-{version}-macos-arm64.tar.gz"
    if hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
        raise SystemExit("照合用アーカイブの SHA-256 が承認値と異なります")
    with tarfile.open(archive, "r:gz") as package:
        if package.extractfile(NAME).read() != (keg / "bin" / NAME).read_bytes():
            raise SystemExit("インストールされた CLI が承認済みのバイナリと異なります")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("sha256")
    parser.add_argument("dist", type=Path)
    parser.add_argument("prefix", type=Path)
    args = parser.parse_args()
    verify(args.version, args.sha256, args.dist, args.prefix)
