#!/bin/bash
# coder: 公開ポート 7080 を Lightsail（WireGuard <WireGuard通信IP>）からだけ受け付ける
# Docker の公開ポートは ufw を通らないため DOCKER-USER に入れる（hermes の HERMES チェーンと同じ型）
# 使い方: firewall.sh（適用） / firewall.sh --remove（解除） / firewall.sh --install-service（起動時に適用する systemd ユニットを登録）
# 手順書: operations/coder/coder構築手順書.md
# 値は secrets/firewall.env から読む（Git の対象外。見本は secrets.example/firewall.env）。
# 読めないときは、今のルールに触れる前にエラーで止まる（7080 番を開けたままにしない）。
set -eu
CH=CODER
SERVICE=coder-firewall.service
SCRIPT="$(readlink -f "$0")"
ENV_FILE="$(dirname "$SCRIPT")/../secrets/firewall.env"
[ -r "$ENV_FILE" ] || { echo "読めません: $ENV_FILE" >&2; exit 1; }
# shellcheck disable=SC1090
. "$ENV_FILE"
PORT="${CODER_FW_PORT:?CODER_FW_PORT を secrets/firewall.env に設定する}"
ALLOW="${CODER_FW_ALLOW:?CODER_FW_ALLOW を secrets/firewall.env に設定する}"

remove() {
  while iptables -D DOCKER-USER -j "$CH" 2>/dev/null; do :; done
  iptables -F "$CH" 2>/dev/null || true
  iptables -X "$CH" 2>/dev/null || true
}

apply() {
  remove
  iptables -N "$CH"
  iptables -A "$CH" -i docker0 -j RETURN          # コンテナ間の通信は対象外（ワークスペースは docker0）
  iptables -A "$CH" -i br+ -j RETURN
  iptables -A "$CH" -s "$ALLOW" -p tcp -m conntrack --ctorigdstport "$PORT" --ctdir ORIGINAL -j RETURN
  iptables -A "$CH" -p tcp -m conntrack --ctorigdstport "$PORT" --ctdir ORIGINAL -j DROP
  iptables -A "$CH" -j RETURN
  iptables -I DOCKER-USER -j "$CH"
  iptables -S "$CH"
}

install_service() {
  cat > "/etc/systemd/system/${SERVICE}" <<UNIT
[Unit]
Description=coder: restrict published port ${PORT} to Lightsail (WireGuard)
After=docker.service
PartOf=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/bash ${SCRIPT}
ExecStop=/bin/bash ${SCRIPT} --remove

[Install]
WantedBy=docker.service
UNIT
  systemctl daemon-reload
  systemctl enable --now "${SERVICE}"
  systemctl --no-pager status "${SERVICE}" | head -5
}

case "${1:-}" in
  "") apply ;;
  --remove) remove ;;
  --install-service) install_service ;;
  *) echo "不明なオプション: $1" >&2; exit 1 ;;
esac
