"""Hermes ダッシュボード前段の小さなリバースプロキシ（コンテナ内 127.0.0.1 専用）。

Coder のパス方式アプリ（/@owner/ws.agent/apps/<slug>/）はパスの prefix を剥がして転送するが、
X-Forwarded-Prefix を付けない。Hermes ダッシュボードは X-Forwarded-Prefix からしか
サブパスを知れない（無いと /assets/... を参照して画面が真っ白になる）ため、ここで付与する。

Host ヘッダーはそのまま通す（Hermes 側は dashboard.public_url のホストとして検証し、
OIDC 認証を必須にする）。認証・Host 検証そのものには手を加えない。

OIDC コールバックの共通化:
  IdP に登録するリダイレクト URI をワークスペースごとに増やさないため、Hermes の public_url は
  共通の https://<coder>/hermes-oidc にしている。ログイン開始（/auth/login）の応答に
  「どのワークスペースへ戻すか」を短命クッキーで載せ、フロントの nginx が
  /hermes-oidc/auth/callback をそのワークスペースの /auth/callback へ 302 で振り分ける。

環境変数:
  PROXY_LISTEN          例 127.0.0.1:9120
  PROXY_UPSTREAM        例 http://127.0.0.1:9119
  PROXY_PREFIX          例 /@potofo/hermes.main/apps/dashboard
  PROXY_OIDC_ROUTE_PATH 例 /hermes-oidc（空なら戻り先クッキーを付けない）
"""

import asyncio
import os
import re

import aiohttp
from aiohttp import web

LISTEN_HOST, LISTEN_PORT = os.environ.get("PROXY_LISTEN", "127.0.0.1:9120").rsplit(":", 1)
UPSTREAM = os.environ.get("PROXY_UPSTREAM", "http://127.0.0.1:9119").rstrip("/")
PREFIX = "/" + os.environ.get("PROXY_PREFIX", "").strip("/")
if PREFIX == "/":
    PREFIX = ""
OIDC_ROUTE_PATH = os.environ.get("PROXY_OIDC_ROUTE_PATH", "").rstrip("/")
OIDC_RETURN_COOKIE = "hermes_oidc_return"
OIDC_RETURN_MAX_AGE = 600  # ログイン画面での操作時間ぶん

# Hermes は X-Forwarded-Prefix 下で index.html と CSS の /assets/ は書き換えるが、
# JS 内の Vite プリロード関数 `function(e){return`/`+e}`（base="/" 固定）は書き換えない。
# そのため遅延ロードされるページ（Chat 等）の依存 JS/CSS が prefix なしの /assets/... を取りに行き
# 404 → 画面が真っ白になる。実行時の window.__HERMES_BASE_PATH__（Hermes が index.html で注入）を
# 前置する形に置き換える。
VITE_PRELOAD_BASE = re.compile(rb"function\(([A-Za-z_$])\)\{return`/`\+\1\}")
VITE_PRELOAD_FIX = rb"function(\1){return(window.__HERMES_BASE_PATH__||``)+`/`+\1}"

# 中継で付け替えるべきホップバイホップヘッダー
HOP = {
    "connection", "keep-alive", "proxy-authenticate", "proxy-authorization",
    "te", "trailer", "trailers", "transfer-encoding", "upgrade", "content-length",
}
WS_HANDSHAKE = {"sec-websocket-key", "sec-websocket-version", "sec-websocket-extensions",
                "sec-websocket-protocol", "sec-websocket-accept"}


def upstream_headers(req: web.Request, *, websocket: bool = False) -> dict:
    headers = {}
    for k, v in req.headers.items():
        lk = k.lower()
        if lk in HOP or lk == "x-forwarded-prefix" or (websocket and lk in WS_HANDSHAKE):
            continue
        headers[k] = v
    headers["X-Forwarded-Prefix"] = PREFIX
    return headers


