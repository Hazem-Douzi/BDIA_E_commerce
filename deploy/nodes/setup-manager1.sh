#!/usr/bin/env bash
# PC 1 — Configuration de manager-01 (Docker Swarm Manager + Harbor)
set -euo pipefail

echo "=== [manager-01] 1/4 Hostname ==="
sudo hostnamectl set-hostname manager-01

echo "=== [manager-01] 2/4 Packages systeme & NTP (chrony) ==="
sudo apt update && sudo apt install -y openssh-server chrony curl ca-certificates openssl
sudo systemctl enable --now ssh chrony

echo "=== [manager-01] 3/4 Docker Engine ==="
if ! command -v docker >/dev/null 2>&1; then
  curl -fsSL https://get.docker.com | sudo sh
fi
sudo groupadd -f docker
sudo usermod -aG docker "$USER"

echo "=== [manager-01] 4/4 Pare-feu UFW ==="
sudo ufw allow 22/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw allow 2377/tcp
sudo ufw allow 7946/tcp
sudo ufw allow 7946/udp
sudo ufw allow 4789/udp
sudo ufw --force enable

echo ""
echo "OK! manager-01 est pret. Adresse(s) IP :"
hostname -I
echo "Deconnectez-vous (exit) puis reconnectez-vous pour activer le groupe docker."
