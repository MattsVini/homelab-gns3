#!/usr/bin/env bash
# Liga, desliga ou mostra o servidor GNS3 deste laboratório (perfil "homelab", porta 3080).
# Uso: scripts/servidor.sh iniciar|parar|status
set -euo pipefail
cd "$(dirname "$0")/.."
PID=logs/gns3server.pid
case "${1:-status}" in
  iniciar)
    curl -sf http://127.0.0.1:3080/v3/version >/dev/null && { echo "já está rodando"; exit 0; }
    gns3server --config ./gns3_server.conf --profile homelab --local \
      --logfile logs/gns3server.log --pid "$PID" --daemon
    for _ in $(seq 20); do curl -sf http://127.0.0.1:3080/v3/version && echo && exit 0; sleep 1; done
    echo "não subiu; veja logs/gns3server.log"; exit 1 ;;
  parar)
    [ -f "$PID" ] && kill "$(cat "$PID")" && echo "parado" || echo "não estava rodando" ;;
  status)
    curl -sf http://127.0.0.1:3080/v3/version && echo || echo "parado" ;;
  *) echo "uso: $0 iniciar|parar|status"; exit 1 ;;
esac
