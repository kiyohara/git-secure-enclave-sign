#!/bin/bash
# Run from the repository root. Use a new directory for each candidate.
set -euo pipefail
version=${1:?usage: package.sh x.y.z new-output-directory}
dist=${2:?missing output directory}
[[ $version =~ ^(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}$ ]]
[[ $(uname -sm) == "Darwin arm64" ]]
mkdir "$dist"
name=git-secure-enclave-sign
swift build -c release --product "$name"
bin_dir=$(swift build -c release --show-bin-path)
binary="$bin_dir/$name"
[[ $(lipo -archs "$binary") == arm64 ]]
codesign --verify --strict --verbose=2 "$binary"
codesign -dv "$binary" 2>&1 | grep -Fx 'Signature=adhoc'
COPYFILE_DISABLE=1 /usr/bin/tar -czf "$dist/$name-$version-macos-arm64.tar.gz" -C "$bin_dir" "$name" -C "$PWD" LICENSE
python3 tools/release/formula.py prepare "$version" "$dist"
