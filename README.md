# git-secure-enclave-sign

Mac の Secure Enclave に署名用の秘密鍵を置いたまま、Git コミットに SSH 署名する CLI です。署名に必要なのは、その Mac と鍵を利用できるプロセスです。秘密鍵ファイルをホームディレクトリやバックアップに配る必要はありません。コミットを受け取る側は、公開鍵と標準の Git・OpenSSH で検証できます。

## 利用の流れ

```mermaid
flowchart LR
    subgraph mac["署名する Mac"]
        pub["公開鍵 .pub"] -->|"user.signingKey"| git["git commit -S"]
        git -->|"署名するデータと公開鍵"| cli["git-secure-enclave-sign"]
        cli -->|"一致する鍵に署名を依頼"| ctk["macOS / CTK の非エクスポート鍵"]
        ctk -->|"署名値"| cli
        cli -->|"SSHSIG"| git
    end
    git --> commit["署名済みコミット"]
    commit --> verify["git verify-commit"]
    commit --> gh["GitHub"]
    pub -->|"allowed_signers に登録"| verify
    pub -->|"Signing key に登録"| gh
```

`sc_auth` で鍵を生成し、Git の `user.signingKey` にその**公開鍵**のファイルを指定します。Git が `gpg.ssh.program` としてこの CLI を呼ぶと、CLI は CryptoTokenKit（CTK）の証明書に含まれる P-384 公開鍵を照合し、完全一致が1件のときだけ macOS に署名を依頼します。第三者が SSH 署名から確認できるのは、対応する鍵でそのコミットが署名されたことまでです。鍵の保管場所や本人の内容承認を示す証明は含まれません。[署名の設計](docs/design.md)

