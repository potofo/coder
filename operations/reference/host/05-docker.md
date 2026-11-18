# 05. Docker ワークロード

調査日: 2026-11-15

## 1. エンジン

| 項目 | 値 |
|---|---|
| Docker Engine | **29.8.0** |
| containerd | v2.3.5 |
| Docker Compose | v5.5.1 |
| データルート | **`/mnt/services/docker-data`**（NVMe 1TB。`/etc/docker/daemon.json` で指定） |
| ストレージドライバ | overlayfs |
| cgroup | systemd / v2 |
| ログ | json-file、10 MB × 3 世代 |
| コンテナ | 41（稼働 37・停止 4） |
| イメージ | 56 個・58.9 GB（うち 12.9 GB は未使用） |
| ボリューム | 17 個・3.3 GB |
| ビルドキャッシュ | 23.3 GB（うち **16.7 GB は削除可能**） |

各スタックの設定とデータは **`/docker/<スタック>/`**（= `/mnt/services/docker/`、NVMe）にあります。

## 2. スタック一覧

| スタック（Compose プロジェクト名） | 場所 | 状態 | 公開ホスト（→ [aws/05](../aws/05-lightsail-frontstack.md)） |
|---|---|---|---|
| Dify（`docker`） | `/docker/dify/docker/` | 稼働 16・停止 1（初期化用。正常） | `dify.<公開ドメイン>` → `:80` |
| LibreChat（`librechat`） | `/docker/LibreChat/` | 稼働 6 | `librechat.<公開ドメイン>` → `:3080` |
| n8n（`n8n`） | `/docker/n8n/` | 稼働 1 | `n8n.<公開ドメイン>` → `:5678` |
| YOURLS（`yourls`） | `/docker/yourls/` | 稼働 2 | `s.<公開ドメイン>` → `:8081` |
| voxshelf（`voxshelf`） | `/docker/voxshelf/` | 稼働 3 | `books.<公開ドメイン>` → `:8082` |
| Hermes（`hermes-agent`） | `/docker/hermes-agent/` | 稼働 2 | `hermes.<公開ドメイン>` → `:9119`。LINE の Webhook は ngrok 経由 |
| Coder（`coder`） | `/docker/coder/` | 稼働 2 ＋ ワークスペース 1 | `coder.<公開ドメイン>` → `:7080`（2026-11-15 公開。7080 は `<WireGuard通信IP(Lightsail)>` からだけ） |
| MCP Gateway（`mcp-gateway-compose`） | `/docker/mcp-gateway-compose/` | 稼働 3 | なし（Hermes が `172.17.0.1:8080` で利用） |
| `kiro-claude-code-server` | `/docker/t3code/data/projects/kiro-claude-code-server/` | **停止**（2026-11-13 から） | なし |
| `voicevox` | `/docker/t3code/data/projects/voicevox-aca-wslc/` | **停止**（2026-11-12 から） | なし |

`/docker/` にはほかに `jma-mcp-server`・`plantuml-mcp-server`（MCP Gateway 用のイメージ）、`t3code`、`backup` があります。

## 3. コンテナ詳細

「版」はコンテナの中で確かめた実際のバージョンです。タグが `latest` や digest だけのものは特に注意してください。

### 3.1 Dify（プロジェクト `docker`）

