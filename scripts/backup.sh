#!/usr/bin/env bash
# Guarda un snapshot Raft de la boveda en un archivo 0600 FUERA del repositorio.
# El snapshot esta cifrado por la boveda, pero para restaurarlo se necesitan
# las claves de desbloqueo. Guardelo con el mismo cuidado que los datos.
#
# Requiere un token con permiso sobre sys/storage/raft/snapshot
# (admin-secretos o root). Se toma de BAO_TOKEN o se pide por teclado.
#
# Uso: ./scripts/backup.sh          (BACKUP_DIR cambia el destino; defecto ~/vault-backups)
# Restaurar: ver README.md, seccion "Recuperacion".
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

need_cmd bao
require_unsealed
require_token

dir="${BACKUP_DIR:-$HOME/vault-backups}"
umask 077
dir="$(private_directory "$dir")"
file="$dir/openbao-$(date +%Y%m%d-%H%M%S).snap"
work="$(mktemp -d "$dir/.snapshot.XXXXXX")"
tmp="$work/backup.snap"
trap 'rm -f -- "$tmp"; rmdir -- "$work"' EXIT
bao operator raft snapshot save "$tmp"
[[ -s $tmp ]] || die "Snapshot vacio"
chmod 600 "$tmp"
ln -T -- "$tmp" "$file"
ok "Snapshot guardado en $file"
