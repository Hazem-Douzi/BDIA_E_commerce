#!/usr/bin/env bash
# A executer sur manager-01 pour generer les certificats TLS de Harbor (harbor.local)
set -euo pipefail

CERT_DIR="$HOME/harbor-certs"
mkdir -p "$CERT_DIR"
cd "$CERT_DIR"

echo "=== 1/3 Generation de la CA ==="
openssl genrsa -out ca.key 4096
openssl req -x509 -new -nodes -sha512 -days 3650 \
  -subj "/C=MA/ST=Tanger-Tetouan/L=Tetouan/O=ENSA/OU=BDIA/CN=Harbor-CA" \
  -key ca.key -out ca.crt

echo "=== 2/3 Generation du certificat serveur harbor.local ==="
openssl genrsa -out harbor.local.key 4096
openssl req -sha512 -new \
  -subj "/C=MA/ST=Tanger-Tetouan/L=Tetouan/O=ENSA/OU=BDIA/CN=harbor.local" \
  -key harbor.local.key -out harbor.local.csr

cat > v3.ext <<'EOF'
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
extendedKeyUsage = serverAuth
subjectAltName = @alt_names

[alt_names]
DNS.1=harbor.local
DNS.2=manager-01
EOF

openssl x509 -req -sha512 -days 3650 -extfile v3.ext \
  -CA ca.crt -CAkey ca.key -CAcreateserial \
  -in harbor.local.csr -out harbor.local.crt

echo "=== 3/3 Installation des certificats sur manager-01 ==="
sudo mkdir -p /data/cert /etc/docker/certs.d/harbor.local
sudo cp harbor.local.crt harbor.local.key /data/cert/
sudo cp ca.crt /etc/docker/certs.d/harbor.local/ca.crt
sudo systemctl restart docker

echo ""
echo "OK! Certificats generes dans $CERT_DIR."
echo "Copiez $CERT_DIR/ca.crt vers /etc/docker/certs.d/harbor.local/ca.crt sur manager-02, worker-01 et worker-02."
