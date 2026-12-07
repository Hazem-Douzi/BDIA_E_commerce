#!/usr/bin/env bash
# PC 3 — Configuration de worker-01 (Docker Swarm Worker + GlusterFS + App)
set -euo pipefail

echo "=== [worker-01] 1/4 Hostname ==="
sudo hostnamectl set-hostname worker-01

echo "=== [worker-01] 2/4 Packages systeme, NTP & GlusterFS ==="
sudo apt update && sudo apt install -y openssh-server chrony curl ca-certificates glusterfs-server glusterfs-client
sudo systemctl enable --now ssh chrony glusterd
sudo mkdir -p /data/gluster/brick1/ecommerce /mnt/gluster_data

echo "=== [worker-01] 3/4 Docker Engine ==="
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | sudo sh
fi
sudo groupadd -f docker
sudo usermod -aG docker "$USER"

echo "=== [worker-01] 4/4 Pare-feu UFW ==="
sudo ufw allow 22/tcp
sudo ufw allow 80/tcp
sudo ufw allow 7946/tcp
sudo ufw allow 7946/udp
sudo ufw allow 4789/udp
sudo ufw allow 24007:24008/tcp
sudo ufw allow 49152:49160/tcp
sudo ufw --force enable

echo ""
echo "OK! worker-01 est pret. Adresse(s) IP :"
hostname -I
echo "Deconnectez-vous (exit) puis reconnectez-vous pour activer le groupe docker."
