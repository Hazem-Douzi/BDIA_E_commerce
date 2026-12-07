#!/usr/bin/env bash
# A executer sur manager-02, worker-01 et worker-02
set -euo pipefail

sudo mkdir -p /mnt/gluster_data
sudo mount -t glusterfs manager-02:/gv_ecommerce /mnt/gluster_data

if ! grep -q "manager-02:/gv_ecommerce" /etc/fstab; then
  echo "manager-02:/gv_ecommerce /mnt/gluster_data glusterfs defaults,_netdev 0 0" | sudo tee -a /etc/fstab
fi

sudo mkdir -p /mnt/gluster_data/mysql /mnt/gluster_data/uploads /mnt/gluster_data/init
sudo chmod -R 777 /mnt/gluster_data/uploads

echo "OK! Volume GlusterFS monte sur /mnt/gluster_data :"
df -h /mnt/gluster_data
