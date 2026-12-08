# Git 署名の設定と運用

[README の試験手順](../README.md#使い捨てリポジトリで最初の署名を検証する)で署名とローカル検証が成功した公開鍵を使います。以下の `git-signing-mac` は自分の鍵のラベルに読み替えてください。

## この Mac の既定にする

複数の Mac で dotfiles を共有する場合、署名鍵とプログラムのパスは端末別に管理できます。Git は `include.path` を書いた位置でファイルを読み込みます。読み込み先がない端末では共有設定が有効です。リポジトリに個別の設定があれば、そちらが優先されます。[Git の設定ファイルと include](https://git-scm.com/docs/git-config#_includes)

```mermaid
flowchart TD
    shared["共有の ~/.gitconfig（既存の署名設定）"] --> includeFile{"末尾の include 先はあるか"}
    includeFile -->|"この Mac"| local["~/.gitconfig.local の値を重ねる"]
    includeFile -->|"他の Mac で省略"| defaults["共有の値を使う"]
    local --> repo["リポジトリ個別の設定を重ねる"]
    defaults --> repo
    repo --> git["Git が使う署名プログラムと鍵"]
```

**普段使う信頼リストを特定する。** 以下は同じターミナルで順に実行します。README の試験用リポジトリには専用の信頼リストが指定されているため、端末の既定値は新しい空のリポジトリで調べます。

```sh
check=$(mktemp -d)
git init -q "$check"
git -C "$check" config --show-origin --path --get gpg.ssh.allowedSignersFile
```

- **パスが表示された場合**は、そのファイルを引き続き使います。次のように既存の値を取得し、端末別設定への `gpg.ssh.allowedSignersFile` の追加は省きます。

  ```sh
  signers=$(git -C "$check" config --path --get gpg.ssh.allowedSignersFile)
  ```

- **未設定の場合**（出力なし・終了コード1）は次を実行します。既存ファイルがこの場所にあれば内容を引き継ぎます。

  ```sh
  signers="$HOME/.config/git/allowed_signers"
  git config --file ~/.gitconfig.local gpg.ssh.allowedSignersFile "$signers"
  ```

実際に使うリポジトリでも `git config --show-origin --path --get gpg.ssh.allowedSignersFile` を確認してください。リポジトリ個別設定や条件付き include があれば、そちらの実効値に従います。相対パスは対象リポジトリの作業ツリーを基準に扱い、チーム管理のファイルは管理者の手順で更新します。

**新鍵を追加する。** `git var GIT_COMMITTER_IDENT` でメールを確認し、下の例を置き換えます。`printf` が表示する1行をエディタで `$signers` に追記します。既存の鍵、principal、制約を含む行はそのまま残し、同じ登録があれば追記は不要です。

```sh
pub="$HOME/.config/git/signingkeys/git-signing-mac.pub"
ssh-keygen -lf "$pub" -E sha256
printf '%s %s\n' 'developer@example.com' "$(cat "$pub")"
vi "$signers"
```

**共有設定の末尾に一度だけ追加する。** 共有側には 1Password などの設定を残せます。これらの署名項目は後から読み込んだ値が優先されるので、端末別の include を末尾に置きます。後日共有設定を編集した際も、下の `--show-origin` で実効値を確認できます。

```gitconfig
[include]
    path = ~/.gitconfig.local
```

**端末別設定に書き込む。** 次の例は、この Mac の利用者アカウントで通常の `git commit` にも署名する設定です。読み込み先の `~/.gitconfig.local` は共有・同期の対象から外します。各コマンドは指定した項目だけを設定します。既に共有側で同じ値を使う項目は省略できます。

```sh
git config --file ~/.gitconfig.local gpg.format ssh
git config --file ~/.gitconfig.local gpg.ssh.program "$(command -v git-secure-enclave-sign)"
git config --file ~/.gitconfig.local user.signingKey "$HOME/.config/git/signingkeys/git-signing-mac.pub"
git config --file ~/.gitconfig.local commit.gpgsign true
```

**適用結果を確認する。** README で作ったリポジトリには試験用の個別設定があります。端末別設定を試すときは、上で作成した空のリポジトリを使います。ユーザー名とメールは普段の Git 設定を使います。

```sh
git -C "$check" config --show-origin --get gpg.ssh.program
git -C "$check" config --show-origin --get user.signingKey
git -C "$check" commit --allow-empty -m 'Verify default signing configuration'
git -C "$check" verify-commit HEAD
```

共有側の設定に戻すには、端末別ファイルに追加した署名項目を取り除きます。既存の他の設定や CTK 鍵を削除する必要はありません。

## GitHub に登録する

1. `cat "$HOME/.config/git/signingkeys/git-signing-mac.pub"` で表示した1行をコピーします。
2. GitHub の登録画面で、Title に端末・用途、Key type に **Signing Key**、Key にコピーした行を指定します。SSH 接続に使う Authentication Key は別の登録用途です。[SSH 鍵の登録画面](https://github.com/settings/ssh/new)
3. アカウントで確認済みのコミッターメールで署名し、対象リポジトリに push します。コミット画面の **Verified** を開き、署名鍵の指紋を手元の `ssh-keygen -lf` の出力と照合します。[GitHub の署名検証](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification)

ローカルの Git は `allowed_signers` を参照し、GitHub はアカウントに登録された Signing key を使います。片方への登録はもう片方には反映されません。GitHub は検証済みのコミットについてリポジトリのネットワーク内で検証記録を保持します。過去の Verified は、現在もその鍵を信頼しているという意味にはなりません。[GitHub の検証記録](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification#persistent-commit-signature-verification)

## 鍵の切り替えと退役

```mermaid
flowchart TD
    newKey["別のラベルで新鍵を生成"] --> register["新公開鍵をローカルと GitHub に追加"]
    register --> trial["試験リポジトリで新鍵による署名・検証"]
    trial --> switchKey["端末の user.signingKey を新公開鍵へ変更"]
    switchKey --> confirm["通常のコミットで指紋と Verified を確認"]
    confirm --> retire["旧鍵を退役"]
```

**計画的な鍵更新・Mac の買い替え。** 新しい端末で使う鍵はその端末で生成します。旧鍵を使っている間に、新旧の公開鍵を異なるファイル名で `~/.config/git/signingkeys/` に置き、必要な検証者にも新公開鍵を配ります。README の試験手順と GitHub 登録を新鍵で済ませ、対象の端末別設定の `user.signingKey` を切り替えます。指紋で確認できるまでは旧鍵とその設定を保ちます。

**旧鍵の扱い。** 署名を終えたら、GitHub の Signing keys で対象の指紋を照合して旧鍵を削除できます。Mac 側の秘密鍵を削除する場合は `sc_auth list-ctk-identities -t sha1 -e hex` でラベルと生成時に控えた公開鍵ハッシュを突き合わせ、`sc_auth delete-ctk-identity -h <対象のハッシュ>` を使います。ここで指定する値は `ssh-keygen -lf` の SSH 指紋とは異なります。非エクスポート鍵の削除は取り消せません。正常に退役した鍵で過去の署名をローカル検証する場合は、旧公開鍵と必要な信頼リストの履歴を保存します。

**端末紛失・不正利用の疑い。** 旧端末の操作を待たず、GitHub から旧 Signing key を削除し、旧鍵を信頼している検証者に指紋と失効の理由を通知します。ローカルでは `allowed_signers` の該当行を外すか、運用している `gpg.ssh.revocationFile` によって失効を反映します。GitHub で鍵を削除しても、同じリポジトリネットワークに記録済みの Verified は維持されます。そのため、影響を受けた期間のコミットを個別に確認し、新端末で新鍵を生成・登録します。[Git の SSH 検証設定](https://git-scm.com/docs/git-config#Documentation/git-config.txt-gpgsshrevocationFile)

## 署名方式を選ぶ

| 判断軸 | この CLI（検証済み構成） | 1Password の SSH コミット署名 |
| --- | --- | --- |
| 鍵の保管と端末交換 | Mac ごとの非エクスポート鍵。新しい Mac で新鍵を登録する | 保管庫に SSH 鍵を保存し、保管庫を利用できる端末で設定する |
| 署名時の承認 | `-t none` で本人認証なし。端末上でどのプロセスに鍵を使わせるかが重要 | 1Password の SSH 連携で利用を承認できる。指紋などで操作を確認したい場合の選択肢 |
| 導入・運用 | macOS・CTK と本 CLI を使う。常駐 SSH agent や秘密鍵ファイルの配備は不要 | 1Password アカウント・アプリ・SSH 連携を使う。アプリから Git の署名設定を生成できる |

どちらも Git が扱える SSH 署名を作れます。Mac ごとに鍵を独立させたいか、保管庫と承認操作を共通化したいかで選べます。[1Password の公式手順](https://developer.1password.com/docs/ssh/git-commit-signing/)

## 自動化で別の鍵を使う

人とエージェントで同じ端末設定を使うことも、用途別の鍵を使うこともできます。後者では、たとえば端末の既定を 1Password にし、自動化を起動するプロセスだけで Git の署名設定を上書きします。次は、自動化専用鍵を別に作成・登録済みの場合に、1回のコミットでその設定を使う例です。

```sh
git -c gpg.format=ssh \
    -c gpg.ssh.program="$(command -v git-secure-enclave-sign)" \
    -c user.signingKey="$HOME/.config/git/signingkeys/git-automation.pub" \
    commit -S
```

繰り返し使う場合は、同じ項目をエージェントの起動環境で `GIT_CONFIG_COUNT` と `GIT_CONFIG_KEY_n`・`GIT_CONFIG_VALUE_n` に指定できます。署名に記録されるのは使った鍵です。作業者の判別や内容の承認を必要とする場合は、ジョブログや PR レビューも記録します。

v0.1.0 の試験では、起動状態を維持し、ログイン中に画面をロックした Mac で、事前承認済みのサンドボックス外から起動した Git が署名できました。Codex の通常のサンドボックス内では CTK の鍵検索に失敗しました。署名が必要なプロセスの実行環境を事前に確かめてください。[実行環境別の試験](manual-test.md#画面ロック後に起動した-git-コミット) · [サンドボックス内での利用調査](https://github.com/kiyohara/git-secure-enclave-sign/issues/1)

## 症状別の確認箇所

| 症状 | 確認すること |
| --- | --- |
| 以前のプログラムが起動する | 対象リポジトリで `git config --show-origin --get gpg.ssh.program` と `git config --show-origin --get user.signingKey` を確認する。端末別ファイルの読み込み順やリポジトリの上書きを調べる |
| `P-384 のトークン鍵がありません` | 一覧取得で対象が0件。署名に使う環境で `sc_auth list-ctk-identities` を確認する |
| `指定された公開鍵に一致する鍵は 0 件です（1件必要）`（または複数件） | `user.signingKey` の公開鍵本体を同じ環境の `list-public-keys` の出力と照合する。署名には一致が1件必要 |
| `OpenSSH 形式の P-384 公開鍵を1件指定してください` | `.pub` の鍵種別と行数を調べる。端末で折り返された鍵や複数の公開鍵を貼り付けていないか確認する |
| `トークン identity の検索: OSStatus -25291` | Codex の通常のサンドボックス内で観測した検索失敗。同じユーザーの承認済み実行環境での一覧と比較する。[実機試験の条件](manual-test.md#画面ロック後に起動した-git-コミット) |
| `Good "git" signature` に続き `No principal matched` が出る | 検証側の `gpg.ssh.allowedSignersFile` の設定元、ファイルのメールと公開鍵を確認する。署名データが正しくても、その鍵を信頼する登録が必要 |
| ローカルは成功し GitHub が Unverified | push した SHA、コミッターメール、GitHub の鍵種別と指紋を確認する。ローカルの信頼リストは GitHub に送られない |
