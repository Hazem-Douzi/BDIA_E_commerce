#!/usr/bin/env bash
# A executer sur LES 4 MACHINES (manager-01, manager-02, worker-01, worker-02)
# Usage : bash deploy/monitoring/install-coroot-agent.sh <IP_MANAGER_02>
set -euo pipefail

MANAGER2_IP="${1:-}"
if [ -z "$MANAGER2_IP" ]; then
  echo "Usage: $0 <IP_MANAGER_02>"
  echo "Exemple: $0 192.168.1.12"
  exit 1
fi

docker rm -f coroot-node-agent >/dev/null 2>&1 || true

docker run -d --name coroot-node-agent \
  --restart always \
  --privileged --pid host \
  -v /sys/kernel/debug:/sys/kernel/debug:rw \
  -v /sys/fs/cgroup:/host/sys/fs/cgroup:ro \
  ghcr.io/coroot/coroot-node-agent:latest \
  --cgroupfs-root=/host/sys/fs/cgroup \
  --collector-endpoint="http://${MANAGER2_IP}:8088"

echo "OK! coroot-node-agent demarre et envoie les donnees eBPF vers http://${MANAGER2_IP}:8088"
docker ps --filter "name=coroot-node-agent"
