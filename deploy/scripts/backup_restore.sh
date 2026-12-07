#!/usr/bin/env bash
# Script de sauvegarde et restauration — BDIA E-Commerce (MySQL + GlusterFS Uploads)
# Utilisation :
#   ./backup_restore.sh backup
#   ./backup_restore.sh restore <chemin_dossier_backup>

set -euo pipefail

BACKUP_ROOT="/var/backups/bdia-ecommerce"
GLUSTER_UPLOADS="/mnt/gluster_data/uploads"
MYSQL_PASSWORD="${MYSQL_PASSWORD:-rootpassword}"
MYSQL_DB="${MYSQL_DATABASE:-ECommerce}"

find_mysql_container() {
  docker ps --filter "name=ecommerce_mysql" --format "{{.ID}}" | head -n 1
}

do_backup() {
  local ts
  ts=$(date +"%Y%m%d_%H%M%S")
  local target_dir="${BACKUP_ROOT}/${ts}"
  mkdir -p "${target_dir}"

  echo "[1/2] Sauvegarde de la base de donnees MySQL (${MYSQL_DB})..."
  local cid
  cid=$(find_mysql_container)
  if [ -z "${cid}" ]; then
    echo "ERREUR: Conteneur ecommerce_mysql introuvable sur ce noeud."
    exit 1
  fi
  docker exec "${cid}" mysqldump -u root -p"${MYSQL_PASSWORD}" --databases "${MYSQL_DB}" > "${target_dir}/ecommerce_db.sql"

  echo "[2/2] Sauvegarde des fichiers uploads GlusterFS (${GLUSTER_UPLOADS})..."
  tar -czf "${target_dir}/uploads.tar.gz" -C "${GLUSTER_UPLOADS}" .

  echo "Sauvegarde terminee avec succes dans : ${target_dir}"
  ls -lh "${target_dir}"
}

do_restore() {
  local src_dir="${1:-}"
  if [ -z "${src_dir}" ] || [ ! -d "${src_dir}" ]; then
    echo "Usage: $0 restore <chemin_dossier_backup>"
    exit 1
  fi

  echo "[1/2] Restauration de la base de donnees MySQL..."
  local cid
  cid=$(find_mysql_container)
  if [ -z "${cid}" ]; then
    echo "ERREUR: Conteneur ecommerce_mysql introuvable sur ce noeud."
    exit 1
  fi
  docker exec -i "${cid}" mysql -u root -p"${MYSQL_PASSWORD}" < "${src_dir}/ecommerce_db.sql"

  echo "[2/2] Restauration des fichiers uploads GlusterFS..."
  tar -xzf "${src_dir}/uploads.tar.gz" -C "${GLUSTER_UPLOADS}"

  echo "Restauration terminee avec succes depuis : ${src_dir}"
}

case "${1:-}" in
  backup)
    do_backup
    ;;
  restore)
    do_restore "${2:-}"
    ;;
  *)
    echo "Usage: $0 {backup|restore <dossier_backup>}"
    exit 1
    ;;
esac
