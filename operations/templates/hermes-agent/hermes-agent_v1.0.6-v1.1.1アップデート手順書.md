# Hermes Agent アップデート手順書（Coder のワークスペース、v1.0.6 → v1.1.1）

Coder のテンプレート `hermes-agent` で動かしているワークスペース `potofo/hermes` の Hermes Agent を、v1.0.6 から最新の安定版 v1.1.1 に上げる手順。

| 項目 | 内容 |
|---|---|
| 対象 | ワークスペース `potofo/hermes`（コンテナ `coder-potofo-hermes`）だけ。<自宅サーバー> の Hermes（`hermes.<公開ドメイン>`、`/docker/hermes-agent/`）は対象外で、別の手順書（`/docker/hermes-agent/operations/`）で扱う |
| 版 | `nousresearch/hermes-agent:v1.0.6`（`sha256:31757ca2…`）→ `nousresearch/hermes-agent:v1.1.1`（`sha256:ddd4943c…`、2026-12-24 公開。`latest` と `stable` もこの版） |
| テンプレートの変更 | **なし。** パラメーター「Hermes Agent のイメージタグ」は `latest` のままで、ワークスペースを **Restart** すると、テンプレートが `latest` の今のダイジェストを読み直して v1.1.1 のイメージで作り直す（2026-12-18 の v1.0.2 → v1.0.6 と同じ方法） |
| 自動で変わるもの | 起動のときに設定の移行が走り、`config.yaml` の `_config_version` が 59 から 61 になる（§1.2） |
| 停止時間 | 1 分ほど（コンテナの作り直しと Hermes の起動） |
| 戻し方 | イメージタグを `v1.0.6` にして、移行の前の `config.yaml` を戻す（§7）。会話の記録（`state.db`）のスキーマは変わらない |
| 作業する人 | 事前の確認、バックアップ、確認は Claude（ホストの root）。**Restart は運用者**（作業用ユーザー `claude-operator` には、ほかの人のワークスペースを止める権限が無い。2026-12-18 に確かめた） |

参照した資料:

- [v1.1.1 のリリースノート](https://github.com/NousResearch/hermes-agent/releases/tag/v1.1.1)（パッチ。Hermes Mobile のサインインの修正と、v1.1.0 の後の 45 件の PR）
- [v1.1.0 のリリースノート](https://github.com/NousResearch/hermes-agent/releases/tag/v1.1.0)（大きな版。「Upgrade notes」に既定の変更と対応が要る項目がある）
- [テンプレートの現状](README.md)、[マスタの main.tf](../../../templates-backup/hermes-agent/main.tf)
- 本書のドライランの [検証結果](hermes-agent_v1.0.6-v1.1.1アップデート手順書_検証結果.md)（2026-12-26。指摘は本書に反映済み）

---

## 1. 変更点とこの環境への影響（2026-12-26 に確かめた）

v1.1.1 のイメージを取得し、動いているワークスペースには触れずに、ネットワークを切った使い捨てのコンテナで v1.0.6 と比べた。

### 1.1 テンプレートが前提にしているもの

テンプレートは、イメージの中のパスと関数を使う（`/etc/cont-init.d/90-coder-webapp`、`91-coder-ms365`、`ms365-login`、s6 のサービス `coder-agent` と `dashboard-proxy`）。どれも v1.1.1 で変わっていない。

| 確認 | v1.0.6 | v1.1.1 |
|---|---|---|
| `ENTRYPOINT`、`CMD`、ユーザー | `entrypoint-dispatch.sh`、なし（テンプレートが `gateway run`）、root | 同じ |
| `/opt/hermes/bin/hermes`、`/opt/hermes/.venv/bin/python`、`/command/s6-setuidgid`、`/command/with-contenv`、`/etc/cont-init.d` | ある | ある |
| s6 のサービス（イメージの分） | `dashboard`、`main-hermes`、`profile-gateways`、`user`、`user2` | 同じ |
| `hermes` ユーザー | uid 10000 | 同じ |
| `hermes_cli.mcp_config._save_mcp_server(name, server_config)`（ms365 の登録に使う） | ある | 同じ形で、ある |
| 設定 `webapp.port`、`webapp.public_url`（Webapp の待ち受けとサインイン） | ある | ある（`webapp.isolate_listener` が増えた。既定 `False`） |
| ダッシュボードの OIDC の環境変数（`HERMES_DASHBOARD_OIDC_ISSUER`、`_CLIENT_ID`、`_CLIENT_SECRET`、`_SCOPES`） | 読む | 同じ名前で読む |
| Node と npx（ms365 の MCP サーバーを `npx` で動かす） | Node v26.12.1、npx 12.2.2 | Node v26.15.1（JSON のメモリの不具合の修正）、npx 12.2.2 |
| Google Workspace のスキルのスクリプト | `/opt/hermes/optional-skills/…/google-workspace/scripts/setup.py` | 同じ場所 |

### 1.2 設定と会話の記録

| 確認 | 結果 |
|---|---|
| 設定のバージョン | 59 → **61**。今の `config.yaml` の写しに v1.1.1 の移行スクリプト（`scripts/docker_config_migrate.py`。起動のときに `stage2-hook.sh` が実行する）をかけると、`Migrating config schema 59 -> 61` で、変わったのは `_config_version` の 1 行だけだった。移行の前の写しは、スクリプトが `/opt/data/backups/config/config.yaml.pre-docker-migrate.<日時>` に取る |
| 会話の記録（`state.db`）のスキーマ | 35 のまま |

### 1.3 v1.1.0 の「Upgrade notes」とこの環境

v1.0.6 から上げると、v1.1.0 の変更もまとめて入る。今の `config.yaml` に書いていない項目は、新しい既定に従う。

| 変更 | 今の設定 | この環境への影響 |
|---|---|---|
| **次の入力の候補（`display.prompt_suggestions`）が既定で有効**。候補ごとにモデルへの要求が 1 回増える | 書いていない（既定に従う） | 主の LLM は ChatGPT のサブスクリプション（`openai-codex`）なので料金は増えないが、利用の上限に近づきやすい。止めるかどうかを H2 で決める |
| **Hermes が定期の作業を提案する（`cron.proactive`）** | 書いていない | 提案が出るだけ。止めるなら `cron.proactive: false`（H2） |
| 言語サーバー（LSP）が既定で無効 | 書いていない | 影響なし。使っていない |
| プラグインが自動で更新される | 書いていない | 影響は小さい。困ったときに設定する |
| Goals は 250 ターンまで（`goals.max_turns`） | 書いていない | Goals は使っていない |
| 音声の文字起こしは、キーがあるだけでは有料の API を使わない | `stt.enabled: true`、`stt.provider` は書いていない | 影響は小さい。文字起こしの方法が変わったら `stt.provider` を設定する |
| Google Workspace は新しく入れるときは任意のスキル | このワークスペースは `/opt/data/skills/productivity/google-workspace` に入っている | 影響なし。手順 3 で Google が使えることを確かめる |
| Hermes のターミナルのコマンドから、Hermes、プラグイン、MCP のヘッダーの秘密の値が見えなくなった | MCP の `ms365` は、環境変数を `mcp_servers` の設定で渡している（ターミナルではない） | 影響なし。手順 3 で ms365 が使えることを確かめる |
| `hermes dashboard` が一度だけ使えるリンクで開く。ホストを書き換える前段の後ろでは `dashboard.public_url` を設定する | Webapp（gateway が配信する画面）を `webapp.public_url` で使っている。`hermes dashboard` のサービスは動かしていない（`HERMES_DASHBOARD` が無い） | 影響なしの見込み。手順 3 で「Hermes Webapp」のボタンとサインインを確かめる |
| Docker のターミナルが、ホームのフォルダを作業場所として重ねない | ターミナルのバックエンドに Docker を使っていない | 影響なし |
| skills.sh と ClawHub がスキルの入手先から外れた。取り消されたスキルは読み込まれない | — | 起動のときに警告が出たら確かめる |
| Node の修正を取り込むため、更新の後に再起動する | コンテナを作り直すので満たす | 影響なし |
| Hermes Mobile のサインインの修正（v1.1.1） | 使っていない | 影響なし |

### 1.4 その他

- Restart すると、Coder のエージェントも Coder の今の版（v2.39.7）になる（今は v2.39.6）。
- Restart のときに `latest` を読み直すので、実施の日に v1.1.1 より新しい版が出ていれば、その版になる。v1.1.1 に固定したいときは、Restart の前にパラメーターを `v1.1.1` にする（H1）。

---

## 2. 実施前に決めること

| # | 決めること | 推奨 |
|---|---|---|
| H1 | イメージタグ | `latest` のまま（テンプレートの考え方どおり、再起動で最新になる）。実施の日の `latest` が v1.1.1 でないとき（手順 1 の 2) で分かる）は、`v1.1.1` に固定するか、その版の変更を §1 に足して確かめる |
| H2 | 新しい既定の扱い | `display.prompt_suggestions` と `cron.proactive` は、まず既定（有効）のまま使い、困ったら `false` にする。最初から止めるなら、手順 3 の後に `hermes config set` で設定する |
| H3 | 実施日時 | Hermes を使っていない時間。LINE などのボットが 1 分ほど応答しない |
| H4 | 全体のバックアップ | 推奨。データのボリュームは約 5.4 GB（共有の作業フォルダ `/opt/data/workspace` はホストのフォルダなので含まない） |

---

## 3. 手順 1: 事前の確認とバックアップ（Claude、ホストの root）

```sh
cd /docker/coder
ts=$(date +%Y%m%d-%H%M%S); echo $ts      # 以後の手順でも同じ ts を使う
C=coder-potofo-hermes

# 1) 現況（記録用）
docker exec $C sh -c 'hermes --version | head -1'                  # Hermes Agent v1.0.6 …
docker inspect $C --format '{{.Image}}'                            # sha256:31757ca2…
docker exec $C sh -c "grep -m1 '^_config_version' /opt/data/config.yaml"   # _config_version: 59

# 2) latest が v1.1.1 を指していること（H1）
for t in latest v1.1.1; do
  curl -s "https://hub.docker.com/v2/repositories/nousresearch/hermes-agent/tags/$t" | jq -r '"\(.name) \(.digest)"'
done                                                               # 2 行のダイジェストが同じ（sha256:ddd4943c…）

# 3) 設定、ログイン情報、会話の記録の控え（ボリュームの中。hermes の 700）
docker exec -u hermes $C sh -c "mkdir -p -m 700 /opt/data/backups/upgrade-$ts \
  && cp -p /opt/data/config.yaml /opt/data/auth.json /opt/data/backups/upgrade-$ts/"
docker exec -u hermes $C /opt/hermes/.venv/bin/python -c "
import sqlite3
s = sqlite3.connect('/opt/data/state.db'); d = sqlite3.connect('/opt/data/backups/upgrade-$ts/state.db')
s.backup(d); d.close(); d = sqlite3.connect('/opt/data/backups/upgrade-$ts/state.db')
print('schema', d.execute('select version from schema_version').fetchone(), d.execute('pragma integrity_check').fetchone())"
#   schema (35,) ('ok',)
docker exec $C ls -la /opt/data/backups/upgrade-$ts

# 4) ボリューム全体のバックアップ（H4。ホストの /docker/backup に。数分かかる）
V=$(docker inspect $C --format '{{range .Mounts}}{{if eq .Destination "/opt/data"}}{{.Name}}{{end}}{{end}}'); echo $V
M=$(docker volume inspect $V --format '{{.Mountpoint}}'); echo $M   # このホストは /mnt/services/docker-data/volumes/<名前>/_data
mkdir -p -m 700 /docker/backup/coder-hermes
tar -C "$M" -czf /docker/backup/coder-hermes/hermes-data-$ts.tar.gz .; echo "tar exit=$?"   # 0 か 1（下の注意）
chmod 600 /docker/backup/coder-hermes/hermes-data-$ts.tar.gz
ls -la /docker/backup/coder-hermes/hermes-data-$ts.tar.gz

# 5) 今の動作（後で比べるため）
docker exec -u hermes -e HOME=/opt/data $C sh -c 'cd /opt/data; hermes mcp test ms365 2>&1 | grep -E "Connected|Tools"'
docker exec -u hermes -e HOME=/opt/data $C sh -c \
  'python3 /opt/hermes/optional-skills/productivity/google-workspace/scripts/setup.py --check | tail -1'
```

- 4) は動いているまま取るので、`state.db` などは書きかけの状態で入ることがある。会話の記録の整った写しは 3) の `state.db` を使う。
- 4) の tar は、終了コード `1` で終わり、「ソケットは無視します」（`gateway.sock` など 2 つ）と「読み込んだファイルが変更されています」が出る。動いているまま取るための想定どおりの表示で、2 以上でなければよい。ドライランでは圧縮後 3.0 GB、約 3 分。戻すのは約 30 秒（[検証結果](hermes-agent_v1.0.6-v1.1.1アップデート手順書_検証結果.md) の #3）。
- Docker のデータの場所はホストによって違うので、ボリュームのパスは決め打ちにせず `docker volume inspect` で取る（検証結果の #1）。
- 4) の中には、ログイン情報（`auth.json`、`google_token.json`、`ms365-mcp/` など）が入る。ファイルは 600 で、フォルダは 700。

