#!/usr/bin/env bash
# Uso: scripts/api.sh METODO /caminho [json]
# Faz login no GNS3 (usuário admin) e chama a API v3.
set -euo pipefail
cd "$(dirname "$0")/.."
source secrets/lab.env
TOKEN=$(curl -sf -X POST http://127.0.0.1:3080/v3/access/users/login \
  -d "username=$GNS3_USER&password=$GNS3_PASS" | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])')
curl -s -X "$1" "http://127.0.0.1:3080/v3$2" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' ${3:+-d "$3"}
echo
