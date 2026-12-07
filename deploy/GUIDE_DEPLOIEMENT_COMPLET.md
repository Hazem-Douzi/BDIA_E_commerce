# Guide Complet de Déploiement — Plateforme Conteneurisation & Observabilité (BDIA E-Commerce)

Ce guide suit **étape par étape** les exigences du cahier des charges (Sections 3 à 8 du PDF) avec votre répartition exacte sur **4 machines Ubuntu**.

---

## Étape 1 — Architecture et Répartition des 4 Machines

```mermaid
flowchart TB
    User["Client / Navigateur"] --> W1["Worker 01\nSwarm Worker + GlusterFS\nFrontend / Backend / MySQL"]
    User --> W2["Worker 02\nSwarm Worker + GlusterFS\nFrontend / Backend"]
    M1["Manager 01\nSwarm Manager + Harbor (TLS)"] -->|Pull Images HTTPS| W1
    M1 -->|Pull Images HTTPS| W2
    M2["Manager 02\nSwarm Manager + GlusterFS\nPrometheus + Coroot"] -->|Scrape Metrics & eBPF| M1
    M2 -->|Scrape Metrics & eBPF| W1
    M2 -->|Scrape Metrics & eBPF| W2
    M2 <-->|GlusterFS Replica 3| W1
    W1 <-->|GlusterFS Replica 3| W2
    W2 <-->|GlusterFS Replica 3| M2
```

| Nœud | Hostname | Rôle Swarm | Services hébergés | RAM conseillée |
| :--- | :--- | :--- | :--- | :--- |
| **PC 1** | `manager-01` | Manager (Leader) | Docker Swarm + **Harbor (TLS + Trivy)** | 4 Go |
| **PC 2** | `manager-02` | Manager | Docker Swarm + **GlusterFS** + **Prometheus** + **Coroot** | 4 Go |
| **PC 3** | `worker-01` | Worker | Docker Swarm + **GlusterFS** + **App (Frontend, Backend, MySQL)** | 2.5 - 3 Go |
| **PC 4** | `worker-02` | Worker | Docker Swarm + **GlusterFS** + **App (Frontend, Backend)** | 2.5 - 3 Go |

> **Remarque Haute Disponibilité (à mentionner en soutenance) :**
> - GlusterFS est déployé en **Replica 3** (`manager-02`, `worker-01`, `worker-02`), conformément à la recommandation du PDF (évite le *Split-Brain*).
> - Pour Docker Swarm, 2 Managers suffisent pour le prototype/labo, mais **3 Managers** sont recommandés en production pour maintenir le *quorum Raft* en cas de perte d'un Manager.

---

## Étape 2 — Préparation des 4 Serveurs (Réseau, DNS, NTP, Sécurité, Docker)

> **Important (Réseau entre les 4 PC) :**
> - En mode **Accès par pont (Bridged)** sur le même Wi-Fi/Routeur, relevez les 4 IPs (`hostname -I`).
> - Si le Wi-Fi bloque la communication entre PC, installez **Tailscale** (`curl -fsSL https://tailscale.com/install.sh | sh && sudo tailscale up`) sur les 4 VMs et utilisez les 4 IPs Tailscale (`100.x.x.x`).

### 2.1. Définir le Hostname (sur chaque machine respective)
```bash
# Sur PC 1 :
sudo hostnamectl set-hostname manager-01
# Sur PC 2 :
sudo hostnamectl set-hostname manager-02
# Sur PC 3 :
sudo hostnamectl set-hostname worker-01
# Sur PC 4 :
sudo hostnamectl set-hostname worker-02
```

### 2.2. Configurer le DNS local `/etc/hosts` (sur les 4 machines)
Remplacez les IPs ci-dessous par les vraies IPs de vos 4 machines :
```bash
sudo tee -a /etc/hosts <<'EOF'
192.168.1.11 manager-01 harbor.local
192.168.1.12 manager-02
192.168.1.13 worker-01
192.168.1.14 worker-02
EOF
```
Testez la connectivité depuis `manager-01` :
```bash
ping -c 2 manager-02 && ping -c 2 worker-01 && ping -c 2 worker-02
```

