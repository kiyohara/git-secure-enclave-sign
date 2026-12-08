# 開発ガイド

[README](README.md) で実装の現在地を確認する。署名や鍵選択を変更するときは [設計メモ](docs/design.md)、実機で確かめるときは [検証手順](docs/manual-test.md) を参照する。`CLAUDE.md` はこのファイルへの相対シンボリックリンク。

## Git worktree

並行する作業は、作業単位でブランチと worktree を分ける。既存の linked worktree でチャットを開始した場合は、そのまま使える。手動で作る例は次のとおり。

```sh
git worktree add -b feature/ctk-lookup ../git-secure-enclave-sign-ctk main
cd ../git-secure-enclave-sign-ctk
swift build
swift test
```

SwiftPM のビルド成果物は各 worktree の `.build/` に生成する。初期化時に別の checkout から設定や鍵をコピーする手順はない。署名を試すときは使い捨てリポジトリか `git -c` を使う。linked worktree 間では通常の `git config --local` の保存先が共通になるため、作業ブランチ専用の設定としては使えない。

## 実装と検証

- `swift build` と `swift test` を作業中の worktree で実行する。通常のテストは、個人の Keychain、認証ダイアログ、GitHub への接続を必要としない形にする。
- 署名処理は指定した公開鍵に対応するトークン鍵を使い、鍵を利用できない場合は理由を標準エラーに出して失敗させる。署名の要求から個人用の鍵にフォールバックしない。
- 初回の導入・署名検証は README、端末設定・鍵の切り替えなどの運用は [docs/operations.md](docs/operations.md)、設計判断と理由は docs/design.md、実機での確認条件と結果は docs/manual-test.md に記録する。画面ロック中の成功と GitHub の検証結果はそれぞれ個別に確認する。
