#!/usr/bin/env bash
# Phase 1 step 7 (7-1 to 7-5) through Dify's console API, for when the operator cannot open
# Dify in a browser. Run inside the workspace as the coder user:
#   docker exec -i -u coder coder-potofo-dify-p1 bash -s < operations/templates/dify-on-coder/phase1-api-check.sh
# Safe to rerun: the first run creates the admin, the app and the knowledge base; later runs
# reuse them, so a rerun after stop/start or update checks that the data survived.
# The admin password is kept only in ~/dify-p1-admin.txt (600) and is never printed.
set -uo pipefail
B=http://127.0.0.1:8080
J=$(mktemp -d)
trap 'rm -rf "$J"' EXIT
CJ=$J/cookies
csrf() { awk '$6=="csrf_token"{print $7}' "$CJ" | tail -1; }
api() { # method path [json]
  if [ -n "${3:-}" ]; then
    curl -sS -b "$CJ" -c "$CJ" -X "$1" -H 'Content-Type: application/json' -H "X-CSRF-Token: $(csrf)" "$B/console/api$2" -d "$3"
  else
    curl -sS -b "$CJ" -c "$CJ" -X "$1" -H "X-CSRF-Token: $(csrf)" "$B/console/api$2"
  fi
}
say() { printf '\n== %s\n' "$*"; }

# ---- 7-1 setup (first run only) and sign in
say "7-1 setup and sign-in"
PWF=$HOME/dify-p1-admin.txt
if [ ! -f "$PWF" ]; then
  # .invalid and other reserved domains are rejected by Dify's email validation (422).
  (umask 077; printf 'email=dify-p1@example.com\npassword=%s\n' "P1-$(openssl rand -hex 12)" > "$PWF")
fi
EMAIL=$(sed -n 's/^email=//p' "$PWF")
PW=$(sed -n 's/^password=//p' "$PWF")
if [ "$(curl -sS "$B/console/api/setup" | jq -r .step)" = not_started ]; then
  curl -sS -H 'Content-Type: application/json' "$B/console/api/setup" \
    -d "$(jq -n --arg e "$EMAIL" --arg p "$PW" '{email:$e,name:"p1-admin",password:$p,language:"ja-JP"}')" | jq -c .
fi
echo "setup: $(curl -sS "$B/console/api/setup" | jq -r .step)"
# The console sends the password Base64-encoded.
curl -sS -c "$CJ" -H 'Content-Type: application/json' "$B/console/api/login" \
  -d "$(jq -n --arg e "$EMAIL" --arg p "$(printf %s "$PW" | base64 -w0)" '{email:$e,password:$p,remember_me:true}')" | jq -c '{login: .result}'
api GET /account/profile | jq -c '{email}'

# ---- 7-2 workflow with a code node (sandbox)
say "7-2 code node"
APP=$(api GET '/apps?page=1&limit=100' | jq -r '.data[] | select(.name=="p1-code") | .id' | head -1)
if [ -z "$APP" ]; then
  APP=$(api POST /apps '{"name":"p1-code","mode":"workflow"}' | jq -r .id)
  CODE=$'def main() -> dict:\n    return {"result": str(1 + 1)}'
  GRAPH=$(jq -n --arg code "$CODE" '{
    nodes: [
      {id:"start", type:"custom", position:{x:0,y:0}, data:{type:"start", title:"Start", variables:[]}},
      {id:"code1", type:"custom", position:{x:300,y:0}, data:{type:"code", title:"Code", variables:[], code_language:"python3", code:$code, outputs:{result:{type:"string", children:null}}}},
      {id:"end", type:"custom", position:{x:600,y:0}, data:{type:"end", title:"End", outputs:[{variable:"result", value_selector:["code1","result"]}]}}
    ],
    edges: [
      {id:"e1", source:"start", target:"code1", sourceHandle:"source", targetHandle:"target", type:"custom", data:{sourceType:"start", targetType:"code"}},
      {id:"e2", source:"code1", target:"end", sourceHandle:"source", targetHandle:"target", type:"custom", data:{sourceType:"code", targetType:"end"}}
    ],
    viewport:{x:0,y:0,zoom:1}}')
  api POST "/apps/$APP/workflows/draft" "$(jq -n --argjson g "$GRAPH" '{graph:$g, features:{}, conversation_variables:[]}')" | jq -c '{draft: .result}'