### 2.3. Synchronisation horaire (NTP — exigée par le PDF) (sur les 4 machines)
```bash
sudo apt update && sudo apt install -y chrony curl ca-certificates
sudo systemctl enable --now chrony
chronyc tracking
```

### 2.4. Durcissement / Pare-feu UFW (sur les 4 machines)
```bash
# Ports communs (SSH + Swarm + GlusterFS)
sudo ufw allow 22/tcp
sudo ufw allow 2377/tcp
sudo ufw allow 7946/tcp
sudo ufw allow 7946/udp
sudo ufw allow 4789/udp
sudo ufw allow 24007:24008/tcp
sudo ufw allow 49152:49160/tcp

# En plus sur manager-01 (Harbor) :
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp

# En plus sur manager-02 (Prometheus + Coroot) :
sudo ufw allow 9090/tcp
sudo ufw allow 8088/tcp

# En plus sur worker-01 et worker-02 (Application E-Commerce) :
sudo ufw allow 80/tcp

sudo ufw --force enable
```

### 2.5. Installation de Docker Engine (sur les 4 machines)
```bash
curl -fsSL https://get.docker.com | sudo sh
sudo groupadd -f docker
sudo usermod -aG docker $USER
# Déconnectez-vous (exit) puis reconnectez-vous en SSH
docker --version
```

---

## Étape 3 — Mise en Place du Stockage Distribué GlusterFS (Replica 3)

**Machines concernées : `manager-02`, `worker-01`, `worker-02`**

### 3.1. Installer GlusterFS et préparer les bricks (sur `manager-02`, `worker-01`, `worker-02`)
```bash
sudo apt update && sudo apt install -y glusterfs-server glusterfs-client
sudo systemctl enable --now glusterd
sudo mkdir -p /data/gluster/brick1/ecommerce
```

### 3.2. Former le pool de stockage (exécuter sur `manager-02` uniquement)
```bash
sudo gluster peer probe worker-01
sudo gluster peer probe worker-02
sudo gluster peer status
```
*(Vérifiez que les 2 pairs apparaissent en `State: Peer in Cluster (Connected)`).*

### 3.3. Créer et démarrer le volume répliqué `gv_ecommerce` (sur `manager-02` uniquement)
```bash
sudo gluster volume create gv_ecommerce replica 3 \
  manager-02:/data/gluster/brick1/ecommerce \
  worker-01:/data/gluster/brick1/ecommerce \
  worker-02:/data/gluster/brick1/ecommerce force

sudo gluster volume start gv_ecommerce
sudo gluster volume info gv_ecommerce
```

### 3.4. Monter le volume sur `manager-02`, `worker-01` et `worker-02`
```bash
sudo mkdir -p /mnt/gluster_data
sudo mount -t glusterfs manager-02:/gv_ecommerce /mnt/gluster_data

# Montage automatique au redémarrage (/etc/fstab)
echo "manager-02:/gv_ecommerce /mnt/gluster_data glusterfs defaults,_netdev 0 0" | sudo tee -a /etc/fstab
```

### 3.5. Préparer les sous-dossiers applicatifs et tester la réplication
Sur **`worker-01`** :
```bash
sudo mkdir -p /mnt/gluster_data/mysql /mnt/gluster_data/uploads /mnt/gluster_data/init
sudo chmod -R 777 /mnt/gluster_data/uploads
echo "Test GlusterFS OK" | sudo tee /mnt/gluster_data/test_replication.txt
```
Sur **`worker-02`** et **`manager-02`**, vérifiez la réplication instantanée :
```bash
cat /mnt/gluster_data/test_replication.txt
```
Copiez aussi le fichier SQL d'initialisation depuis le projet vers GlusterFS (sur `worker-01` ou `manager-02`) :
```bash
sudo cp ~/BDIA_E_commerce-main/E-Commerce-BD.sql /mnt/gluster_data/init/E-Commerce-BD.sql
```

---

## Étape 4 — Déploiement du Cluster Docker Swarm