| コンテナ | イメージ | 版 | 公開 |
|---|---|---|---|
| `docker-api-1` / `docker-worker-1` / `docker-worker_beat-1` / `docker-api_websocket-1` | `langgenius/dify-api:1.16.1` | **Dify 1.16.1** | — |
| `docker-web-1` | `langgenius/dify-web:1.16.1` | 1.16.1 | — |
| `docker-plugin_daemon-1` | `langgenius/dify-plugin-daemon:0.6.3-local` | 0.6.3 | `127.0.0.1:5003` |
| `docker-agent_backend-1` / `docker-local_sandbox-1` | `langgenius/dify-agent-*:1.16.1` | 1.16.1 | — |
| `docker-sandbox-1` | `langgenius/dify-sandbox:0.2.15` | 0.2.15 | — |
| `docker-nginx-1` | `nginx:latest`（digest 固定） | nginx 1.31.2 | **`0.0.0.0:80`** |
| `docker-db_postgres-1` | `postgres`（digest） | PostgreSQL 15.18 | — |
| `docker-redis-1` | `redis`（digest） | Redis 6.2.22 | — |
| `docker-ssrf_proxy-1` / `docker-agent_ssrf_proxy-1` | `ubuntu/squid`（digest） | — | — |
| `elasticsearch` | `elasticsearch:8.14.3` | 8.14.3（メモリ上限 2 GiB） | `127.0.0.1:9200` |
| `kibana` | `kibana:8.14.3` | 8.14.3 | `127.0.0.1:5601` |
| `docker-init_permissions-1` | `busybox` | — | 起動時だけ動く（停止は正常） |

モデルプロバイダは OpenRouter（`openrouter/auto`、埋め込み `openai/text-embedding-3-large`、リランク `cohere/rerank-4-pro`）。Azure OpenAI は使っていません。

### 3.2 LibreChat

| コンテナ | イメージ | 版 | 公開 |
|---|---|---|---|
| `LibreChat` | `librechat:v0.8.7` | **v0.8.7** | **`0.0.0.0:3080`** |
| `admin-panel` | `librechat-admin-panel`（digest） | — | **`0.0.0.0:3000`**（外部公開なし。LAN からは到達可。認証の有無は未確認） |
| `chat-mongodb` | `mongo:8.0.20` | 8.0.20 | — |
| `chat-meilisearch` | `getmeili/meilisearch:v1.35.1` | v1.35.1 | — |
| `vectordb` | `pgvector/pgvector:0.8.0-pg15-trixie` | 0.8.0 / PG15 | — |
| `rag_api` | `librechat-rag-api-dev-lite`（digest） | — | — |

### 3.3 n8n / YOURLS / voxshelf

| コンテナ | イメージ | 版 | 公開 |
|---|---|---|---|
| `n8n-n8n-1` | `n8nio/n8n`（digest） | **n8n 2.4.8** | **`0.0.0.0:5678`** |
| `yourls` | `yourls:latest` | **YOURLS 1.10.4** | **`0.0.0.0:8081`** |
| `yourls-db-1` | `mysql:8.0` | MySQL 8.0.46 | — |
| `voxshelf-frontend-1` | `ghcr.io/potofo/voxshelf-frontend:latest` | 自作 | **`0.0.0.0:8082`**（IPv4 のみ、LAN と WG に限定） |
| `voxshelf-api-1` | `ghcr.io/potofo/voxshelf-api:latest` | 自作 | `127.0.0.1:8000` |
| `voxshelf-worker-1` | `ghcr.io/potofo/voxshelf-worker:latest` | 自作 | — |

n8n の資格情報は Gmail・LINE・MCP・OpenRouter・SerpAPI の 5 件です（Microsoft 系の連携はありません）。

### 3.4 Hermes

| コンテナ | イメージ | 版 | 公開 |
|---|---|---|---|
| `hermes` | `nousresearch/hermes-agent:v0.22.5`（digest 固定） | **v0.22.5**（上限: メモリ 4 GiB・CPU 2） | `0.0.0.0:9119`（IPv4 のみ、`<WireGuard通信IP(Lightsail)>` に限定）、`127.0.0.1:8642`（API） |
| `hermes-ngrok` | `ngrok/ngrok:latest` | — | なし。**ngrok の固定ドメインから `hermes:8646`（LINE の Webhook）へ転送**（メモリ上限 128 MiB） |

- **ngrok は CloudFront を通らない、2 本目の公開経路です。** 転送先は LINE の Webhook（8646 番）だけで、ダッシュボードは含みません。
- 利用者は `LINE_ALLOWED_USERS` で制限されています。ngrok の認証トークンは `.env` にあります（値は記載しない）。
- MCP は MCP Gateway（`http://172.17.0.1:8080/mcp`）を Bearer トークン付きで使います。