fi
echo "app p1-code: $APP"
api POST "/apps/$APP/workflows/draft/nodes/code1/run" '{"inputs":{}}' | jq -c '{status, outputs, error}'   # pass: succeeded, result "2"

# ---- 7-3 knowledge base, economy indexing, retrieval test
say "7-3 knowledge"
DS=$(api GET '/datasets?page=1&limit=100' | jq -r '.data[] | select(.name=="p1-knowledge") | .id' | head -1)
if [ -z "$DS" ]; then
  printf 'Coder workspace dify-p1 verification document.\nThe secret word for the retrieval test is aubergine.\n' > "$J/p1-doc.txt"
  FID=$(curl -sS -b "$CJ" -c "$CJ" -H "X-CSRF-Token: $(csrf)" -F "file=@$J/p1-doc.txt;type=text/plain" -F source=datasets "$B/console/api/files/upload" | jq -r .id)
  DS=$(api POST /datasets '{"name":"p1-knowledge","indexing_technique":"economy"}' | jq -r .id)
  api POST "/datasets/$DS/documents" "$(jq -n --arg f "$FID" '{
    indexing_technique:"economy", doc_form:"text_model", doc_language:"English",
    process_rule:{mode:"automatic"},
    data_source:{info_list:{data_source_type:"upload_file", file_info_list:{file_ids:[$f]}}}}')" >/dev/null
fi
echo "knowledge p1-knowledge: $DS"
for _ in $(seq 1 30); do
  ST=$(api GET "/datasets/$DS/documents" | jq -r '[.data[].indexing_status] | unique | join(",")')
  case "$ST" in completed | *error*) break ;; esac
  sleep 2
done
echo "indexing_status: $ST"   # pass: completed
# Economy indexing matches only the keywords extracted per chunk (10 each), so query words
# that appear among the chunk's keywords ("secret word"), not any word in the text.
api POST "/datasets/$DS/hit-testing" '{"query":"secret word"}' | jq -c '{hits: (.records | length)}'   # pass: 1 or more

# ---- 7-4 plugin from the marketplace (plugin_daemon, outbound access)
say "7-4 plugin"
if ! api GET '/workspaces/current/plugin/list?page=1&page_size=100' | jq -e '.plugins[]? | select(.plugin_id=="langgenius/openai_api_compatible")' >/dev/null; then
  PID=$(curl -sS --max-time 20 https://marketplace.dify.ai/api/v1/plugins/langgenius/openai_api_compatible | jq -r .data.plugin.latest_package_identifier)
  echo "installing $PID"
  TASK=$(api POST /workspaces/current/plugin/install/marketplace "$(jq -n --arg p "$PID" '{plugin_unique_identifiers:[$p]}')" | jq -r '.task_id // empty')
  for _ in $(seq 1 60); do
    [ -n "$TASK" ] || break
    TS=$(api GET "/workspaces/current/plugin/tasks/$TASK" | jq -r .task.status)
    case "$TS" in success | failed) break ;; esac
    sleep 3
  done
  echo "install task: ${TS:-none}"
fi
api GET '/workspaces/current/plugin/list?page=1&page_size=100' | jq -c '{plugins: [.plugins[]? | {plugin_id, version}]}'   # pass: openai_api_compatible listed

# ---- 7-5 publish and open the web app
say "7-5 web app"
api POST "/apps/$APP/workflows/publish" '{}' | jq -c '{publish: .result}'
SITE=$(api GET "/apps/$APP" | jq -r '.site.access_token // .site.code')
echo "enable_site: $(api GET "/apps/$APP" | jq -r .enable_site)"
curl -sS -o /dev/null -w 'web app page: %{http_code}\n' "$B/workflow/$SITE"   # pass: 200
curl -sS -H "X-App-Code: $SITE" "$B/api/passport" | jq -c '{passport: (.access_token != null)}'   # pass: true
