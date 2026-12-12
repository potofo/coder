# operations

このフォーク（`potofo/coder`）のブランチ `potofo/selfhost-deployment` は、Coder を自宅サーバーで動かし、`https://coder.<公開ドメイン>` で公開している構成の記録。upstream（coder/coder）への変更ではない。

## このブランチで追加したもの

| 場所 | 内容 |
|---|---|
| [`compose.override.yaml`](../compose.override.yaml) | このホスト固有の docker compose の設定（稼働中のファイルそのもの） |
| [`ops/firewall.sh`](../ops/firewall.sh) | 7080 番をリバースプロキシからだけ受け付けるファイアウォール（`coder-firewall.service`） |
| [`ops/render-secrets.sh`](../ops/render-secrets.sh) | 文書の秘匿値とプレースホルダーの相互変換、実値の残りの検査 |
| [`templates-backup/coderserver-with-ai/`](../templates-backup/coderserver-with-ai/) | Coder のテンプレート（[`templates-backup/README.md`](../templates-backup/README.md)） |
| [`secrets.example/`](../secrets.example/) | `secrets/`（Git の対象外）に置くファイルの見本 |
| [`coder/`](coder/) | 構成、構築手順書、検証結果、実行結果、構成図 |
| [`templates/`](templates/) | テンプレートごとの文書。[`dify-on-coder/`](templates/dify-on-coder/)（計画、手順書、記録）、[`hermes-agent/`](templates/hermes-agent/)（[現状](templates/hermes-agent/README.md)、Web の移行手順書） |
| [`m365/`](m365/) | Microsoft 365 の個人契約（Outlook、OneDrive）を n8n、Dify、Hermes から Graph で使う連携アプリの[作成手順書](m365/m365個人アカウント連携アプリ作成手順書.md) |
| [`reference/`](reference/) | 構築手順書が参照する前段（AWS、Entra）とホストの文書の写し |

まず [`coder/coder-public_handoff.md`](coder/coder-public_handoff.md)（構成の現状）を読む。

## 秘匿値

- 秘匿値（ドメイン、IP、メールアドレス、AWS と Entra の ID、ユーザー名、ホスト名、人名）は、`<公開ドメイン>` のようなプレースホルダーにしてある。実値は `secrets/`（Git の対象外）にある。
- 設定ファイルとスクリプトは、実行時に `secrets/` から値を読む。
- 文書の対応表は `secrets/placeholders.tsv`。`ops/render-secrets.sh render operations <リポジトリの外の出力先>` で実値に戻せる。
- コミットの前に `ops/render-secrets.sh check` を実行し、実値が残っていないことを確かめる。
- このブランチにコピーしていない文書へのリンクは「（非公開）」としてある。

## 注意

`/docker/coder` は稼働中のディレクトリで、このブランチのまま使う。`main` に切り替えると、このブランチで管理しているファイル（`compose.override.yaml`、`ops/firewall.sh` など）が作業フォルダから消える。upstream の更新は、このブランチにマージして取り込む。
