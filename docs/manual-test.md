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

## 実機試験の記録

2026-12-07、macOS 27.2.1（26B131）、Codex の `probe/locked-signing` worktree で確認。

- サンドボックス内では `ctk-p384-probe list` が identity の検索で OSStatus -25291 を返した。
- サンドボックス外では同じ probe が「利用できるトークン identity がありません」で終了した。`sc_auth list-ctk-identities -t ssh -e b64` も見出しのみを返した（終了コード 0）。この時点では対象鍵を選べず、署名試験は未実施。

### 検証専用鍵での結果

同じ Mac に `sc_auth create-ctk-identity -l ai-git-sign-p384 -k p-384-ne -t none` で検証鍵を1件作成した。`sc_auth` と probe の一覧には、どちらもこの名前の1件だけが現れた。2回の署名には probe の一覧が返した同じ SSH 指紋 `SHA256:iOXpPvpXgRt7Dp+aU6jh9oHHM+Jasn6peBC3C3MYLwA` を指定した。この環境では `sc_auth list-ctk-identities -t ssh -e b64` の表示値が probe の指紋と異なった。

| 時刻（2026-12-07 JST） | サンドボックス外の Codex コマンドからの観測 |
| --- | --- |
| 08:29:35 | アンロック中に署名・検証成功。 |
| 08:30:43 | 待機プロセスがコンソールユーザーの `CGSSessionScreenIsLocked=Yes` を検出。 |
| 08:31:28 | 45秒後、ロック中であることを再確認し、新規プロセスとして probe を起動。 |
| 08:31:29 | 指定鍵で署名・検証成功（`2026-12-06T23:31:29Z`、終了コード 0）。終了直後もロック中。 |

この試験では `caffeinate -i` でアイドルスリープを抑止した。probe は起動時に認証 UI を禁止して identity を検索し、ランダムなメッセージに ECDSA/SHA-384 で署名した。サンドボックス外で実鍵を利用できたことを確認した。Git コミットの生成と、そのコミットに対する GitHub の判定は後続の検証対象。

試験後、`sc_auth list-ctk-identities -t sha1 -e hex` で作成時の公開鍵ハッシュとラベルを照合し、`sc_auth delete-ctk-identity -h E6F1155E72DCA6660045D95F78B28A6F26091182` で検証鍵を削除した。同じ一覧コマンドを再実行し、見出しのみ（0件）を確認した。

## ソフトウェア鍵での Git 相互運用

リポジトリのルートで次を実行する。

```sh
swift build
sh tools/test-software-signing.sh
```

スクリプトは一時ディレクトリに P-384 秘密鍵、公開鍵、allowed signers ファイル、Git リポジトリを作る。Git の設定はこのリポジトリだけに適用し、試験終了時にディレクトリごと削除する。

2026-12-07、macOS 27.2.1、Git 2.50.0、Swift 6.4.2 で確認。公開鍵ファイルを指定したコミット `58e0b9f62bb7589add6a884c8aab021b0093bc30` は、CLI 経由の `git verify-commit HEAD` と、標準の `/usr/bin/ssh-keygen` を直接指定した検証の両方で成功した。署名者は `stage2@example.invalid`、鍵の指紋は `SHA256:lH/jbKnSh07jUME5LDgjAjWNkJV3p+v52jqWcH45fYk`。Git の `key::` で公開鍵を渡した場合も成功した。

同じ署名を保持して本文を変更すると、検証は失敗した。別の公開鍵を指定した場合と、検証用の秘密鍵を指定しなかった場合は、どちらも署名に失敗した。

## CTK 鍵を CLI に接続した後の確認

使い捨てリポジトリで実鍵によるコミットを作り、信頼した公開鍵を `gpg.ssh.allowedSignersFile` に指定して `git verify-commit HEAD` を実行する。GitHub 側では、同じ公開鍵を署名鍵に登録し、そのアカウントで確認済みの committer メールを使用する。検証用リポジトリで同じ SHA のコミットが `Verified` になったかを確認する。

| 条件 | このプロジェクトでの結果 |
| --- | --- |
| 実鍵、アンロック中の probe | 成功（上記の検証専用鍵） |
| 同じ実鍵、画面ロック中の probe | 成功（ロック後に起動・ロック中に終了） |
| 本 CLI による実鍵コミットのローカル検証 | 署名機能の実装後に確認 |
| 同一コミットに対する GitHub の判定 | 署名機能の実装後に確認 |
