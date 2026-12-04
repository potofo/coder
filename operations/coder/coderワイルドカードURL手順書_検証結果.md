# Coder ワイルドカード URL 手順書 ドライラン検証結果

- **検証日**：2026-12-05
- **対象**：[coderワイルドカードURL手順書.md](coderワイルドカードURL手順書.md)（手順 1 から 9、切り戻し）
- **方法**：手順書のコマンドと前提を、実機の現況とソースに突き合わせた。**AWS、Lightsail、Coder の状態は変えていない。**
  - **AWS**：STS、IAM、CloudFront、ACM、Route 53 は Get と List だけを使った。作成と変更のコマンド（`create-distribution`、`change-resource-record-sets`）は、送り先を閉じたローカルのポート（`--endpoint-url http://127.0.0.1:9`）にして、AWS CLI の入力検査だけを通した（AWS には何も送られない）。CloudFront の設定は権限 700 の作業ディレクトリに取り、確認の後に消した。
  - **Lightsail**：SSH で `nginx.conf.template` を読み、稼働中の `nginx.conf` と一致することを確かめた。TLS の証明書を `openssl s_client` で読んだ。ファイルは変えていない。
  - **nginx**：手順書の server ブロックを足したテンプレートを、<自宅サーバー> の使い捨てのコンテナ（`nginx:1.27.5`、Lightsail と同じ版）で `nginx -t` にかけ、ホスト名ごとの振り分けを `curl` で確かめた。証明書は仮のもの、秘密値は仮の値にした。
  - **Coder**：手順 6 は、`compose.yaml`、`compose.override.yaml`、`secrets/` を作業用ディレクトリに写し、そこで `docker compose config` を実行した（作業後に消した）。Coder の応答は `http://127.0.0.1:7080` に GET だけを送って確かめた。動作は v2.39.1（`6e6ab22`）のソースで確かめた。
- **結論**：手順の流れと前提は、実機とソースに一致している。**そのまま実行すると確認が失敗する箇所が 1 つ**（#1）、**直した方がよい箇所が 1 つ**（#2）あった。どちらも手順書に反映済み。
- **反映状況（2026-12-05）**：#1 と #2 を手順書に反映した。あわせて、運用者の依頼で §1.5「公開方式の選択肢（D1）」（A1-a、A1-b、A2、B、C）を手順書に足した。

---

## 1. 指摘事項

| # | 重要度 | 手順 | 内容 | 直し方（反映済み） |
|---|---|---|---|---|
| 1 | 🔴 確認が失敗する | 手順 6 | **`/api/v2/applications/host` は認証が要る。** 手順書のコマンド（トークンなし）では「You are signed out ...」が返り、`jq -r .host` は `null` になる | `claude-operator` のトークンを `Coder-Session-Token` ヘッダーで付ける。付けると、設定前は `{"host":""}` が返ることを確かめた |
| 2 | 🟡 低 | 手順 3 | **nginx のコメントにプレースホルダー `<CloudFront配信ID(coderアプリ)>` が残る。** 配信 ID は手順 4 で決まるので、手順 3 の時点では実値を書けない。そのまま Lightsail のテンプレートに入る | コメントを「CloudFront の *.coder 用の配信から来る」にし、ID を書かない |
| 3 | ℹ️ 参考 | 手順 5 | 手順 5 の後、手順 6 の前に `*.coder` のホストを開くと、Coder はダッシュボードとして 200 を返す（`Host: x--y--z--w.coder.<公開ドメイン>` で確かめた）。手順書の期待値「200 か 404」を「200」にした | 反映済み。手順 5 と 6 は間を空けずに行う（手順書に記載済み） |

---

## 2. 確認して問題なかったこと

### 2.1 AWS

| 手順書の前提 | 実機 |
|---|---|
| AWS の認証と権限 | `arn:aws:iam::<account>:user/potofo`。グループは Administrators（管理ポリシーは `IAMUserChangePassword` だけ、インラインポリシーはなし） |
| 既存の配信 | 1 つ。代替ドメインは 9 個（coder、dify、n8n、auth、librechat、s、books、hermes、t3）。この手順では変えない |
| 既存の証明書 | ACM（us-east-1）に `*.<公開ドメイン>` の 1 枚（ISSUED、使用中）。`*.coder.<公開ドメイン>` は含まない |
| Route 53 | `coder.<公開ドメイン>` には A と AAAA だけがある。`*.coder` のレコードはまだない（`dig` で空） |
| 手順 2 のコマンド | `acm request-certificate` の `--domain-name`、`--validation-method`、`--key-algorithm`（`RSA_2048` は既定値でもある）、`--tags` がある。待機の `acm wait certificate-validated`、`route53 wait resource-record-sets-changed`、`cloudfront wait distribution-deployed` もある |
| 手順 4 の配信の設定 | 手順書の `jq` で、既存の配信から新しい配信の設定を作れた。代替ドメインは `*.coder.<公開ドメイン>` だけ、オリジンは `origin.<公開ドメイン>`（https-only、TLSv1.2）、ヘッダーは `X-Origin-Verify`（値は 48 文字、表示していない）、キャッシュは `4135ea2d-…`（Managed-CachingDisabled）、オリジンへの要求は `216adef6-…`（Managed-AllViewer）、利用者側は redirect-to-https、価格クラス PriceClass_200、HTTP/1.1、IPv6 有効。AWS CLI の入力検査を通った |
| 手順 5 の Route 53 の JSON | 手順書のヒアドキュメントで、`*.coder.<公開ドメイン>` の A と AAAA（エイリアス先のゾーン `Z2FDTNDATAQYW2`）が作られる。AWS CLI の入力検査を通った |
| オリジンの証明書と Host ヘッダー | Lightsail の証明書は `origin.<公開ドメイン>` だけを対象にしている（SNI を何にしても同じ証明書）。既存の配信は、同じオリジンと Managed-AllViewer（Host ヘッダーを渡す）で 9 ホストを配信できている。新しい配信も同じ設定にするので、`*.coder` でも同じに動くと判断した（実施の手順 7 で確かめる） |

