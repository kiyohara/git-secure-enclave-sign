# 実機検証

## 画面ロック中の P-384 鍵利用

目的は、画面をロックした**後に起動したプロセス**が、本人の操作なしで CTK 鍵を取得し、署名を完了できるかを確かめること。開発用の [ctk-p384-probe.swift](../tools/ctk-p384-probe.swift) は、指定した指紋の鍵でランダムな試験メッセージに署名し、対応する公開鍵で検証する。鍵やコミットの作成、Git 設定の変更は行わない。

Mac がスリープせず、対象ユーザーがログインした状態で行う。対象は無人署名用に用意した `p-384-ne -t none` の鍵。Git を実行する予定のエージェントと同じ環境から、リポジトリのルートで実行する。

```sh
mkdir -p .build/manual
swiftc tools/ctk-p384-probe.swift -o .build/manual/ctk-p384-probe
.build/manual/ctk-p384-probe list
```

一覧から対象の SSH 指紋を選び、以下の値を置き換える。まずアンロック中に成功することを確認する。

```sh
probe_key='SHA256:対象の指紋'
.build/manual/ctk-p384-probe probe "$probe_key"
```

次を起動し、45 秒以内に画面をロックする。1 分以上待ってから解除し、ログの成功時刻（UTC）がロック中に入っていたか照合する。

```sh
(sleep 45 && .build/manual/ctk-p384-probe probe "$probe_key") > .build/manual/locked.log 2>&1
```

失敗時には検索・参照取得・署名のどの段階か、返されたエラー、署名が解除まで保留されたかを記録する。Mac のスリープ、ログアウト、再起動は別の試験条件になる。

## Git 統合後の確認

使い捨てリポジトリで実鍵によるコミットを作り、信頼した公開鍵を `gpg.ssh.allowedSignersFile` に指定して `git verify-commit HEAD` を実行する。GitHub 側では、同じ公開鍵を署名鍵に登録し、そのアカウントで確認済みの committer メールを使用する。検証用リポジトリで同じ SHA のコミットが `Verified` になったかを確認する。

| 条件 | このプロジェクトでの結果 |
| --- | --- |
| 実鍵、アンロック中の probe | 未検証 |
| 同じ実鍵、画面ロック中の probe | 未検証 |
| 本 CLI による実鍵コミットのローカル検証 | 署名機能の実装後に確認 |
| 同一コミットに対する GitHub の判定 | 署名機能の実装後に確認 |