---

## 4. 手順 2: ワークスペースを作り直す（運用者）

1. （H1 で固定するときだけ）Coder の画面で、ワークスペース `hermes` の設定（Workspace settings → Parameters）の「Hermes Agent のイメージタグ」を `v1.1.1` にする。
2. ワークスペース `hermes` の **Restart** を押す（Update ではない。テンプレートの版は変えない）。
3. ビルドのログで、イメージの取得とコンテナの作り直しが終わり、エージェントが Connected になるのを待つ（1 分ほど）。
4. 終わったら Claude に伝える。

---

## 5. 手順 3: 動作を確認する

### 5.1 コマンド（Claude）

Restart の直後の 30〜60 秒は、ゲートウェイの準備ができておらず、Webapp が `503`（`{"error":"gateway_not_ready","state":"starting"}`）を返す（v1.0.6 でも同じ）。1 分ほど待ってから確かめる。準備ができると、`127.0.0.1:9119/` は `302` で `/auth/login?provider=self-hosted` へ転送する。

```sh
cd /docker/coder
C=coder-potofo-hermes

# 1) 版とイメージ
docker exec $C sh -c 'hermes --version | head -1'                  # Hermes Agent v1.1.1 …
docker inspect $C --format '{{.Image}} {{.State.Status}} {{.State.StartedAt}}'   # sha256:ddd4943c… running

# 2) 設定の移行
docker exec $C sh -c "grep -m1 '^_config_version' /opt/data/config.yaml"   # _config_version: 61
docker exec $C sh -c 'ls -t /opt/data/backups/config/ | head -3'           # config.yaml.pre-docker-migrate.<今日>
docker exec $C sh -c "grep -nE '^ *(port|public_url):' /opt/data/config.yaml | head -4"  # webapp.port 9119、public_url（OIDC）が残る

# 3) テンプレートが入れるもの
docker exec $C ls -la /etc/cont-init.d/90-coder-webapp /etc/cont-init.d/91-coder-ms365 /usr/local/bin/ms365-login
docker exec $C sh -c 'ps -eo user,args | grep -E "[g]ateway run|[d]ashboard-proxy|[c]oder-agent|[s]6-supervise (coder-agent|dashboard-proxy)" | cut -c1-120'

# 4) MCP（ms365）と Google
docker exec -u hermes -e HOME=/opt/data $C sh -c 'cd /opt/data; hermes mcp test ms365 2>&1 | grep -E "Connected|Tools"'   # Connected、Tools discovered: 203 前後
docker exec -u hermes -e HOME=/opt/data $C sh -c \
  'python3 /opt/hermes/optional-skills/productivity/google-workspace/scripts/setup.py --check | tail -1'          # AUTHENTICATED
docker exec -u hermes -e HOME=/opt/data $C sh -c 'hermes auth status openai-codex'                                # logged in

# 5) 既定のサービスの使い分け（2026-12-13 に決めた。メールは M365、予定表は Google）
docker exec -u hermes -e HOME=/opt/data $C sh -c 'cd /opt/data; timeout 300 hermes -z \
  "受信トレイの最新のメールの件数を、使ったツール名と一緒に1行で答えて。件名や差出人は書かないで。" | tail -2'
docker exec -u hermes -e HOME=/opt/data $C sh -c 'cd /opt/data; timeout 300 hermes -z \
  "今日から7日間の予定の件数を、使ったサービス名と一緒に1行で答えて。予定の中身は書かないで。" | tail -2'

# 6) 起動のログの警告とエラー
docker logs --since 10m $C 2>&1 | grep -iE 'error|warn|fail|revoked|deprecat' | cut -c1-200 | head -30
#   次の行は問題ではない（検証結果の #4）
#   - Dashboard sign-in through self-hosted can admit more than one account（v1.0.6 でも出ている）
#   - gateway.lifecycle_ledger: Previous gateway life ... exited UNCLEANLY（前のコンテナを止めた記録）
#   - [stage2] Warning: default plugins not settled（ドライランで両方の版に出た。出たら記録する）

# 6b) Webapp の準備（ゲートウェイの準備ができた後）
docker exec $C sh -c 'curl -s -o /dev/null -w "%{http_code} %{redirect_url}\n" http://127.0.0.1:9119/'   # 302 …/auth/login?provider=self-hosted

# 7) Coder のエージェント
O=$(cat secrets/coder-operator-token.txt)
docker exec -e CODER_URL=http://localhost:7080 -e CODER_SESSION_TOKEN="$O" coder-coder-1 coder list --all -o json \
  | jq -r '.[] | select(.name=="hermes") | .latest_build.resources[].agents[]? | "\(.status) \(.version)"'   # connected v2.39.7+…
```

