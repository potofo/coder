# Hermes Agent アップデート手順書（Coder のワークスペース、v1.0.6 → v1.1.1）ドライラン検証結果

- **検証日**：2026-12-26（05:50 から、JST）
- **対象**：[hermes-agent_v1.0.6-v1.1.1アップデート手順書.md](hermes-agent_v1.0.6-v1.1.1アップデート手順書.md)（§1 から §8）
- **方法**：**動いているワークスペース `potofo/hermes`（コンテナ `coder-potofo-hermes`）と、そのデータのボリュームは変えていない。**
  - **手順 1**：書かれたとおりに実行した。書き込む先だけ変えた。3) の控えはボリュームではなくコンテナの `/tmp` に、4) の tar は作業用の一時フォルダ（700）に書いた。
  - **手順 2（Restart）の代わり**：4) の tar を新しい Docker のボリュームに戻し、そのボリュームで v1.1.1 のコンテナを起動した。
    - コンテナには、テンプレートが入れるファイル（`90-coder-webapp`、`91-coder-ms365`、`ms365-login`、`dashboard-proxy`）を、動いているコンテナからそのまま写して入れた。
    - 環境変数は本番と同じもの（Webapp の中継、ダッシュボードの OIDC）を渡した。Coder のエージェントは入れていない。
    - **ネットワークは無し（`--network none`）** にした。写しの中のログイン情報（ChatGPT、Google、Microsoft 365 など）が使われたり、更新されたりしないようにするため。
  - **手順 3**：コマンドの部分を、試験のコンテナに対して実行した。外に出る確認（`hermes mcp test`、Google、会話）は、ネットワークが無いので行っていない。
  - **切り戻し（§7）**：同じボリュームに移行の前の `config.yaml` を戻し、v1.0.6 で起動した。
  - **後片付け**：試験のコンテナとボリューム、一時フォルダ（tar、設定の写し、OIDC の値を書いた一時ファイル）、コンテナの `/tmp` の控えを消した。
- **結論**：**手順はおおむね書かれたとおりに動く。** 次のことを確かめた。
  - v1.1.1 は、今のデータのまま起動する。設定は 59 から 61 に移行する。
  - テンプレートが入れるファイルは、v1.1.1 でもどれも動く。
  - Webapp は OIDC のサインインに転送する。
  - 会話の記録（`state.db`）は、スキーマ 35 のまま、壊れていない。
  - 移行の前の `config.yaml` を戻せば、v1.0.6 で起動する（切り戻せる）。
  - 4) の tar からボリュームを戻せる。

  直すべき点が 1 つ（#1、ボリュームのパス）、手順書に足すとよい点が 3 つ（#2 から #4）ある。
- **反映状況（2026-12-26）**：#1 から #4 を [手順書](hermes-agent_v1.0.6-v1.1.1アップデート手順書.md) に反映した。
  - #1：手順 1 の 4) と §7 の 4 で、ボリュームのパスを `docker volume inspect` の `Mountpoint` で取るようにした。
  - #2：手順 1 の 3) で、控えの `state.db` の `schema_version`（35）と `integrity_check`（`ok`）を出すようにした。
  - #3：手順 1 の 4) に、tar の終了コード 1 と表示が想定どおりであること、かかる時間を書いた。
  - #4：手順 3 に、起動の直後の `503`（`gateway_not_ready`）、Webapp の準備の確認（6b）、問題ではないログの行を書いた。§5.2 の 1 に「1 分ほど待ってから」を足した。
  - 冒頭の参照に本書を足した。

---

## 1. 指摘事項

| # | 重要度 | 箇所 | 内容 | 直し方 |
|---|---|---|---|---|
| 1 | 🟠 動かない | 手順 1 の 4)、§7 の 4 | **ボリュームのパス `/var/lib/docker/volumes/…` が、このホストには無い。** Docker のデータの場所（`DockerRootDir`）は `/mnt/services/docker-data` で、ボリュームは `/mnt/services/docker-data/volumes/<名前>/_data` にある。書かれたままでは tar が失敗する | パスを決め打ちにせず、`M=$(docker volume inspect $V --format '{{.Mountpoint}}')` で取って使う |
| 2 | 🟡 確かめ方 | 手順 1 の 3) | 控えの `state.db` の確認に使った `pragma user_version` は `0` を返す。Hermes はスキーマの版を `schema_version` という表に持っている（`35`） | `select version from schema_version`（35）と `pragma integrity_check`（`ok`）を出す形にする |
| 3 | 🟡 補足 | 手順 1 の 4) | 動いているまま取るので、tar は終了コード `1` で終わる（「読み込んだファイルが変更されています」と、ソケット 2 つを無視した旨）。圧縮後 3.0 GB、約 3 分。戻すのは約 30 秒 | 終了コード 1 とこれらの表示は想定どおり、と書く。かかった時間も書く |
| 4 | 🟡 補足 | 手順 3 | 起動の直後の 30〜60 秒は、Webapp が `503`（`{"error":"gateway_not_ready","state":"starting"}`）を返す。v1.0.6 でも同じ。起動のログには、問題ではない警告が出る（次の表） | 画面の確認は 1 分ほど待ってから行う、と書く。問題ではないログの行を書いておく |

問題ではないログの行（v1.0.6 の本番、または v1.0.6 での試験でも出たもの）:

