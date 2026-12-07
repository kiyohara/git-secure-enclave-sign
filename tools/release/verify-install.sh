#!/bin/bash
# Run from the repository root on an Apple Silicon Mac with Homebrew.
set -euo pipefail
version=${1:?usage: verify-install.sh x.y.z output-directory}
dist=$(cd "${2:?missing output directory}" && pwd)
name=git-secure-enclave-sign
python3 tools/release/formula.py check "$version" "$dist"
# Scope developer mode to this process when invoking tap-new and style.
export HOMEBREW_DEVELOPER=1
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ANALYTICS=1
work=$(mktemp -d)
tap="release-verify/sign-$(basename "$work" | tr '[:upper:].' '[:lower:]-')"
qualified="$tap/$name"
trap 'rm -rf "$work"' EXIT
# Avoid replacing or uninstalling the developer's installed copy.
cellar=$(brew --cellar)
if [[ -e "$cellar/$name" || -e "$(brew --prefix)/bin/$name" || -L "$(brew --prefix)/bin/$name" ]]; then
  echo "$name は導入済みです。検証には別の Homebrew 環境を使用してください。" >&2
  exit 1
fi
brew tap-new --no-git "$tap"
cleanup() {
  if [[ -d "$cellar/$name" ]]; then brew uninstall --formula "$qualified"; fi
  brew untap "$tap"
  rm -rf "$work"
}
trap cleanup EXIT
formula="$(brew --repository "$tap")/Formula/$name.rb"
cp "$dist/$name.rb" "$formula"
brew style --formula "$qualified"
# Point only the download URL at the candidate. Keep the production SHA-256.
python3 - "$formula" "$dist/$name-$version-macos-arm64.tar.gz" <<'PY'
import re
import sys
from pathlib import Path
formula, archive = map(Path, sys.argv[1:])
contents, count = re.subn(r'^  url "https://[^"]+"$', f'  url "{archive.as_uri()}"', formula.read_text(), flags=re.M)
assert count == 1
formula.write_text(contents)
PY
brew install --formula "$qualified"
brew test "$qualified"
prefix=$(brew --prefix "$qualified")
binary="$prefix/bin/$name"
tar -xOf "$dist/$name-$version-macos-arm64.tar.gz" LICENSE | cmp LICENSE -
cmp LICENSE "$prefix/LICENSE"
read -r digest _ < "$dist/SHA256SUMS"
python3 -B tools/release/verify_installed.py "$version" "$digest" "$dist" "$prefix"
codesign --verify --strict "$binary"
sh tools/test-software-signing.sh "$binary"