### 3.5 Coder

| コンテナ | イメージ | 版 | 公開 |
|---|---|---|---|
| `coder-coder-1` | `ghcr.io/coder/coder:v2.39.1`（固定） | **Coder v2.39.1** | `0.0.0.0:7080`（IPv4 だけ。`DOCKER-USER` の `CODER` チェーンで `<WireGuard通信IP(Lightsail)>` からだけ許可） |
| `coder-database-1` | `postgres:17` | PostgreSQL 17 | — |
| `coder-potofo-development` | `codercom/example-base:ubuntu` | ワークスペース（`potofo` = `<管理者メール(Microsoftアカウント)>`） | — |

- 2026-11-15 に `https://coder.<公開ドメイン>` で公開した（[Coder 構築の実行結果](../../coder/coder構築手順書_実行結果.md)）。ログインは Entra（`potofo-coder`）だけで、パスワード・GitHub ログインは無効。
- 開発用トンネル（`*.try.coder.app`）と 7443 番の試験用 nginx（`coder-nginx-1`）は撤去した。
- 旧ユーザー `<管理者ユーザー名>`（パスワード）のワークスペース `<管理者ユーザー名>/development` は停止して残してある（ホームは `potofo/development` に複製済み）。
- ファイアウォールは `/docker/coder/ops/firewall.sh`（`coder-firewall.service`）。

### 3.6 MCP Gateway

| コンテナ | イメージ | 版 | 公開 |
|---|---|---|---|
| `mcp-gateway-compose-mcp-gateway-1` | `nginx:alpine` | — | `127.0.0.1:8080`、`172.17.0.1:8080` |
| `mcp-gateway-compose-mcp-gateway-core-1` | `docker/mcp-gateway:latest` | — | — |
| `mcp-mysql` | `mysql:8` | MySQL 8.4.10 | `127.0.0.1:3306` |

### 3.7 停止中

| コンテナ | 停止 | 備考 |
|---|---|---|
| `kiro-claude-code-server-ide-1` | 2026-11-13 ごろ（終了コード 0） | T3 Code のプロジェクト内の試作 |
| `voicevox-app-1` / `voicevox-tls-1` | 2026-11-12 ごろ（終了コード 0） | 同上。`voicevox-tls-proxy:dev` はタグなしのイメージ |
| `docker-init_permissions-1` | 2 か月前 | Dify の初期化用。止まっているのが正常 |

最初の 3 つは `service-watch` を常に NG にしています（→ 04 §4（非公開））。

## 4. リソース使用量（2026-11-15 05 時頃、`docker stats`）

| コンテナ | CPU | メモリ |
|---|---|---|
| `elasticsearch` | 0.8 % | **1.63 GiB / 上限 2 GiB** |
| `docker-sandbox-1` | 0 % | 1.05 GiB |
| `coder-<管理者ユーザー名>-development` | 7.9 % | 1.03 GiB |
| `hermes` | 2.2 % | 869 MiB / 上限 4 GiB |
| `docker-worker-1` | 5.2 % | 754 MiB |
| `docker-plugin_daemon-1` | 0.8 % | 723 MiB |
| `kibana` | 1.6 % | 603 MiB |
| `n8n-n8n-1` | 0.2 % | 482 MiB |
| `docker-api-1` | 0 % | 437 MiB |
| `voxshelf-api-1` | 0.2 % | 428 MiB |
| そのほか 27 個 | | 合計 約 2.2 GiB |

コンテナ全体で約 10 GiB です。ホスト全体の状況は README §3（非公開） にあります。

## 5. 再調査コマンド

```bash
docker compose ls -a
docker ps -a --format '{{.Label "com.docker.compose.project"}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
docker system df
docker stats --no-stream
# イメージ ID しか出ないときにタグを調べる
docker image inspect -f '{{join .RepoTags ","}}' $(docker inspect -f '{{.Image}}' <コンテナ名>)
```
