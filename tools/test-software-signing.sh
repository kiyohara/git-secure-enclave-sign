#!/bin/sh
# リポジトリのルートで swift build 後に実行する。
set -eu
umask 077
signer="$(swift build --show-bin-path)/git-secure-enclave-sign"
test -x "$signer"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' HUP INT TERM

# 呼び出し元の Git 設定・鍵・リポジトリ環境を引き継がない。
env -i PATH="$PATH" HOME="$scratch" GIT_CONFIG_NOSYSTEM=1 \
    STAGE2_SIGNER="$signer" STAGE2_DIR="$scratch" /bin/sh <<'TEST'
set -eu
cd "$STAGE2_DIR"
/usr/bin/openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:secp384r1 -out key
/usr/bin/ssh-keygen -y -f key > key.pub
cat > signer <<'WRAPPER'
#!/bin/sh
exec "$STAGE2_SIGNER" --test-software-key "$STAGE2_DIR/key" "$@"
WRAPPER
chmod 700 signer
git init -q repo
cd repo
git config user.name "Stage 2"
git config user.email stage2@example.invalid
git config gpg.format ssh
git config gpg.ssh.program "$STAGE2_DIR/signer"
git config user.signingKey "$STAGE2_DIR/key.pub"
printf 'stage2@example.invalid %s\n' "$(cat "$STAGE2_DIR/key.pub")" > "$STAGE2_DIR/allowed_signers"
git config gpg.ssh.allowedSignersFile "$STAGE2_DIR/allowed_signers"

git commit -q --allow-empty -S -m '公開鍵ファイルによる署名'
git verify-commit HEAD
git -c gpg.ssh.program=/usr/bin/ssh-keygen verify-commit HEAD
git rev-parse HEAD

git -c user.signingKey="key::$(cat "$STAGE2_DIR/key.pub")" commit -q --allow-empty -S -m 'インライン公開鍵による署名'
git -c gpg.ssh.program=/usr/bin/ssh-keygen verify-commit HEAD

# 同じ署名を保持したまま本文だけを変えたコミットは検証に失敗する。
changed=$( { git cat-file commit HEAD && printf 'changed\n'; } | git hash-object -t commit -w --stdin)
if git -c gpg.ssh.program=/usr/bin/ssh-keygen verify-commit "$changed"; then
    echo 'エラー: 本文変更後も検証が成功しました' >&2
    exit 1
fi
/usr/bin/ssh-keygen -q -t ecdsa -b 384 -N '' -f "$STAGE2_DIR/other"
if git -c user.signingKey="$STAGE2_DIR/other.pub" commit -q --allow-empty -S -m '公開鍵の不一致'; then
    echo 'エラー: 一致しない公開鍵で署名できました' >&2
    exit 1
fi
if git -c gpg.ssh.program="$STAGE2_SIGNER" commit -q --allow-empty -S -m '検証鍵の指定なし'; then
    echo 'エラー: 検証鍵の指定なしで署名できました' >&2
    exit 1
fi
echo '成功: Git 署名を検証し、本文変更・鍵不一致・検証鍵の指定なしを検出しました'
TEST