**鍵を作る前に**　v0.1.0 で実機検証した構成は `p-384-ne -t none` です。`-ne` は非エクスポート型、`-t none` は署名ごとの本人認証を求めない設定です。同じユーザー環境でこの鍵にアクセスできるプロセスは、本人が離席中でも署名できます。CLI は認証 UI を抑止します。`-t bio` による都度承認は v0.1.0 の実機検証対象外です。署名のたびに指紋などで承認したい場合は、[1Password との比較](docs/operations.md#署名方式を選ぶ)を参照してください。

## インストール

Homebrew の配布対象は Apple Silicon・macOS 14 以降、Git は SSH 署名に対応した 2.34 以降を使用します。Formula の OS 下限と、CTK 実鍵で試験した OS は異なります。鍵を作る Mac では `man sc_auth` で `create-ctk-identity` と `p-384-ne` が利用できることも確認してください。

```sh
brew install kiyohara/tap/git-secure-enclave-sign
git-secure-enclave-sign --help
```

v0.1.0 は macOS 27.2.1 の実機で、ログイン・起動状態を保った Mac の画面ロック後に起動した Git から署名し、ローカル検証と GitHub の Verified を確認しました。[リリースと配布物](https://github.com/kiyohara/git-secure-enclave-sign/releases/tag/v0.1.0) · [実機試験の条件と結果](docs/manual-test.md#初回の正式公開)

## 使い捨てリポジトリで最初の署名を検証する

以下は同じターミナルで順に実行します。試験用の Git 設定は新規リポジトリだけに書き込みます。CTK 鍵は macOS のユーザー環境に作られ、リポジトリを片付けた後も使えます。

### 1. 鍵を用意し、公開鍵の指紋を確認する

ラベルには端末と用途が分かる名前を付けます。公開鍵一覧の行末は証明書の表示名で、同名の鍵もあり得ます。新規生成と既存鍵の再利用では、次のいずれかの方法で公開鍵を特定します。

```sh
label=git-signing-mac
mkdir -p "$HOME/.config/git/signingkeys"
pub="$HOME/.config/git/signingkeys/$label.pub"
sc_auth list-ctk-identities -t sha1 -e hex
```

**新しく作る場合。** 未使用のラベルを選び、生成直前の公開鍵一覧を保存します。最初の鍵で `P-384 のトークン鍵がありません` と表示された場合は空の一覧で進めます。鍵検索のエラーが出た場合は、原因を解消してから一覧を取り直してください。

```sh
keys=$(mktemp -d)
git-secure-enclave-sign list-public-keys > "$keys/before"
```

次の生成は一度だけ実行します。試験中は他の鍵の作成・削除やトークンの抜き差しを避けてください。生成前後の `sc_auth` 一覧で増えた1件の鍵種別・保護設定を確認し、退役用の公開鍵ハッシュを控えます。

```sh
sc_auth create-ctk-identity -l "$label" -k p-384-ne -t none
sc_auth list-ctk-identities -t sha1 -e hex
git-secure-enclave-sign list-public-keys > "$keys/after"
```

次の例は OpenSSH 公開鍵の本体（2列目）を比較し、以前の鍵がすべて残り、新しい鍵が1件だけ増えたときに保存します。保存先が既にあれば上書きしません。差分が一意でない場合は、鍵を再生成せず一覧の変化を確認してください。

```sh
awk '
    FILENAME == ARGV[1] { previous[$2] = 1; next }
    $2 in previous { seen[$2] = 1; next }
    { added++; candidate = $0 }
    END {
        for (key in previous) if (!(key in seen)) exit 1
        if (added != 1) exit 1
        print candidate
    }
' "$keys/before" "$keys/after" > "$keys/new.pub" &&
    (set -C; cat "$keys/new.pub" > "$pub") &&
    ssh-keygen -lf "$pub" -E sha256
```

最後に表示された SSH 指紋を、この端末の鍵の記録として控えます。保存に失敗した場合は次の手順に進む前に、対象のファイルと指紋を確認してください。

**既存の鍵を使う場合。** `p-384-ne -t none` で作成したときに保存した公開鍵ファイルのパスを `pub` に設定し、`ssh-keygen -lf "$pub" -E sha256` を実行します。公開鍵ファイルが手元にない場合は、`git-secure-enclave-sign list-public-keys` から候補の1行を一時ファイルに保存し、`ssh-keygen -lf` で得た指紋を**以前に独立して記録した SSH 指紋**と比較します。一致した1行だけを未使用の `$pub` に保存してください。対応を確認できない場合は、表示名から推測して信頼リストに登録しないでください。`sc_auth` が削除に使うハッシュと OpenSSH の指紋は用途も形式も異なります。

### 2. 試験用の Git 設定と信頼リストを用意する

`name` と `email` は自分の値に変更します。GitHub でも確認する場合は、そのアカウントで確認済みのコミッターメールを使います。信頼リストの1行は「誰の署名として信頼するか」と「公開鍵」の組です。ここでは試験専用ファイルを作り、普段使う信頼リストへの登録は試験後に行います。

```sh
name='Example Developer'
email='developer@example.com'
trial=$(mktemp -d)
trial_signers=$(mktemp "$HOME/.config/git/allowed_signers.trial.XXXXXX")
printf '%s %s\n' "$email" "$(cat "$pub")" > "$trial_signers"

git init -q "$trial"
git -C "$trial" config user.name "$name"
git -C "$trial" config user.email "$email"
git -C "$trial" config gpg.format ssh
git -C "$trial" config gpg.ssh.program "$(command -v git-secure-enclave-sign)"
git -C "$trial" config user.signingKey "$pub"
git -C "$trial" config gpg.ssh.allowedSignersFile "$trial_signers"
```

### 3. 署名して Git 標準の検証を通す

```sh
git -C "$trial" commit --allow-empty -S -m 'Verify signing on this Mac'
git -C "$trial" verify-commit HEAD
```

`Good "git" signature for …` のメールと SHA-256 指紋が手順1・2の値に一致すれば成功です。検証には署名時の Mac も秘密鍵も不要です。試験後は `$trial` と `$trial_signers` を片付けられます。鍵も試験限りにする場合は[鍵の退役手順](docs/operations.md#鍵の切り替えと退役)を参照してください。

## Mac 全体への適用と日常運用

| やりたいこと | 操作 |
| --- | --- |
| この Mac の既定にする | 共有の `~/.gitconfig` の末尾で `~/.gitconfig.local` を読み込み、端末別ファイルに署名プログラムと公開鍵を指定します。`commit.gpgsign = true` で通常の `git commit` にも署名します。[設定例と確認方法](docs/operations.md#この-mac-の既定にする) |
| GitHub で Verified にする | GitHub の **SSH and GPG keys → New SSH key** で同じ公開鍵を **Signing Key** として登録し、push 後に対象コミットを確認します。[登録とローカル検証の違い](docs/operations.md#github-に登録する) |
| ソフトウェアを更新する | `brew update`、`brew upgrade kiyohara/tap/git-secure-enclave-sign` の順に実行します。既存の鍵で試験コミットを作り、同じ指紋で検証できることを確認します。 |
| 鍵や Mac を交換する | 新鍵を先に登録し、署名と検証を確認してから旧鍵を退役させます。端末を紛失した場合は信頼の取り消しを先に行います。[鍵の切り替えと退役](docs/operations.md#鍵の切り替えと退役) |
| 手動コミットと自動化で鍵を分ける | Git を起動する環境ごとに鍵と署名プログラムを指定できます。[1Password との併用・エージェントの例](docs/operations.md#自動化で別の鍵を使う) |
| 署名・検証が失敗する | 設定の読み込み元、鍵の指紋、検証側の信頼リストを順に調べます。[症状別の確認箇所](docs/operations.md#症状別の確認箇所) |

## 開発

macOS と Swift 6.0 以降を使います。ソフトウェア鍵での相互運用試験は個人の鍵や GitHub アカウントに触れず、Git が署名を読み書きできることを確かめます。

```sh
swift build
swift test
sh tools/test-software-signing.sh
```

[開発ガイド](AGENTS.md) · [署名実装](Sources/GitSecureEnclaveSign) · [設計判断](docs/design.md) · [CTK 実機検証](docs/manual-test.md) · [配布担当者向けリリース手順](docs/release.md) · [MIT ライセンス](LICENSE)
