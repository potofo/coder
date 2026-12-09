# Coder アップグレード手順書（v2.39.1 → v2.40.0 ESR）

`<自宅サーバー>` の Docker（docker compose）で動かしている Coder を、v2.39.1 から v2.40.0 に上げる手順。v2.40.0 は Extended Support Release（ESR、`.0` のリリース日から 12 か月サポート）。

| 項目 | 内容 |
|---|---|
| 対象 | `/docker/coder` のコンテナ `coder-coder-1`（`coder-database-1` の `postgres:17` は変えない） |
| 版 | `ghcr.io/coder/coder:v2.39.1` → `ghcr.io/coder/coder:v2.40.0` |
| 変更するファイル | `compose.override.yaml` の `image:` の 1 行だけ |
| 停止時間 | 数分（起動時の DB マイグレーションが終わるまで `/healthz` は応答しない） |
| 戻し方 | **DB のバックアップの復元だけ**。v2.40.0 がマイグレーションした DB では v2.39.1 は起動しない |

参照した資料:

- [Upgrade（v2.39.1 のドキュメント）](https://coder.com/docs/@v2.39.1/install/operate/upgrade): docker compose なら `docker-compose pull coder && docker-compose up -d coder`。事前に DB のスナップショットを取る（ロールバックは未対応）
- [Upgrading Best Practices](https://coder.com/docs/install/operate/upgrade/best-practices)
- [ESR 2.34 → 2.40 のアップグレードガイド](https://coder.com/docs/@main/install/operate/upgrade/esr-2-34-2-40-upgrade/)
- [v2.40.0 のリリースノート](https://github.com/coder/coder/releases/tag/v2.40.0)
- [リリースとサポートの方針](https://coder.com/docs/install/releases)

---

## 1. v2.40.0 の変更点とこの環境への影響

### 1.1 破壊的変更（リリースノートの Breaking changes）

| 変更 | この環境への影響 |
|---|---|
| ワークスペースアプリに Coder のセッショントークンを渡さなくなった（`Coder-Session-Token` ヘッダーと `coder_session_token` クエリを転送しない、#31633） | なし。`templates/coderserver-with-ai` のアプリ（code-server など）は訪問者のトークンを使っていない（`CODER_AGENT_TOKEN` だけ） |
| エージェントの環境変数の値を API と `coder list -o json` で `***REDACTED***` にする（#31932） | なし。値を API から読むスクリプトは無い |
| 旧 AI Gateway の Prometheus メトリクス名を削除（#32381） | なし。Prometheus で Coder を監視していない |
| AI 利用額の CSV にクライアント列を追加（#32474） | なし |

### 1.2 起動を止める設定（2.38 までの変更、確認済み）

ESR ガイドで「残っていると `coderd` が起動しない」とされる設定は、この環境には無い（2026-12-05 に確認）。

| 確認項目 | 結果 |
|---|---|
| `CODER_AIBRIDGE_*`、`CODER_AI_GATEWAY_*`、`CODER_HIDE_AI_TASKS` | 設定なし |
| `CODER_SSH_HOSTNAME_PREFIX` に `*` や `?` | 設定なし |
| `login_type = 'none'` の一般ユーザー（2.37 でパスワードなしのパスワードログインに変換） | 0 人（`none` の 1 件はシステムユーザー） |

### 1.3 その他

- `/api/v2/buildinfo` の応答とログで、マイグレーションの経過が見られる（`committed database migrations` / `still applying database migration` / `migration failed, transaction rolled back, no changes saved`）。失敗したときは DB は旧スキーマのまま残る。
- 同梱の Terraform は 1.17 系。テンプレートの再 push は必須ではない。
- ワークスペースのエージェントは、**ワークスペースを再起動したときに** 2.40 の版になる。
- GitHub のリリースには「mainline のリリース。ステージング環境の無い企業顧客には、最新の stable（2026-12-04 時点で v2.39.5）を勧める」とある。v2.40.0 は 12 月 1 日に出たばかりなので、急がないなら v2.40.1 以降を待つ選択もある（§2）。

---

## 2. 実施前に決めること

| # | 決めること | 推奨 |
|---|---|---|
| U1 | 実施日時 | 利用の少ない時間帯。利用者に数分止まることを伝える |
| U2 | 上げる版 | `v2.40.0`。実施日に v2.40.x のパッチが出ていれば、その最新版を使い、本書の `v2.40.0` を読み替える |
| U3 | 動いているワークスペースの扱い | 作業後に各自（または管理者）が再起動する。止めずに作業してもよいが、エージェントは再起動まで旧版のまま |

---

## 3. 手順 1: 事前の確認とバックアップ

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S); echo $ts      # 以後の手順でも同じ ts を使う
mkdir -p /docker/backup/coder

# 1) 現況（記録用）
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version     # v2.39.1+6e6ab22
docker compose ps
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # dirty が f であること
git status --short                         # 想定外の変更が無いこと

# 2) 新しいイメージがあること（取得は手順 2 で行う）
docker manifest inspect ghcr.io/coder/coder:v2.40.0 >/dev/null && echo OK

# 3) 設定ファイル
cp -p compose.override.yaml compose.override.yaml.bak.$ts

# 4) データベース（戻すときに使う唯一の手段。必ず取る）
docker exec coder-database-1 pg_dump -U username coder | gzip > /docker/backup/coder/coder-$ts.sql.gz
chmod 600 /docker/backup/coder/coder-$ts.sql.gz
gunzip -t /docker/backup/coder/coder-$ts.sql.gz && ls -la /docker/backup/coder/coder-$ts.sql.gz

# 5) ESR ガイドの確認項目（§1.2 の再確認。何も出ないこと / 0 であること）
docker exec coder-coder-1 env | grep -E 'AIBRIDGE|AI_GATEWAY|HIDE_AI_TASKS|SSH_HOSTNAME_PREFIX'
docker exec coder-database-1 psql -U username -d coder -Atc \
  "select count(*) from users where login_type='none' and not is_system and not deleted"
```

---

## 4. 手順 2: 版を書き換えて起動する

公式の手順（`docker-compose pull coder && docker-compose up -d coder`）を、版を `compose.override.yaml` で固定しているこの環境に合わせたもの。`docker-compose`（v1）ではなく `docker compose`（v2 のプラグイン）を使う。

```sh
cd /docker/coder

# 1) 版を書き換える
sed -i 's|ghcr.io/coder/coder:v2.39.1|ghcr.io/coder/coder:v2.40.0|' compose.override.yaml
grep -n 'image:' compose.override.yaml      # ghcr.io/coder/coder:v2.40.0 であること
docker compose config --images             # coder が v2.40.0、database が postgres:17 であること

# 2) 先にイメージを取得する（停止時間を短くするため）
docker compose pull coder

# 3) coder だけ作り直す（database はそのまま）
docker compose up -d coder

# 4) マイグレーションの完了を待つ（数分。Ctrl-C でログの表示だけ止める）
docker compose logs -f --since 5m coder | grep -E --line-buffered \
  'migration|Started HTTP listener|View the Web UI|error|fatal'
#   成功: "committed database migrations" ... status=success
#   待ち: "still applying database migration"（state=waiting_on_lock なら blocked_by の PID を確認）
#   失敗: "migration failed, transaction rolled back, no changes saved" → §7 の切り戻し
```

- 15 分を超えても終わらないとき、またはコンテナが再起動を繰り返すときは、§7 の切り戻しを行う。

---

## 5. 手順 3: 動作を確認する

```sh
cd /docker/coder

# 1) 版とヘルスチェック（ホストの中から。127.0.0.1:7080 は DOCKER-USER を通らない）
curl -s http://127.0.0.1:7080/healthz; echo                          # OK
curl -s http://127.0.0.1:7080/api/v2/buildinfo | jq -r .version      # v2.40.0+...
docker compose ps                                                    # coder-coder-1 が Up
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 版が上がり、dirty が f

# 2) 公開 URL
curl -s -o /dev/null -w '%{http_code}\n' https://coder.<公開ドメイン>/healthz      # 200
curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' \
  https://coder.<公開ドメイン>/api/v2/users/oidc/callback                          # 307 で login.microsoftonline.com へ

# 3) ファイアウォールが生きていること（コンテナの作り直しで DOCKER-USER の規則は消えない）
systemctl is-active coder-firewall.service
iptables -S DOCKER-USER | head

# 4) CLI（コンテナの中）
docker exec coder-coder-1 coder version
docker exec coder-coder-1 coder whoami        # 失効していれば coder login をやり直す
```

ブラウザでの確認（運用者と）:

| # | 確認 | 期待 |
|---|---|---|
| 1 | `https://coder.<公開ドメイン>` に Entra ID でサインイン | ダッシュボードが開き、フッターの版が v2.40.0 |
| 2 | 既存のワークスペースを 1 つ **再起動** | 起動し、エージェントが Connected。エージェントの版が v2.40.0 |
| 3 | code-server を開く、ターミナルを開く | 開ける（`CODER_DERP_FORCE_WEBSOCKETS` の経路が動いている） |
| 4 | テンプレート `coderserver-with-ai` で新しいワークスペースを作る（試験後に削除） | ビルドが成功する |
| 5 | ワークスペースの中で、プライベートリポジトリを `git clone` | 成功する |
| 6 | VS Code（Remote SSH または Coder 拡張）から接続 | 接続できる。必要なら拡張と手元の `coder` CLI を更新する |

---

## 6. 手順 4: 後処理

1. 動いているワークスペース（開発用、hermes など）を順に再起動し、エージェントを v2.40.0 にする。
2. 文書の版の記載を `v2.39.1` から `v2.40.0` に直す。
   - [coder-public_handoff.md](coder-public_handoff.md)（版の固定、構成図の説明）
   - [reference/host/05-docker.md](../reference/host/05-docker.md)（Coder の版固定）
   - [coder構築手順書.md](coder構築手順書.md) の §15.4「版の更新」に本書へのリンクを足す
3. `compose.override.yaml` と文書の変更をコミットする（コミットの前に `ops/render-secrets.sh check`）。
4. 問題なく 1 週間ほど運用できたら、`compose.override.yaml.bak.<ts>` を削除する。DB のバックアップ `/docker/backup/coder/coder-<ts>.sql.gz` は次の版の更新まで残す。

---

## 7. 切り戻し

v2.40.0 は起動時に DB をマイグレーションする。**マイグレーションが成功した後は、イメージを v2.39.1 に戻すだけでは起動しない**。手順 1 のバックアップを復元する。バックアップ以降の変更（作成したワークスペース、ビルドの記録など）は失われる。

マイグレーションが失敗して「transaction rolled back, no changes saved」と出た場合は、DB は v2.39.1 のスキーマのまま残っているので、B（DB の復元）は不要で A だけでよい（`schema_migrations` の版が手順 1 で記録した値で、`dirty` が `f` であることを確かめる）。

```sh
cd /docker/coder

# A) 版を戻す
cp -p compose.override.yaml.bak.<ts> compose.override.yaml
grep -n 'image:' compose.override.yaml      # v2.39.1 であること

# B) DB を復元する（マイグレーションが成功していた場合、または dirty が t の場合）
docker compose stop coder
docker exec coder-database-1 psql -U username -d postgres -c "DROP DATABASE coder WITH (FORCE)"
docker exec coder-database-1 psql -U username -d postgres -c "CREATE DATABASE coder OWNER username"
gunzip -c /docker/backup/coder/coder-<ts>.sql.gz | docker exec -i coder-database-1 psql -U username -d coder -v ON_ERROR_STOP=1 -q
docker exec coder-database-1 psql -U username -d coder -Atc "select version, dirty from schema_migrations"   # 手順 1 の値に戻ること

# C) v2.39.1 で起動し、§5 の 1)〜3) で確認する
docker compose up -d coder
```

- 切り戻し後、v2.40.0 で再起動したワークスペースは、次の再起動でエージェントが v2.39.1 に戻る。

---

## 8. 次の版の更新

ESR の 2.40 は 2027-12 までサポートされるが、ESR のパッチ（v2.40.x の長期のもの）は有償の顧客向け。パッチが出たら同じ手順で上げる（同じマイナー版の中ならマイグレーションは少ない）。次のマイナー版（2.41 以降）に上げるときは、そのリリースノートの Breaking changes を §1 と同じように確かめる。