### 4.1. Initialiser le Swarm sur `manager-01`
```bash
# Remplacez <IP_MANAGER_01> par l'IP réelle de manager-01
docker swarm init --advertise-addr <IP_MANAGER_01>
```
Récupérez les commandes de jonction :
```bash
docker swarm join-token manager
docker swarm join-token worker
```

### 4.2. Rattacher les autres nœuds
- Exécutez la commande `join-token manager` sur **`manager-02`**.
- Exécutez la commande `join-token worker` sur **`worker-01`** et **`worker-02`**.

### 4.3. Vérifier le cluster et créer le réseau Overlay (sur `manager-01`)
```bash
docker node ls
# Les 4 nœuds (manager-01, manager-02, worker-01, worker-02) doivent être Ready / Active

docker network create --driver overlay --attachable monitoring_overlay
```

---

## Étape 5 — Déploiement de Harbor avec TLS (sur `manager-01`)

### 5.1. Générer les certificats TLS pour `harbor.local` (sur `manager-01`)
```bash
mkdir -p ~/harbor-certs && cd ~/harbor-certs

# 1. Autorité de certification (CA)
openssl genrsa -out ca.key 4096
openssl req -x509 -new -nodes -sha512 -days 3650 \
  -subj "/C=MA/ST=Tanger-Tetouan/L=Tetouan/O=ENSA/OU=BDIA/CN=Harbor-CA" \
  -key ca.key -out ca.crt

# 2. Certificat serveur pour harbor.local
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

sudo mkdir -p /data/cert
sudo cp harbor.local.crt harbor.local.key /data/cert/
```

### 5.2. Installer le certificat CA dans Docker sur **LES 4 MACHINES**
Sur **`manager-01`** :
```bash
sudo mkdir -p /etc/docker/certs.d/harbor.local
sudo cp ~/harbor-certs/ca.crt /etc/docker/certs.d/harbor.local/ca.crt
sudo systemctl restart docker
```
Copiez `~/harbor-certs/ca.crt` vers `manager-02`, `worker-01`, `worker-02` (avec `scp`) et exécutez sur chacune :
```bash
sudo mkdir -p /etc/docker/certs.d/harbor.local
sudo cp ~/ca.crt /etc/docker/certs.d/harbor.local/ca.crt
sudo systemctl restart docker
```

### 5.3. Télécharger et installer Harbor (sur `manager-01`)
```bash
cd ~
curl -s https://api.github.com/repos/goharbor/harbor/releases/latest \
  | grep browser_download_url | grep online-installer | grep -v asc | cut -d '"' -f 4 \
  | xargs wget
tar xzvf harbor-online-installer-*.tgz
cd harbor
cp harbor.yml.tmpl harbor.yml
```
Modifiez `harbor.yml` (`nano harbor.yml`) pour configurer :
- `hostname: harbor.local`
- `https:` -> `port: 443`, `certificate: /data/cert/harbor.local.crt`, `private_key: /data/cert/harbor.local.key`
- `harbor_admin_password: Harbor12345`

Installez Harbor avec le scanner de vulnérabilités **Trivy** :
```bash
sudo ./install.sh --with-trivy
```

### 5.4. Créer le projet, scanner et pousser les images E-Commerce
1. Ouvrez `https://<IP_MANAGER_01>` dans votre navigateur (`admin` / `Harbor12345`).
2. Créez un projet nommé **`ecommerce`**.
3. Sur `manager-01`, connectez-vous à Harbor, construisez, taguez et poussez les 2 images :
```bash
docker login harbor.local -u admin -p Harbor12345

cd ~/BDIA_E_commerce-main
docker build --network=host -f Dockerfile.backend -t harbor.local/ecommerce/backend:1.0 .
docker build --network=host -f client/Dockerfile -t harbor.local/ecommerce/frontend:1.0 ./client

docker push harbor.local/ecommerce/backend:1.0
docker push harbor.local/ecommerce/frontend:1.0
```
4. Dans l'interface Harbor -> Projet `ecommerce` -> cliquez sur l'image -> **Scan** (analyse de vulnérabilités Trivy) et configurez une **Tag Retention Policy**.

---

