#!/usr/bin/env bash
# Testa a conversa entre pc1 e pc2: ping, página web e SSH.
# Uso: scripts/testar.sh [project_id]   (sem argumento: usa o projeto lab-2-sistemas)
set -euo pipefail
cd "$(dirname "$0")/.."
source secrets/lab.env
API=scripts/api.sh
P=${1:-$($API GET /projects | python3 -c 'import sys,json;print([p["project_id"] for p in json.load(sys.stdin) if p["name"]=="lab-2-sistemas"][0])')}
porta() { $API GET /projects/$P/nodes | python3 -c "import sys,json;print([n['console'] for n in json.load(sys.stdin) if n['name']=='$1'][0])"; }
C1=$(porta pc1); C2=$(porta pc2)
limpa() { sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' | grep -v "$LAB_PASS"; }
con() { python3 -I scripts/console.py "$@" | limpa; }

echo "== pc2: login e servidor web na porta 8080"
con "$C2" "" lab "@wait=3" "$LAB_PASS" "export TERM=dumb" \
  "mkdir -p ~/site && echo 'Ola pc1, aqui e o pc2 falando pelo GNS3' > ~/site/index.html" \
  "pgrep -f 'http.server 8080' >/dev/null || (cd ~/site && nohup python3 -m http.server 8080 >/tmp/http.log 2>&1 &)" \
  "@wait=2" "ss -ltn | grep 8080" | tail -2

echo "== pc1: ping, web e SSH até o pc2"
con "$C1" "" lab "@wait=3" "$LAB_PASS" "export TERM=dumb" \
  "ip -br addr show enp2s0" "ping -c 3 pc2 | tail -2" "curl -s http://pc2:8080/" \
  "ssh -o StrictHostKeyChecking=accept-new lab@pc2" "@wait=3" "$LAB_PASS" \
  "echo conectado em \$(hostname) vindo de \${SSH_CLIENT%% *}" "exit" "logout" \
  | grep -E "enp2s0|packets|rtt|Ola|conectado em|denied|unreachable"
