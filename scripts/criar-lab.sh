#!/usr/bin/env bash
# Cria do zero o projeto GNS3 com pc1 e pc2 ligados por um cabo, e liga as VMs.
# Uso: scripts/criar-lab.sh [nome-do-projeto]     (padrão: lab-2-sistemas)
# Precisa: gns3server rodando (scripts/servidor.sh iniciar) e ubridge instalado.
set -euo pipefail
cd "$(dirname "$0")/.."
NOME=${1:-lab-2-sistemas}
API=scripts/api.sh
json() { python3 -c "import sys,json;print(json.load(sys.stdin)$1)"; }

command -v ubridge >/dev/null || { echo "ERRO: falta o ubridge (yay -S ubridge)"; exit 1; }

# 1. Seeds do cloud-init (usuário, IP fixo) em ISO
for n in 1 2; do
  xorriso -as mkisofs -quiet -output images/seed-pc$n.iso -volid cidata -joliet -rock \
    cloud-init/pc$n/{user-data,meta-data,network-config} 2>/dev/null
done
mkdir -p gns3-data/images/QEMU
cp images/seed-pc*.iso gns3-data/images/QEMU/
[ -f gns3-data/images/QEMU/debian-13-genericcloud-amd64.qcow2 ] || \
  cp ~/homelab/images/debian-13-genericcloud-amd64.qcow2 gns3-data/images/QEMU/

# 2. Projeto
P=$($API POST /projects "{\"name\":\"$NOME\"}" | json '["project_id"]')
echo "projeto $NOME = $P"

# 3. Nós. hda_disk_interface precisa ser explícito: no GNS3 3.1.0a5 o padrão é "none"
#    e o disco fica desconectado (problema 2 do README).
declare -A ID
for n in 1 2; do
  x=$(( n == 1 ? -200 : 200 ))
  ID[$n]=$($API POST /projects/$P/nodes "{\"name\":\"pc$n\",\"node_type\":\"qemu\",\"compute_id\":\"local\",
    \"x\":$x,\"y\":0,\"symbol\":\":/symbols/computer.svg\",\"properties\":{
    \"hda_disk_image\":\"debian-13-genericcloud-amd64.qcow2\",\"hda_disk_interface\":\"virtio\",
    \"cdrom_image\":\"seed-pc$n.iso\",\"ram\":512,\"cpus\":1,\"adapters\":1,
    \"adapter_type\":\"virtio-net-pci\",\"console_type\":\"telnet\",\"platform\":\"x86_64\",
    \"options\":\"-nographic\"}}" | json '["node_id"]')
  echo "pc$n = ${ID[$n]}"
done

# 4. Cabo pc1 e0 <-> pc2 e0
L=$($API POST /projects/$P/links "{\"nodes\":[
  {\"node_id\":\"${ID[1]}\",\"adapter_number\":0,\"port_number\":0},
  {\"node_id\":\"${ID[2]}\",\"adapter_number\":0,\"port_number\":0}]}" | json '["link_id"]')
echo "cabo = $L"

# 5. Ligar. O reset do console contorna o proxy telnet que às vezes não sobe (problema 3 do README).
$API POST /projects/$P/nodes/start '' >/dev/null
sleep 3
for n in 1 2; do $API POST /projects/$P/nodes/${ID[$n]}/console/reset '' >/dev/null; done
$API GET /projects/$P/nodes | python3 -c '
import sys,json
for n in json.load(sys.stdin): print(n["name"] + ": " + n["status"] + ", console telnet 127.0.0.1:" + str(n["console"]))'
echo "Aguarde ~40 s pelo boot. Teste: scripts/testar.sh $P"
