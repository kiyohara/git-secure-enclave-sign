# Apple Silicon 向けリリース

このページはリリース担当者向けの手順。公開版を使う Mac での更新は [README の日常運用](../README.md#mac-全体への適用と日常運用)を参照。

本体が配布アーカイブと Formula の生成元を持つ。安定版の形式は `vX.Y.Z`。SwiftPM の Release ビルドに含まれる ad-hoc 署名を検査し、Developer ID 署名・公証は行わない。Formula の CPU は arm64、OS 下限は deployment target の macOS 14。実鍵で確認した環境は[検証記録](manual-test.md)に記載する。

## PR とローカルでの確認

PR の `Release preparation` は macOS の arm64 runner で Swift テスト、候補の作成、一時 tap からの導入、公開 tap の使い捨て checkout に対する更新の dry-run を実行する。PR のバージョンには検証用の数値を使用する。同じ手順を Apple Silicon Mac のリポジトリのルートで試せる。dry-run 専用の版には、公開 tap の版より大きい値を選ぶ。

```sh
work="$(mktemp -d)"
version=9999.0.1
python3 -B -m unittest discover -s tools/release/tests
swift build
swift test
bash tools/release/package.sh "$version" "$work/dist"
bash tools/release/verify-install.sh "$version" "$work/dist"
git clone --depth 1 --branch main https://github.com/kiyohara/homebrew-tap.git "$work/tap"
python3 tools/release/formula.py dry-run "$version" "$work/dist" "$work/tap"
```

`verify-install.sh` は CLI が未導入の Homebrew 環境で実行する。検証用 Formula の URL だけをローカルアーカイブに変更し、インストールしたバイナリと梱包物の一致を確認する。そのバイナリで一時ソフトウェア鍵を使ってコミットを作成し、CLI 経由と標準の `/usr/bin/ssh-keygen` の両方で検証する。終了時に一時インストールと tap を片付ける。dry-run はコピーした tap にローカルコミットを作るので、使い捨て checkout を渡す。

## 初回公開の準備

- 公開する履歴・文書を確認して本体を公開する。配布アーカイブに同梱する MIT の [LICENSE](../LICENSE) は、インストール後に `$(brew --prefix kiyohara/tap/git-secure-enclave-sign)/LICENSE` で読める。
- 本体の Actions secret に `HOMEBREW_TAP_GITHUB_TOKEN` を登録する。対象は `kiyohara/homebrew-tap`、必要な権限は Contents の read/write。tap の main への通常の push が許可されていることを確認する。
- 本体の main に両 workflow をマージする。tap の README への製品追加は初回の別作業とする。

## 候補の実機試験と公開

1. リリース対象の main のコミットに安定版タグを付けて push する。`Release preparation` が PR と同じ検証を行い、検証済みのアーカイブ・`SHA256SUMS`・公開用 Formula をドラフト Release に添付する。転送が中断したら、同じ Actions run の失敗した `draft` ジョブを再実行する。元のビルド成果物と既存の添付をバイト単位で照合し、不足分を補う。GitHub が失敗時に残した空の `starter` は、他の添付を照合してから再送する。同タグのドラフトが複数ある場合や、既存の添付が異なる場合は停止する。
2. 同じタグを checkout してドラフトから3ファイルを取得する。たとえば `gh release download v0.1.0 --dir "$work/dist"`（空の保存先を使用）。`python3 tools/release/formula.py check 0.1.0 "$work/dist"` で照合し、SHA-256 を記録する。
3. 実機では一時 tap にダウンロードした Formula を置き、`url` だけを同じアーカイブの絶対 `file://` URL に差し替えてインストールする。[実機試験](manual-test.md#画面ロック後に起動した-git-コミット)の署名 CLI に `$(brew --prefix)/bin/git-secure-enclave-sign` を指定する。一時 CTK 鍵でアンロック中と画面ロック後の新規 Git プロセスによる署名、標準の署名検証、GitHub の Verified を確認する。結果と SHA-256 を記録して一時鍵・検証用インストールを整理する。
4. 実機試験の合格後、担当者が手動で公開 workflow を起動する。この操作が公開承認になる。

   ```sh
   gh workflow run publish-homebrew.yml --ref v0.1.0 -f sha256="<実機で照合した64桁のSHA-256>"
   ```

5. workflow は指定された SHA-256 を照合し、tap の main に新版または内容の異なる同版があればドラフトの公開前に停止する。検査を通ると Release を公開し、公開 URL からも同じアーカイブを取得できることを確認する。続くジョブが `Formula/git-secure-enclave-sign.rb` だけを tap にコミットして push する。新しい macOS runner で `brew install kiyohara/tap/git-secure-enclave-sign` を実行し、インストール記録の版、配置された Formula の SHA-256、実行ファイルの内容を承認済み成果物と照合する。照合と署名試験が成功した時点で公開完了となる。

tap 更新が失敗したら、権限や競合を確認し失敗したジョブを再実行する。別の製品が先に push した場合も新しい main からやり直せる。同じ版・同じ Formula は成功扱いとし、同版での内容変更や旧版への書き戻しは拒否する。成果物の変更が必要なときは新しいバージョンで検証する。

最終インストール試験だけを再実行した時点で tap が次の版に進んでいれば、版の不一致で停止する。後続版のインストール成功を旧版の公開確認に流用しない。
