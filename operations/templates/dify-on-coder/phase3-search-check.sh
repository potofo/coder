#!/usr/bin/env bash
# Phase 3 check: Japanese search on a Dify knowledge base, and the Elasticsearch index behind it.
# Run inside the workspace as the coder user:
#   docker exec -i -u coder -e DOCKER_HOST=unix:///run/dind/docker.sock <workspace container> \
#     bash -s [knowledge name] < operations/templates/dify-on-coder/phase3-search-check.sh
# Signs in with the SSO admin (~/dify-sso/secret/admin.json) or ~/dify-p1-admin.txt.
# Prints no passwords or tokens.
set -uo pipefail
NAME=${1:-p3-ja}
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

# ---- sign in
if [ -f "$HOME/dify-sso/secret/admin.json" ]; then
  EMAIL=$(jq -r .email "$HOME/dify-sso/secret/admin.json"); PWB=$(jq -r .password "$HOME/dify-sso/secret/admin.json" | tr -d '\n' | base64 -w0)
elif [ -f "$HOME/dify-p1-admin.txt" ]; then
  EMAIL=$(sed -n 's/^email=//p' "$HOME/dify-p1-admin.txt"); PWB=$(sed -n 's/^password=//p' "$HOME/dify-p1-admin.txt" | tr -d '\n' | base64 -w0)
else
  echo "no admin credentials found" >&2; exit 1
fi
jq -n --arg e "$EMAIL" --arg p "$PWB" '{email:$e,password:$p,remember_me:false}' \
  | curl -sS -c "$CJ" -H 'Content-Type: application/json' --data-binary @- "$B/console/api/login" | jq -c '{login: .result}'
unset PWB

echo "== vector store"
sed -n 's/^VECTOR_STORE=//p' "$HOME/dify/.env" | grep . || echo "weaviate (not set)"

echo "== knowledge \"$NAME\""
DS=$(api GET '/datasets?page=1&limit=100' | jq -r --arg n "$NAME" '.data[] | select(.name==$n) | .id' | head -1)
if [ -z "$DS" ]; then echo "not found"; exit 0; fi
api GET "/datasets/$DS" | jq -c '{indexing_technique, embedding_model_provider, embedding_model, document_count, word_count}'
api GET "/datasets/$DS/documents" | jq -c '[.data[] | {name, indexing_status}]'

echo "== Elasticsearch index"
if sed -n 's/^VECTOR_STORE=//p' "$HOME/dify/.env" | grep -q '^elasticsearch'; then
  IDX=$(echo "$DS" | tr '-' '_')
  ( cd "$HOME/dify" && ES_PW=$(sed -n 's/^ELASTICSEARCH_PASSWORD=//p' .env) \
    && docker compose -p dify exec -T -e ES_PW="$ES_PW" elasticsearch sh -c '
      curl -s -u "elastic:$ES_PW" "http://localhost:9200/_cat/indices?h=index,docs.count" | grep -i "'"$IDX"'"
      I=$(curl -s -u "elastic:$ES_PW" "http://localhost:9200/_cat/indices?h=index" | grep -i "'"$IDX"'" | head -1)
      [ -n "$I" ] && curl -s -u "elastic:$ES_PW" "http://localhost:9200/$I/_mapping" \
        | grep -o "\"analyzer\":\"[a-z_]*\"" | sort | uniq -c' </dev/null )
# </dev/null: "docker compose exec" reads stdin, which is the rest of this script when run with "bash -s".
else
  echo "(not Elasticsearch)"
fi

echo "== full-text search (hits per query; the analyzer decides these)"
# "hit": the text has the word in another form (走った, 住んで, full-width ＡＩ) or as is.
# "none": the text does not have the word, but shares characters with it (東京都, 走った).
#         A character-by-character analyzer finds these; kuromoji must not.
printf '%-8s %-8s %-6s %s\n' query expect hits result
fail=0
for qe in 走る:hit 住む:hit AI:hit 東京:hit 公園:hit 会議:hit 京都:none 走行:none; do
  q=${qe%%:*}; e=${qe#*:}
  n=$(api POST "/datasets/$DS/hit-testing" "$(jq -n --arg q "$q" '{query:$q, retrieval_model:{search_method:"full_text_search", reranking_enable:false, top_k:3, score_threshold_enabled:false}}')" | jq -r 'if type == "object" and has("records") then (.records | length) else "error" end' 2>/dev/null)
  if { [ "$e" = hit ] && [ "${n:-0}" -ge 1 ] 2>/dev/null; } || { [ "$e" = none ] && [ "${n:-x}" = 0 ]; }; then r=ok; else r=NG; fail=1; fi
  printf '%-8s %-8s %-6s %s\n' "$q" "$e" "${n:-error}" "$r"
done
echo "full-text result: $([ $fail = 0 ] && echo PASS || echo FAIL)"

echo "== semantic search (hits for words in the text; the embedding model decides these)"
for q in 走る 東京 AI; do
  n=$(api POST "/datasets/$DS/hit-testing" "$(jq -n --arg q "$q" '{query:$q, retrieval_model:{search_method:"semantic_search", reranking_enable:false, top_k:3, score_threshold_enabled:false}}')" | jq -r 'if type == "object" and has("records") then (.records | length) else "error" end' 2>/dev/null)
  printf '%-8s %s\n' "$q" "${n:-error}"
done
