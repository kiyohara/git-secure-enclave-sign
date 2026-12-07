# git-secure-enclave-sign

Sign Git commits with SSH keys backed by the Secure Enclave on macOS.

離席中に AI エージェントが作るコミットを、Mac の Secure Enclave にある専用鍵で SSH 署名するためのコマンドです。人が手元で操作するときは 1Password による署名を使い、エージェントの起動環境だけで Git の署名プログラムを切り替える運用を想定しています。

**開発状況**　CLI は指定された公開鍵と一致する CTK の P-384 鍵でコミットに SSH 署名します。macOS 27.2.1 で、実鍵コミットが標準の `git verify-commit` を通り、鍵の不一致・削除時には新規署名が失敗することを確認しました。[実鍵での結果](docs/manual-test.md#ctk-鍵によるコミット署名)

画面ロック後に起動した `git commit -S` は、ロック前に承認した Codex のサンドボックス外で無人で完了しました。通常のサンドボックス内では、画面ロックの有無にかかわらず Keychain の検索で失敗しました。作成したコミットの署名は通常のサンドボックス内でも検証できました。[実行環境別の結果](docs/manual-test.md#画面ロック後に起動した-git-コミット)

別の一時 CTK 鍵で署名したコミット `e5d59f9` は、非公開リポジトリで GitHub の `Verified` 判定を受けました。Mac の一時鍵と GitHub の Signing key を削除した後も、同じコミットの判定は `Verified` のままでした。[GitHub 検証記録](docs/manual-test.md#github-での確認)

## 利用の流れ

当面、AI の CTK 鍵で署名する Git コマンドは、実行を承認したサンドボックス外で利用します。サンドボックスを維持したまま署名できるかと、そのために必要な設定はエージェントごとの調査対象です。[Issue #1](https://github.com/kiyohara/git-secure-enclave-sign/issues/1)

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

Apple Silicon 向けの Homebrew 配布を準備しています。配布候補を一時 tap から試す方法と、実機試験後の公開操作は[リリース手順](docs/release.md)を参照してください。
