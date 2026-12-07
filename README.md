# git-secure-enclave-sign

Sign Git commits with SSH keys backed by the Secure Enclave on macOS.

離席中に AI エージェントが作るコミットを、Mac の Secure Enclave にある専用鍵で SSH 署名するためのコマンドです。人が手元で操作するときは 1Password による署名を使い、エージェントの起動環境だけで Git の署名プログラムを切り替える運用を想定しています。

**開発状況**　CLI は指定された公開鍵と一致する CTK の P-384 鍵でコミットに SSH 署名します。macOS 27.2.1 で、実鍵コミットが標準の `git verify-commit` を通り、鍵の不一致・削除時には新規署名が失敗することを確認しました。[実鍵での結果](docs/manual-test.md#ctk-鍵によるコミット署名)

画面ロック中は単独の probe による署名・検証まで確認済みです。CLI による画面ロック中のコミット作成と GitHub の `Verified` 判定は未検証です。[画面ロック中の検証記録](docs/manual-test.md#検証専用鍵での結果)

## 利用の流れ

1. エージェントが通常どおり `git commit -S` を実行すると、Git が `gpg.ssh.program` に指定されたこのコマンドを起動する。
2. コマンドが指定された OpenSSH 公開鍵と照合して、`sc_auth` で作成した非エクスポート型の ECDSA P-384 鍵（`p-384-ne`）を選び、macOS に署名を依頼する。秘密鍵ファイルの配備や常駐 SSH agent は不要になる。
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
