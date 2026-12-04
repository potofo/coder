#!/usr/bin/env bash
# Wires the single sign-on module into a Dify Compose project in a Coder workspace.
# The module files live in $SSO_DIR (default ~/dify-sso), Dify in $DIFY_DIR (default ~/dify).
#
#   install.sh configure   Before "docker compose up": add the module to COMPOSE_FILE and
#                          write the owner identity (DIFY_SSO_UPN) and the claim it came from
#                          (DIFY_SSO_UPN_SOURCE, for checks from outside the agent) into Dify's .env.
#   install.sh bootstrap   After Dify is up: create the owner's Dify admin on first start and
#                          check that the module can sign in. Never prints the password.
#   install.sh disable     Remove the module from Dify's .env (run "docker compose up -d
#                          --remove-orphans" afterwards).
#
# Requires DIFY_SSO_UPN (and optionally DIFY_SSO_NAME) in the environment. Safe to rerun.
set -euo pipefail

SSO_DIR=${SSO_DIR:-$HOME/dify-sso}
DIFY_DIR=${DIFY_DIR:-$HOME/dify}
DIFY_URL=${DIFY_URL:-http://127.0.0.1:8080}
SECRET=$SSO_DIR/secret/admin.json
ENVF=$DIFY_DIR/.env

set_env() { # key value: replace or append a line in Dify's .env
  local k=$1 v=$2
  if grep -q "^$k=" "$ENVF"; then
    sed -i "s|^$k=.*|$k=$v|" "$ENVF"
  else
    printf '%s=%s\n' "$k" "$v" >> "$ENVF"
  fi
}

upn() { printf %s "${DIFY_SSO_UPN:?DIFY_SSO_UPN is not set}" | tr '[:upper:]' '[:lower:]'; }

# The secret folder must exist before "docker compose up": otherwise the workspace's dockerd
# creates it for the sso container's bind mount, owned by root, and the admin file cannot be written.
secret_dir() {
  mkdir -p "$SSO_DIR/secret"
  if [ "$(stat -c %u "$SSO_DIR/secret")" != "$(id -u)" ]; then
    sudo -n chown "$(id -u):$(id -g)" "$SSO_DIR/secret"
  fi
  chmod 700 "$SSO_DIR/secret"
}

configure() {
  local u
  u=$(upn)
  case "$u" in *@*) ;; *) echo "dify-sso: DIFY_SSO_UPN is not an email-style name" >&2; exit 1 ;; esac
  secret_dir
  set_env COMPOSE_FILE "docker-compose.yaml:docker-compose.override.yaml:$SSO_DIR/compose.sso.yaml"
  set_env DIFY_SSO_UPN "$u"
  set_env DIFY_SSO_UPN_SOURCE "${DIFY_SSO_UPN_SOURCE:-unknown}"
  echo "dify-sso: configured"
}

disable() {
  sed -i -e '/^COMPOSE_FILE=/d' -e '/^DIFY_SSO_UPN=/d' -e '/^DIFY_SSO_UPN_SOURCE=/d' "$ENVF"
  echo "dify-sso: disabled"
}

bootstrap() {
  local u name step email code
  u=$(upn)
  name=${DIFY_SSO_NAME:-$u}
  name=${name:0:30} # Dify limits the account name to 30 characters
  secret_dir
  if [ ! -f "$SECRET" ]; then
    (umask 077; jq -n --arg e "$u" --arg p "S-$(openssl rand -hex 16)" '{email:$e,password:$p}' > "$SECRET")
  fi
  email=$(jq -r .email "$SECRET")

  step=$(curl -fsS "$DIFY_URL/console/api/setup" | jq -r .step)
  if [ "$step" = not_started ]; then
    jq -n --arg e "$email" --arg n "$name" --slurpfile s "$SECRET" '{email:$e,name:$n,password:$s[0].password,language:"ja-JP"}' \
      | curl -fsS -o /dev/null -H 'Content-Type: application/json' --data-binary @- "$DIFY_URL/console/api/setup"
    echo "dify-sso: created the Dify admin for the workspace owner"
  fi

  if [ "$email" != "$u" ]; then
    echo "dify-sso: WARNING: the stored account is not the workspace owner's identity; single sign-on is disabled" >&2
    return 0
  fi
  code=$(jq -n --arg e "$email" --slurpfile s "$SECRET" '{email:$e,password:($s[0].password|@base64),remember_me:false}' \
    | curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' --data-binary @- "$DIFY_URL/console/api/login")
  if [ "$code" = 200 ]; then
    echo "dify-sso: ready (the module can sign in as the workspace owner)"
  else
    echo "dify-sso: WARNING: sign-in as the workspace owner failed (HTTP $code). If this Dify was set up before single sign-on, its admin is a different account; single sign-on stays disabled" >&2
  fi
  code=$(curl -s -o /dev/null -w '%{http_code}' "$DIFY_URL/sso/healthz")
  echo "dify-sso: helper health HTTP $code"
}

case "${1:-}" in
  configure) configure ;;
  bootstrap) bootstrap ;;
  disable) disable ;;
  *) echo "usage: $0 configure|bootstrap|disable" >&2; exit 2 ;;
esac