## Étape 6 — Supervision (Prometheus) & Observabilité (Coroot)

### 6.1. Déployer Prometheus + Exporters + Coroot (sur `manager-02`)
Copiez le dossier `deploy/monitoring` sur `manager-02`, puis exécutez depuis `manager-02` :
```bash
cd ~/BDIA_E_commerce-main/deploy/monitoring
docker stack deploy -c monitoring-stack.yml monitoring
docker service ls
```
- **Prometheus UI :** `http://<IP_MANAGER_02>:9090` (vérifiez **Status -> Targets** et **Alerts**).
- **Coroot UI :** `http://<IP_MANAGER_02>:8088` (créez un projet `BDIA-ECommerce` à la première ouverture).

### 6.2. Installer `coroot-node-agent` (eBPF) sur **LES 4 MACHINES**
Exécutez cette commande sur **`manager-01`**, **`manager-02`**, **`worker-01`** et **`worker-02`** (remplacez `<IP_MANAGER_02>` par l'IP réelle de `manager-02`) :
```bash
docker run -d --name coroot-node-agent \
  --restart always \
  --privileged --pid host \
  -v /sys/kernel/debug:/sys/kernel/debug:rw \
  -v /sys/fs/cgroup:/host/sys/fs/cgroup:ro \
  ghcr.io/coroot/coroot-node-agent:latest \
  --cgroupfs-root=/host/sys/fs/cgroup \
  --collector-endpoint=http://<IP_MANAGER_02>:8088
```

---

## Étape 7 — Déploiement de l'Application sur Swarm & Tests de Validation

### 7.1. Déployer la stack `ecommerce` (sur `manager-01`)
```bash
cd ~/BDIA_E_commerce-main/deploy
HARBOR_HOST=harbor.local docker stack deploy -c docker-stack.yml ecommerce --with-registry-auth
docker stack services ecommerce
docker stack ps ecommerce
```

### 7.2. Tests obligatoires à démontrer en soutenance (Section 7 & 8 du PDF)
1. **Accès via les 2 Workers (Routing Mesh) :**
   - Ouvrez `http://<IP_WORKER_01>` -> L'application E-Commerce s'affiche.
   - Ouvrez `http://<IP_WORKER_02>` -> La même application s'affiche.
2. **Persistance & Réplication GlusterFS :**
   - Connectez-vous en tant que **Seller**, ajoutez un produit avec une image.
   - Vérifiez que l'image apparaît dans `/mnt/gluster_data/uploads` sur `worker-01`, `worker-02` et `manager-02`.
3. **Test de Tolérance aux Pannes (Perte d'un Worker) :**
   - Arrêtez `worker-01` (`sudo poweroff` ou `docker node update --availability drain worker-01`).
   - Vérifiez que Docker Swarm relance les tâches sur `worker-02`, que le site reste accessible sur `http://<IP_WORKER_02>` sans perte de données, et que **Prometheus** déclenche l'alerte **`NodeDown`**.
4. **Test de Sauvegarde et Restauration :**
   - Exécutez `bash deploy/scripts/backup_restore.sh backup` puis `restore`.

---

## Étape 8 — Checklist des Critères de Recette (Section 8 du PDF)

- [ ] Les 4 nœuds (`manager-01`, `manager-02`, `worker-01`, `worker-02`) sont intégrés au cluster (`docker node ls`).
- [ ] Les services `ecommerce_frontend`, `ecommerce_backend` et `ecommerce_mysql` sont déployés et mis à jour depuis Docker Swarm.
- [ ] Les nœuds téléchargent les images depuis Harbor via **HTTPS / TLS** (`harbor.local`).
- [ ] Les volumes GlusterFS (`/mnt/gluster_data`) sont montés et répliqués sur `manager-02`, `worker-01`, `worker-02`.
- [ ] Prometheus collecte Node Exporter, cAdvisor et Flask `/metrics` et déclenche les alertes de test (`NodeDown`).
- [ ] Coroot affiche les nœuds, la Service Map et les performances de l'application E-Commerce.
- [ ] Les procédures de sauvegarde et de restauration ont été testées et documentées.