### 5.2 画面（運用者）

| # | 確認 | 期待 |
|---|---|---|
| 1 | ワークスペース `hermes` の「Hermes Webapp」ボタン（Restart から 1 分ほど待ってから。早いと `gateway_not_ready` が出る） | Webapp が開く。Entra ID のサインインの後に会話の一覧が見える（`webapp.public_url` と OIDC が v1.1.1 でも動く） |
| 2 | Webapp で短い会話をする | 応答が返る（主の LLM の ChatGPT のサブスクリプション） |
| 3 | 「code-server」と「tmux」のボタン、Web ターミナル | 開ける。ターミナルで `hermes --version` が v1.1.1 |
| 4 | LINE など、使っているボットに話しかける | 応答が返る |
| 5 | 次の入力の候補が出るか（H2） | 出る（既定のまま）。止めるなら `hermes config set display.prompt_suggestions false` |

---

## 6. 手順 4: 後処理

1. H2 で止めると決めた項目を設定する（Hermes の端末で、hermes ユーザーとして）。
   ```sh
   hermes config set display.prompt_suggestions false
   hermes config set cron.proactive false
   ```
2. [テンプレートの現状](README.md) の稼働状態（ワークスペースの Hermes の版）を v1.1.1 に直す。テンプレートの版は変えない。
3. 実行結果を `hermes-agent_v1.0.6-v1.1.1アップデート手順書_実行結果.md` にまとめ、コミットする（コミットの前に `ops/render-secrets.sh check`）。
4. 問題なく 1 週間ほど使えたら、ボリュームの中の `/opt/data/backups/upgrade-<ts>/` と、ホストの `/docker/backup/coder-hermes/hermes-data-<ts>.tar.gz` を消す。

