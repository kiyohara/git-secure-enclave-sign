#!/bin/bash
set -euo pipefail
tap=${1:?missing tap checkout}
release_tools=$(cd "$(dirname "$0")" && pwd)
[[ $(gh repo view --json visibility -q .visibility) == PUBLIC ]]
[[ $EXPECTED_SHA256 =~ ^[0-9a-f]{64}$ ]]
version=${GITHUB_REF_NAME#v}
[[ $GITHUB_REF_NAME == "v$version" ]]
archive="git-secure-enclave-sign-$version-macos-arm64.tar.gz"
gh release download "$GITHUB_REF_NAME" --dir dist
python3 "$release_tools/formula.py" preflight "$version" dist "$tap"
(cd dist && printf '%s  %s\n' "$EXPECTED_SHA256" "$archive" | shasum -a 256 -c)
[[ $(gh release view "$GITHUB_REF_NAME" --json isPrerelease -q .isPrerelease) == false ]]
if [[ $(gh release view "$GITHUB_REF_NAME" --json isDraft -q .isDraft) == true ]]; then
  gh release edit "$GITHUB_REF_NAME" --draft=false
fi
curl --fail --location --retry 3 --retry-all-errors --output downloaded.tar.gz \
  "https://github.com/$GITHUB_REPOSITORY/releases/download/$GITHUB_REF_NAME/$archive"
printf '%s  downloaded.tar.gz\n' "$EXPECTED_SHA256" | shasum -a 256 -c