async def proxy_websocket(req: web.Request, session: aiohttp.ClientSession) -> web.StreamResponse:
    protocols = [p.strip() for p in req.headers.get("Sec-WebSocket-Protocol", "").split(",") if p.strip()]
    try:
        upstream = await session.ws_connect(
            UPSTREAM + req.rel_url.raw_path_qs, headers=upstream_headers(req, websocket=True),
            protocols=protocols, autoping=False, max_msg_size=0)
    except aiohttp.WSServerHandshakeError as exc:
        return web.Response(status=exc.status or 502, text="upstream websocket handshake failed")

    client = web.WebSocketResponse(protocols=[upstream.protocol] if upstream.protocol else (),
                                   autoping=False, max_msg_size=0)
    await client.prepare(req)

    async def pump(src, dst):
        async for msg in src:
            if msg.type == aiohttp.WSMsgType.TEXT:
                await dst.send_str(msg.data)
            elif msg.type == aiohttp.WSMsgType.BINARY:
                await dst.send_bytes(msg.data)
            elif msg.type == aiohttp.WSMsgType.PING:
                await dst.ping(msg.data)
            elif msg.type == aiohttp.WSMsgType.PONG:
                await dst.pong(msg.data)
            else:
                break

    tasks = [asyncio.create_task(pump(client, upstream)), asyncio.create_task(pump(upstream, client))]
    await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
    for t in tasks:
        t.cancel()
    await upstream.close()
    await client.close()
    return client


async def handle(req: web.Request) -> web.StreamResponse:
    session: aiohttp.ClientSession = req.app["session"]
    if req.headers.get("Upgrade", "").lower() == "websocket":
        return await proxy_websocket(req, session)

    rewrite_js = bool(PREFIX) and req.method == "GET" and req.path.startswith("/assets/") and req.path.endswith(".js")
    headers = upstream_headers(req)
    if rewrite_js:
        # 書き換えるので非圧縮で受け取る
        headers = {k: v for k, v in headers.items() if k.lower() != "accept-encoding"}

    try:
        async with session.request(
            req.method, UPSTREAM + req.rel_url.raw_path_qs, headers=headers,
            data=req.content if req.body_exists else None, allow_redirects=False,
        ) as up:
            if rewrite_js and up.status == 200 and "content-encoding" not in up.headers:
                body = VITE_PRELOAD_BASE.sub(VITE_PRELOAD_FIX, await up.read())
                resp = web.Response(status=200, body=body)
                for k, v in up.headers.items():
                    if k.lower() not in HOP and k.lower() not in ("etag", "last-modified"):
                        resp.headers.add(k, v)
                return resp

            resp = web.StreamResponse(status=up.status, reason=up.reason)
            for k, v in up.headers.items():  # Set-Cookie など複数値もそのまま
                if k.lower() not in HOP:
                    resp.headers.add(k, v)
            # ブラウザのログイン（/auth/login）と Hermes Desktop のログイン（/auth/native/authorize）
            if (OIDC_ROUTE_PATH and PREFIX and req.path.startswith(("/auth/login", "/auth/native/authorize"))
                    and up.status in (302, 303, 307)):
                resp.headers.add("Set-Cookie", (
                    f"{OIDC_RETURN_COOKIE}={PREFIX}; Path={OIDC_ROUTE_PATH}; Max-Age={OIDC_RETURN_MAX_AGE}; "
                    "Secure; HttpOnly; SameSite=Lax"))
            await resp.prepare(req)
            async for chunk in up.content.iter_any():  # SSE 等のストリームもそのまま流す
                await resp.write(chunk)
            await resp.write_eof()
            return resp
    except aiohttp.ClientConnectionError:
        return web.Response(status=502, text="Hermes dashboard is not ready yet")


async def on_startup(app: web.Application) -> None:
    app["session"] = aiohttp.ClientSession(
        auto_decompress=False,                 # 圧縮されたまま中継
        cookie_jar=aiohttp.DummyCookieJar(),   # プロキシ側でクッキーを保持しない
        timeout=aiohttp.ClientTimeout(total=None, sock_connect=10),
    )


async def on_cleanup(app: web.Application) -> None:
    await app["session"].close()


def main() -> None:
    app = web.Application()
    app.on_startup.append(on_startup)
    app.on_cleanup.append(on_cleanup)
    app.router.add_route("*", "/{tail:.*}", handle)
    web.run_app(app, host=LISTEN_HOST, port=int(LISTEN_PORT), access_log=None, print=None)


if __name__ == "__main__":
    main()