---

## 7. 切り戻し

会話の記録のスキーマは変わらないので、イメージを戻し、移行の前の `config.yaml` を戻せば元に戻る。

1. （Claude）移行の前の `config.yaml` を戻す。Hermes が書き戻さないよう、次の Restart の直前に行う。
   ```sh
   C=coder-potofo-hermes
   docker exec -u hermes $C sh -c 'cp -p /opt/data/config.yaml /opt/data/backups/config.yaml.v1.1.1-$(date +%Y%m%d-%H%M%S)'
   docker exec -u hermes $C cp -p /opt/data/backups/upgrade-<ts>/config.yaml /opt/data/config.yaml
   docker exec $C sh -c "grep -m1 '^_config_version' /opt/data/config.yaml"   # _config_version: 59
   ```
2. （運用者）ワークスペースの設定で、「Hermes Agent のイメージタグ」を `v1.0.6` にして、Restart する。
3. （Claude）§5.1 の 1)、3)、4) で確かめる（版は v1.0.6、`_config_version` は 59）。
4. 会話の記録やログイン情報が壊れていたときだけ、手順 1 の 3) の控え（`state.db`、`auth.json`）を、ワークスペースを止めてから戻す。全体を戻すときは、ワークスペースを止めて、4) の tar をボリュームに展開する（運用者がワークスペースを Stop した後に、Claude がホストで行う）。
   ```sh
   V=coder-<ワークスペースの ID>-hermes-data
   M=$(docker volume inspect $V --format '{{.Mountpoint}}')
   tar -C "$M" -xzf /docker/backup/coder-hermes/hermes-data-<ts>.tar.gz
   ```
   バックアップの後の会話や設定の変更は失われる。

---

## 8. 次の版の更新

- テンプレートを変えない限り、同じ手順（控えを取ってから Restart）で上げる。§1 の 1.1 の表（テンプレートが前提にしているもの）は毎回確かめる。
- <自宅サーバー> の Hermes は、独自のイメージ（`hermes-agent-screen:local`）を作って動かしているので、手順が違う（`/docker/hermes-agent/operations/` の手順書）。
