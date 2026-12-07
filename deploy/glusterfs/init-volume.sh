#!/usr/bin/env bash
# A executer UNIQUEMENT sur manager-02 apres avoir configure /etc/hosts sur les 4 machines
set -euo pipefail

echo "=== [GlusterFS] 1/3 Ajout des pairs worker-01 et worker-02 ==="
sudo gluster peer probe worker-01
sudo gluster peer probe worker-02
sleep 3
sudo gluster peer status

echo "=== [GlusterFS] 2/3 Creation du volume replique (Replica 3) ==="
sudo gluster volume create gv_ecommerce replica 3 \
  manager-02:/data/gluster/brick1/ecommerce \
  worker-01:/data/gluster/brick1/ecommerce \
  worker-02:/data/gluster/brick1/ecommerce force

echo "=== [GlusterFS] 3/3 Demarrage du volume ==="
sudo gluster volume start gv_ecommerce
sudo gluster volume info gv_ecommerce
echo "OK! Lancez maintenant deploy/glusterfs/mount-volume.sh sur manager-02, worker-01 et worker-02."
