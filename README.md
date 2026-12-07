# git-secure-enclave-sign

Sign Git commits with SSH keys backed by the Secure Enclave on macOS.

離席中に AI エージェントが作るコミットを、Mac の Secure Enclave にある専用鍵で SSH 署名するためのコマンドです。人が手元で操作するときは 1Password による署名を使い、エージェントの起動環境だけで Git の署名プログラムを切り替える運用を想定しています。

## インストール

Apple Silicon 搭載の Mac（macOS 14 以降）で、公開 tap からインストールできます。

```sh
brew install kiyohara/tap/git-secure-enclave-sign
git-secure-enclave-sign --help
```

初版 v0.1.0 を使い、macOS 27.2.1 の実機で、画面ロック後にサンドボックス外で起動した `git commit -S` が無人で完了し、`git verify-commit` を通ることを確認しました。GitHub はこのコミットを `Verified` と判定し、検証用の鍵を削除した後も判定を維持しました。[v0.1.0 Release](https://github.com/kiyohara/git-secure-enclave-sign/releases/tag/v0.1.0) · [実機検証と配布物の照合結果](docs/manual-test.md#初回の正式公開)

## 利用の流れ

当面、AI の CTK 鍵で署名する Git コマンドは、実行を承認したサンドボックス外で利用します。Codex の通常のサンドボックス内では鍵の検索に失敗しましたが、署名済みコミットの検証は成功しました。サンドボックス内での署名に必要な設定はエージェントごとに調査しています。[Issue #1](https://github.com/kiyohara/git-secure-enclave-sign/issues/1)

利用者があらかじめ `sc_auth` で鍵種別 `p-384-ne` を指定し、非エクスポート型の AI 専用鍵を作成することが前提です。無人署名の実機検証では `-t none` を指定しました。この設定では署名のたびに本人の認証を求めないため、AI エージェント以外でも、そのユーザー環境で鍵にアクセスできるプロセスは本人の操作なしに署名できます。

1. エージェントが通常どおり `git commit -S` を実行すると、Git が `gpg.ssh.program` に指定されたこのコマンドを起動する。
2. CLI は Git が指定した OpenSSH 公開鍵と CTK identity の証明書に含まれる P-384 公開鍵を照合し、完全一致が1件のときだけ macOS に署名を依頼する。秘密鍵ファイルの配備や常駐 SSH agent は不要になる。
3. Git が標準の SSH 署名をコミットに格納する。対応する公開鍵を GitHub の *Signing key* として登録すれば、GitHub 側でも検証できる形式を使う。

CTK 鍵の公開部分は `git-secure-enclave-sign list-public-keys` で OpenSSH 形式の1行として取得できます。対象の行を公開鍵ファイルに保存し、AI が実行する Git の `user.signingKey` にそのパスを指定します。

署名が示すのは、その Mac の専用鍵でコミットが署名されたことです。本人による内容の承認は PR レビューで記録します。

## 開発

macOS 上で Swift 6.0 以降のツールチェーンを使用します。パッケージの deployment target は macOS 14 です。実機で確認した OS と鍵の条件は検証記録に残します。

```sh
swift build
swift test
swift run git-secure-enclave-sign --help
```

実装の入口は [Sources](Sources/GitSecureEnclaveSign)、自動テストは [Tests](Tests/GitSecureEnclaveSignTests) です。開発手順は [AGENTS.md](AGENTS.md)、署名形式と最初の実装範囲は [設計メモ](docs/design.md)、CTK 鍵を使う手順は [実機検証](docs/manual-test.md) にまとめています。

配布候補を一時 tap から試し、実機試験を通ったアーカイブを公開して Formula を更新する手順は、[リリース手順](docs/release.md)にまとめています。
