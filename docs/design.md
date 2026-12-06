# 署名の設計と実装順

Git がコミットごとに起動する小さな Swift CLI とする。Security.framework と CryptoKit を利用し、SSH agent ソケットや常駐サービスの管理を省く。

| 項目 | 初期方針 |
| --- | --- |
| 鍵の指定 | `user.signingKey` で指定された公開鍵から SSH 指紋を求め、既存の CryptoTokenKit（CTK）identity と照合する。鍵がない場合や一意に決まらない場合は失敗させる。鍵の生成・登録は利用者が行う。 |
| 無人利用 | AI 用に `sc_auth` の `p-384-ne -t none` で作った鍵を想定する。無人での利用はその端末で署名を依頼できるプロセスに委ねる権限になる。ロック中の利用可否は実機で確認する。 |
| 署名形式 | 通常の `ecdsa-sha2-nistp384` 公開鍵と、名前空間 `git` の OpenSSH SSHSIG。Git が渡した元のバイト列をそのまま扱う。 |
| Git との受け渡し | Git が呼び出す `-Y sign -n git -f …` に合わせて署名を出力する。検証用の呼び出しは標準の `/usr/bin/ssh-keygen` に委譲する方針。 |

## 最初の三段階

1. **鍵が使える条件を確かめる。** 実装を進める前に、同じ CTK 鍵でアンロック中・画面ロック中の署名を比較する。[実機検証](manual-test.md)
2. **SSH 署名を書き出す。** 一時的なソフトウェア鍵で Git と接続する。SSHSIG のメッセージハッシュは SHA-512、P-384 の署名演算は ECDSA/SHA-384 とする。Apple の DER 形式の署名を CryptoKit で読み、整数 r と s をそれぞれ SSH の mpint として符号化する。標準の `git verify-commit` を相互運用テストに使う。
3. **実鍵とつなぐ。** 鍵の不一致・利用不能時の終了状態を検証し、実鍵で署名した同一のコミットについて、ローカル検証と GitHub の判定を記録する。

形式の根拠は [OpenSSH の SSHSIG 仕様](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig) と [RFC 5656 §3.1.2](https://www.rfc-editor.org/rfc/rfc5656#section-3.1.2)。CTK 由来の P-384 鍵での署名・検証には [第三者の実機報告](https://github.com/maxgoedjen/secretive/issues/888#issuecomment-7452468136) がある。GitHub での本人との紐付けは [GitHub の SSH コミット署名の仕様](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification#ssh-commit-signature-verification) に従う。