| ログ | 判断 |
|---|---|
| `WARNING hermes_cli.web_server: Dashboard sign-in through self-hosted can admit more than one account. ...` | 本番の v1.0.6 でも出ている。Entra のアプリは割り当て必須で、サインインできるのは運用者だけ |
| `WARNING gateway.lifecycle_ledger: Previous gateway life ... exited UNCLEANLY ...` | 前のコンテナが止められたことの記録。試験では、動いているままの写しから起動したために出た |
| `[stage2] Warning: default plugins not settled; continuing` | v1.0.6 での試験でも出た。ネットワークが無いためと見られる。本番の Restart の後にも出るなら、§5.1 の 6) で記録する |

---

## 2. 確認して問題なかったこと

### 2.1 手順 1：事前の確認とバックアップ

| 確認 | 結果 |
|---|---|
| 1) 現況 | `Hermes Agent v1.0.6`、イメージは `sha256:31757ca2…`、`_config_version: 59`（手順書の期待どおり） |
| 2) タグ | `latest` と `v1.1.1` はどちらも `sha256:ddd4943c…`（H1 のとおり、Restart で v1.1.1 になる） |
| 3) 控え | `config.yaml`（640）、`auth.json`（600）、`state.db` の SQLite のバックアップが取れた（フォルダは 700） |
| 4) tar | 取れた（#1 のとおり、パスを直して実行した。#3） |
| 5) 今の動作 | ms365 は `Connected`、ツール 203。Google は `AUTHENTICATED` |

### 2.2 v1.1.1 での起動（ボリュームの写し、ネットワーク無し）

| 確認 | 結果 |
|---|---|
| 版 | `Hermes Agent v1.1.1 (2026.9.24) · upstream 4f198968` |
| 設定の移行 | `[config-migrate] Migrating config schema 59 -> 61`。`_config_version: 61`。移行の前の写しが `/opt/data/backups/config/config.yaml.pre-docker-migrate.<日時>` にできた |
| テンプレートの初期化 | `90-coder-webapp` と `91-coder-ms365` は、どちらも `exited 0`。`webapp.enabled`、`host`、`port 9119`、`public_url` が設定された |
| サービス | `gateway run` と `dashboard-proxy.py`（hermes ユーザー）が動いている |
| MCP | `hermes mcp list` に `ms365`（`npx -y @softeria/ms-365-m…`、enabled）。接続は、ネットワークが無いので失敗する（想定どおり） |
| Webapp | ゲートウェイの準備ができた後、`127.0.0.1:9119/` は `302` で `/auth/login?provider=self-hosted` へ（OIDC のサインイン）。中継 `127.0.0.1:9120/@potofo/hermes.main/apps/dashboard/` も `302` |
| 中継の転送先 | `next=` に接頭辞が 2 回入るが、本番の v1.0.6 でもまったく同じ転送になる（v1.1.1 で変わったものではない） |
| 会話の記録 | `state.db` のスキーマ `35`、`integrity_check` は `ok`、セッション 21 件 |

試験の最初の起動では、OIDC の環境変数を渡していなかった。そのため、Webapp は `Refusing to bind dashboard to 127.0.0.1 — webapp.public_url is set ... but no auth providers are registered` で止まった。`webapp.public_url` を設定したら認証が必須になる、という v1.0.6 からの仕組みどおりの動きで、本番は OIDC の環境変数をテンプレートが渡すので当たらない。OIDC の環境変数を渡して起動し直した結果が、上の表。

### 2.3 切り戻し（§7）

| 確認 | 結果 |
|---|---|
| 移行の前の `config.yaml` を戻す | `_config_version: 59` に戻った |
| v1.0.6 で起動 | `Hermes Agent v1.0.6`。`_config_version` は 59 のまま。テンプレートの初期化は 2 つとも `exited 0` |
| Webapp | 準備ができた後、`302` で `/auth/login?provider=self-hosted` へ |
| 会話の記録 | `state.db` のスキーマ `35`、`ok`、セッション 21 件（v1.1.1 で起動した後のまま読める） |
| tar からの戻し（§7 の 4） | 4) の tar を空のボリュームに展開できた（約 30 秒、5.4 GB）。所有者は hermes、`config.yaml` 640、`auth.json` 600 のまま |

### 2.4 手順書の全体

| 確認 | 結果 |
|---|---|
| コードブロックの構文 | すべて `bash -n` を通る（作成のときに確かめた） |
| リンク | 先がある（[README.md](README.md)、[main.tf](../../../templates-backup/hermes-agent/main.tf)） |
| §1 の判断 | 作成のときの比べ方（テンプレートが前提にしているもの、設定の移行）を、実際の起動で確かめた |

---

## 3. 実施のときにしか確かめられないこと

| 項目 | 理由 |
|---|---|
| ms365、Google、ChatGPT のサインインが v1.1.1 でも使えること | 外に出る必要がある。試験はネットワーク無しで行った |
| Entra ID のサインインを最後まで通すこと（§5.2 の 1） | ブラウザと運用者のサインインが要る |
| LINE などのボット、Coder のエージェント | 試験には入れていない |
| 実際の停止時間 | 試験では、ゲートウェイの準備ができるまで 30〜60 秒かかった。イメージの取得は済んでいる（v1.1.1 は取得済み） |

---

## 4. 実施前に手順書へ反映すること（まとめ）

1. **#1**：手順 1 の 4) と §7 の 4 のボリュームのパスを、`docker volume inspect` の `Mountpoint` で取る形にする。
2. **#2**：手順 1 の 3) の `state.db` の確認を、`schema_version` の表と `integrity_check` にする。
3. **#3**：手順 1 の 4) に、tar の終了コード 1 と表示が想定どおりであること、かかる時間を書く。
4. **#4**：手順 3 に、起動の直後の `503`（`gateway_not_ready`）と、問題ではないログの行を書く。