### 2.2 Lightsail の nginx

| 手順書の前提 | 実機と検査の結果 |
|---|---|
| ファイルと版 | `/home/ubuntu/frontstack/` に `nginx.conf.template`（261 行、秘密値は `__ORIGIN_SECRET__` のまま）と `nginx.conf`（600）。稼働中の `nginx.conf` はテンプレートと一致（秘密値を伏せて比較）。nginx は 1.27.5 |
| ポート | コンテナ `frontstack-nginx-1` が 443 → 8443、80 → 8080 |
| 既定のサーバー | `server_name origin.<公開ドメイン> _;`。知らないホスト名には 404 |
| 追加するブロック | テンプレートの最後の `}` の直前に足すと、差分は 22 行だけ。`nginx -t` は、今のテンプレートでも足したテンプレートでも通った |
| 振り分け（使い捨てのコンテナで確認） | `x--main--ws--user.coder.<公開ドメイン>` は、秘密のヘッダーなしで 403、ありで新しいブロックが Coder に転送した。`coder.<公開ドメイン>` は既存のブロックのまま（ヘッダーなしで 403）。`unknown.<公開ドメイン>` は既定のサーバーの 404。nginx の `*.coder` は 2 段以上の名前（`a.b.coder`）にも一致するが、CloudFront のワイルドカードは 1 段だけなので、届くのは 1 段の名前だけ |

### 2.3 Coder

| 手順書の前提 | 結果 |
|---|---|
| 現在の設定 | `CODER_WILDCARD_ACCESS_URL` は未設定（コンテナの環境変数にない）。`/api/v2/applications/host` は `{"host":""}` |
| 手順 6 の `compose.override.yaml` の 1 行 | 作業用のコピーで `docker compose config` が `*.coder.<公開ドメイン>` に展開した。`secrets/compose.env` に値がないと、`required variable CODER_WILDCARD_ACCESS_URL is missing a value` で止まる（空の値で起動しない） |
| バックアップ | `compose.override.yaml.bak.*` は Git の対象外（`git check-ignore`）。`secrets/` も対象外 |
| アプリのホスト名 | `<アプリ>--<エージェント>--<ワークスペース>--<ユーザー>`（`appurl.go` の `ApplicationURL.String`）。Dify は `dify--main--dify-p1--potofo` |
| 手順 7 の「Application Not Found」 | 存在しないアプリには、この文言の 404 のページが返る（`errors.go` の `WriteWorkspaceApp404`。パス型の存在しないアプリで、HTML に文言が入ることを確かめた） |
| 手順 8 の未ログインと別ユーザー | 未ログインで存在するアプリを開くと、`coder.<公開ドメイン>/api/v2/applications/auth-redirect` に回される。権限のないユーザーのトークンでは「Application Not Found」の 404（`db.go` の `Issue`）。v2.39.1 では、`Coder-Session-Token` ヘッダーのトークンもアプリの認証に使われる |

### 2.4 既存のホストの応答（手順 7 の比較の基準）

| ホスト | coder | dify | n8n | auth | librechat | s | books | hermes | t3 |
|---|---|---|---|---|---|---|---|---|---|
| 応答（2026-12-05） | 200 | 302 | 302 | 204 | 302 | 302 | 302 | 302 | 200 |

---

## 3. 実施のときにしか確かめられないこと

| 項目 | 手順 | 確かめ方 |
|---|---|---|
| ACM の DNS の検証が通り、ISSUED になる | 2 | 手順書のとおり |
| 新しい配信の作成と展開（代替ドメインに `*.coder.<公開ドメイン>` を付けられる） | 4 | 手順書のとおり。CloudFront は、証明書が代替ドメインを含むことを求める |
| 新しい配信からオリジンへの接続（Host ヘッダーが `*.coder` のとき） | 5、7 | 手順 7 の 1 と 2 |
| Coder の作り直しの間（数十秒）の影響 | 6 | ワークスペースの再接続を確かめる。アップグレード手順書と同時には行わない |
| ブラウザでのアプリの認証（auth-redirect の後に Dify が開く） | 8 | 運用者がブラウザで確かめる |
| CloudFront 経由での Dify の WebSocket と逐次表示 | 8 | Dify のワークフローのテスト実行が画面で完了すること |

---

## 4. 実施前に決めること

なし。D1 は A1-a に決まっている。手順 8 の「別ユーザー」の確認は `claude-operator` のトークンで行う。Coder の Member のテスト用ユーザーは作らない。
