# SSH コミット署名の設計

Git がコミットごとに起動する Swift CLI で、macOS のトークン鍵を OpenSSH 形式のコミット署名に接続する。Security.framework と CryptoKit を利用し、SSH agent ソケットや常駐サービスの管理を省く。利用者向けの設定と検証は [README](../README.md#利用の流れ) を参照。

| 項目 | v0.1.0 の設計 |
| --- | --- |
| 鍵の指定 | `user.signingKey` で指定された OpenSSH 公開鍵の blob を、既存の CryptoTokenKit（CTK）identity の証明書から構成した blob と照合する。鍵がない場合や一意に決まらない場合は失敗させる。鍵の生成・登録は利用者が行う。 |
| 無人利用 | 検証した鍵生成条件は `sc_auth` の `p-384-ne -t none`。鍵を利用できるプロセスに署名を委ねる。CLI は認証 UI を抑止する。[画面ロック中の試験条件と結果](manual-test.md#初回の正式公開) |
| 署名形式 | 通常の `ecdsa-sha2-nistp384` 公開鍵と、名前空間 `git` の OpenSSH SSHSIG。Git が渡した元のバイト列をそのまま扱う。 |
| Git との受け渡し | Git が呼び出す `-Y sign -n git -f …` に合わせて署名を出力する。検証用の呼び出しは標準の `/usr/bin/ssh-keygen` に委譲する。 |

## 実装と検証の経緯

1. **鍵が使える条件を確かめる。** 実装を進める前に、同じ CTK 鍵でアンロック中・画面ロック中の署名を比較する。[実機検証](manual-test.md)
2. **SSH 署名を書き出す。** 一時的なソフトウェア鍵で Git と接続する。SSHSIG のメッセージハッシュは SHA-512、P-384 の署名演算は ECDSA/SHA-384 とする。Apple の DER 形式の署名を CryptoKit で読み、整数 r と s をそれぞれ SSH の mpint として符号化する。標準の `git verify-commit` を相互運用テストに使う。
3. **実鍵とつなぐ。** 鍵の不一致・利用不能時の終了状態を検証し、実鍵で署名した同一のコミットについて、ローカル検証と GitHub の判定を記録する。

### 第2段階の実装

`SSHSIG.sign` は Git が用意したファイルのバイト列をハッシュし、署名対象を組み立てる。呼び出し元が渡す署名関数は、そのデータに対する ECDSA/SHA-384 の DER 署名を返す。SSHSIG の組み立てと DER から SSH の整数対への変換を共通にし、第3段階ではこの署名関数を CTK 鍵に接続する。

検証時はラッパーから `--test-software-key` に一時鍵の PKCS#8 PEM を明示する。CLI はそこから公開鍵を導出し、Git の `-f` で渡された OpenSSH 公開鍵と鍵種別・公開鍵 blob が一致した場合だけ、入力ファイルに対応する `.sig` を書く。Git の検証操作は `/usr/bin/ssh-keygen` に委譲する。

### 第3段階の実装

通常の署名では認証 UI を禁止したコンテキストでトークンのアクセスグループを検索し、証明書の P-384 公開鍵を比較する。Git が指定した鍵と完全一致する identity が1件のときだけ、その秘密鍵参照で `SecKeyCreateSignature` を呼ぶ。ラベルは表示用であり、同名鍵の選択には使わない。公開鍵の取得には同じ列挙処理を使う。非エクスポート・認証方式の指定は `sc_auth` での鍵作成時に行う。

非エクスポート性は鍵生成時の設定に依存する。CLI による公開鍵の一致確認と、リモートの検証者による SSHSIG の検証は、それぞれ鍵の選択と署名の正当性を確認する。SSH 署名そのものにハードウェアのアテステーションは含まれない。

形式の根拠は [OpenSSH の SSHSIG 仕様](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig) と [RFC 5656 §3.1.2](https://www.rfc-editor.org/rfc/rfc5656#section-3.1.2)。CTK 由来の P-384 鍵での署名・検証には [第三者の実機報告](https://github.com/maxgoedjen/secretive/issues/888#issuecomment-7452468136) がある。GitHub での本人との紐付けは [GitHub の SSH コミット署名の仕様](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification#ssh-commit-signature-verification) に従う。
