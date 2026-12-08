# 実機検証

v0.1.0 の実機条件、ロック中の署名、GitHub Verified、公開アーカイブの照合結果は[初回の正式公開](#初回の正式公開)にまとめた。以下には開発時の試験も時系列で残す。利用を始める手順は [README](../README.md)、鍵を更新する手順は[運用ガイド](operations.md)を参照。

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

## CTK 鍵によるコミット署名

2026-12-07、macOS 27.2.1、Git 2.50.0。サンドボックス外で一時鍵 `ai-git-sign-stage3-test`（`p-384-ne -t none`）を作成し、CLI の `list-public-keys` の対象行を公開鍵ファイルに保存した。使い捨てリポジトリの `gpg.format` に `ssh`、`gpg.ssh.program` にビルドした CLI、`user.signingKey` にその公開鍵ファイルを指定して `git commit --allow-empty -S` を実行した。

- コミット `bcebb00c65cf1b412ca086cb4b811600533edcaf`。署名者 `stage3@example.invalid`、OpenSSH 指紋 `SHA256:rFgFiDB47iMMdvy2hafINKOY9k3a3DBmgLNtZox6dWc`。同じ公開鍵を allowed signers に指定し、`git verify-commit HEAD` と `git -c gpg.ssh.program=/usr/bin/ssh-keygen verify-commit HEAD` が共に成功した。
- 鍵が存在する状態で別の P-384 公開鍵を指定すると一致は0件となり、コミット作成は失敗した。
- 試験後、作成時のハッシュを照合して一時鍵を削除し、`sc_auth list-ctk-identities` が0件に戻ったことを確認した。元の公開鍵を指定した新規コミットも失敗し、HEAD は同じ SHA を保った。削除前の署名は引き続き公開鍵で検証できた。

## 画面ロック後に起動した Git コミット

2026-12-07、同じ Mac で Codex の通常のサンドボックスと、ロック前に承認したサンドボックス外のコマンド実行を比較した。どちらも同じ CLI（`d44ecb0`）、同じ一時 CTK 鍵 `ai-git-lock-commit-test`（`p-384-ne -t none`）、同じ公開鍵と allowed signers を使い、別々の使い捨てリポジトリで実行した。個人の Git 設定は読み込まず、`gpg.ssh.program` にこの CLI を指定した。

| Codex のコマンド実行環境 | アンロック中の対照試験 | ロック中の `git commit -S --allow-empty`（JST） |
| --- | --- | --- |
| 通常のサンドボックス内 | トークン identity 検索が OSStatus -25291、Git 終了 128 | 14:43:19.420 起動直前、14:43:19.468 終了直後ともロック中。同じ検索エラーでコミット作成失敗。 |
| 事前承認したサンドボックス外 | コミット作成・署名検証成功 | 14:43:19.691 起動直前、14:43:19.814 終了直後ともロック中。終了 0、コミット作成成功。 |

両環境の待機プロセスがそれぞれコンソールユーザーの画面ロックを検出し、約10秒間ロックが継続した後に新しい Git プロセスを起動した。`GIT_TRACE` で Git が署名 CLI を起動したことを確認した。標準入力は閉じ、Mac のアイドルスリープは抑止した。サンドボックス外での実行承認はロック前に完了していた。

成功したコミット `7bd54669a8ade9c34bd74095f9f2a282db1bb915` は、通常のサンドボックス内で `git verify-commit HEAD` と `git -c gpg.ssh.program=/usr/bin/ssh-keygen verify-commit HEAD` の両方に成功した。署名者は `locked-test@example.invalid`、指紋は `SHA256:0x9IT/A1A3HsW/URkfjUUZVx4J1ALcTiwX93RG6XAgU`。検証後、作成時のハッシュを照合して一時鍵を削除し、`sc_auth list-ctk-identities` が0件になったことを確認した。

## GitHub での確認

使い捨てリポジトリで実鍵によるコミットを作り、信頼した公開鍵を `gpg.ssh.allowedSignersFile` に指定して `git verify-commit HEAD` を実行する。GitHub 側では、同じ公開鍵を署名鍵に登録し、そのアカウントで確認済みの committer メールを使用する。検証用リポジトリで同じ SHA のコミットが `Verified` になったかを確認する。

2026-12-07、サンドボックス外で一時 CTK 鍵 `ai-git-verified-test`（`p-384-ne -t none`）を使って署名した[コミット `e5d59f9`](https://github.com/kiyohara/git-secure-enclave-sign/commit/e5d59f91147fd58a8092e66bd167c9565b85314a) を、標準の `ssh-keygen` を使う `git verify-commit` で検証した。鍵の指紋は `SHA256:bcXnS+vyXH0o+PcgxmzuqrkT5gbFOumDCvvaqXZptv0`。同じ公開鍵を GitHub の Signing key に登録し、非公開リポジトリの `verify/ctk-p384` に push した。ブランチ先端の SHA が一致し、REST API の判定は `verified=true`、理由は `valid`（16:11:47 JST）。GraphQL でも SSH 署名の状態は `VALID`、署名者は `kiyohara` だった。

### 検証鍵の削除後

作成時の公開鍵ハッシュを照合して Mac の一時鍵を削除し、`sc_auth list-ctk-identities` が0件になったことを確認した。GitHub 側でも、16:14:10 JST に `kiyohara` の Signing keys 一覧から登録 ID `1401546` と対象の公開鍵が消えたことを確認した。

両方の削除確認後、同じ SHA を指定して REST API に再照会した。判定は `verified=true`、理由は `valid` で、`verified_at` は削除前と同じ `2026-12-07T07:11:47Z` だった。GraphQL でも `verify/ctk-p384` の先端は同じ SHA で、SSH 署名の状態は `VALID`、署名者は `kiyohara` だった。

## 検証結果の一覧

| 条件 | このプロジェクトでの結果 |
| --- | --- |
| 実鍵、アンロック中の probe | 成功（上記の検証専用鍵） |
| 同じ実鍵、画面ロック中の probe | 成功（ロック後に起動・ロック中に終了） |
| 画面ロック後に起動した本 CLI によるコミット署名 | Codex の通常サンドボックス内は鍵検索で失敗、事前承認したサンドボックス外は成功 |
| 本 CLI による実鍵コミットのローカル検証 | 成功（上記の一時鍵） |
| 同一コミットに対する GitHub の判定 | Verified（`e5d59f9`、Mac・GitHub 両方の鍵を削除した後も維持） |

## 配布候補を一時 Homebrew tap から導入した結果

この節は正式タグ作成前の試験記録。v0.1.0 として公開したアーカイブの SHA-256 と検証結果は[初回の正式公開](#初回の正式公開)に記載する。

2026-12-07、Apple Silicon の macOS 27.2.1、Swift 6.4.2、Homebrew 7.0.17 で[ローカルのリリース確認手順](release.md#pr-とローカルでの確認)を実行した。タグを作成せず、候補の版番号に `0.1.0` を使用した。

- arm64 の Release バイナリは ad-hoc 署名の検査を通った。検証したアーカイブの SHA-256 は `0e6da300226bf782267056140b77af10c5672f7e82de4fbbff3daf0dc86382e9`。
- 一時 tap で `brew style`、`brew install`、`brew test` が成功した。Cellar のバイナリはアーカイブ内のものとバイト単位で一致した。
- その CLI に一時ソフトウェア鍵を明示して作成したコミット `cee7441924db401ffd80cb19fafccc592ab9ee01` は、CLI 経由と標準の `/usr/bin/ssh-keygen` 経由の両方で `git verify-commit` に成功した。本文改変後の検証と、別の公開鍵を指定した署名は失敗した。終了後に一時 Formula と tap を削除した。
- 公開 tap の `main`（`e51aa51`）を clone した使い捨て checkout で更新を dry-run した。ローカルコミットの変更は `Formula/git-secure-enclave-sign.rb` の追加のみ。同じ入力を再度渡すと差分を作らず終了した。

2026-12-08、同じ実機で公開時と共通の照合処理を使い、一時 tap から再検証した。Homebrew のインストール記録の版は `0.1.0`、配置された Formula と候補アーカイブの SHA-256 は `bc958ad353c56554cf8602c60f005c50085d6a30079a14be797e2e72a667be44` で一致し、CLI 本体もアーカイブ内と一致した。一時ソフトウェア鍵で署名した `d834b9764a3e65afcd856ce924874a017d351812` は CLI 経由・標準 `ssh-keygen` 経由で検証に成功した。

2026-12-08、MIT ライセンスを同梱した配布候補を同じ実機の一時 tap から導入した。アーカイブ直下の `LICENSE` とインストール先の `$(brew --prefix "$qualified")/LICENSE`（`$qualified` は一時 Formula の完全名）の両方を読み取り、リポジトリの `LICENSE` とバイト単位で一致することを確認した。本文は `slapex`・`bizdate` と同一で、SHA-256 は `a147ae909610474f84da1b7b5d8b7911f03f9389f45ad67c2dc9bb4d8f546273`。

## 初回の正式公開

2026-12-08（JST）、タグ `v0.1.0`（`a0a2064`）のドラフト Release から `git-secure-enclave-sign-0.1.0-macos-arm64.tar.gz` を取得した。実機試験で承認したアーカイブの SHA-256 は `a7cd085c426f395d2caa6350a9ed1375458e4f3f68dd7b2269bae6c16e689464`。[正式 Release と配布物](https://github.com/kiyohara/git-secure-enclave-sign/releases/tag/v0.1.0)

### ドラフトの CLI による実鍵署名

Apple Silicon 搭載の Mac（macOS 27.2.1）で、このアーカイブを一時 tap から導入した。サンドボックス外で `sc_auth` の一時 CTK 鍵（`p-384-ne -t none`）を使い、同じ CLI と鍵で2件のコミットを作成した。

| Git の起動条件 | 署名・検証の結果 |
| --- | --- |
| アンロック中 | 07:37:11 に `git commit -S` が成功（`ee3f2c8`）。 |
| 画面ロック後 | 07:44:16 にロックを検出し、07:44:26.930 に新しい `git commit -S` を起動。07:44:27.016 に無人で完了し、終了直後もロック中だった（`d96f72d`）。 |

両コミットとも、この CLI と macOS 標準の `/usr/bin/ssh-keygen` のそれぞれを使った `git verify-commit` に成功した。ロック中のコミットを公開リポジトリに push すると、GitHub の判定は `Verified` だった。Mac の一時 CTK 鍵と GitHub の Signing key を削除した後も、同じ SHA に対する REST API の応答は `verified=true`、理由は `valid` だった。[GitHub 上のコミット `d96f72d`](https://github.com/kiyohara/git-secure-enclave-sign/commit/d96f72d227bd2248bc2de3cc21df3de95e492be9)

### 正式 Release と公開 tap の照合

公開ワークフローに実機で承認した SHA-256 を指定して Release を公開した。公開アーカイブの SHA-256 と、ワークフローが `kiyohara/homebrew-tap` に追加した Formula の `sha256` は、どちらも承認値と一致した。[公開時の Formula](https://github.com/kiyohara/homebrew-tap/blob/e53c3c48cc7f0efe2fbb698ced085835eaa17555/Formula/git-secure-enclave-sign.rb)

- 実機で `brew install kiyohara/tap/git-secure-enclave-sign` が成功した。インストール記録は `kiyohara/tap` の `0.1.0` で、配置された CLI と `LICENSE` は承認済みアーカイブ内の各ファイルとバイト単位で一致した。
- GitHub Actions の macOS 15 ランナーでも公開 tap から導入し、配布物の照合、`brew test`、一時ソフトウェア鍵で署名したコミットの `git verify-commit` が成功した。[公開・tap 更新・インストールの実行記録](https://github.com/kiyohara/git-secure-enclave-sign/actions/runs/47939516326)
