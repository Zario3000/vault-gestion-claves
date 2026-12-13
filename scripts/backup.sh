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
scheduled=0
if [[ ${1:-} == --scheduled ]]; then
  [[ $BAO_ADDR == https://* ]] || die "El timer requiere HTTPS"
  cred="${CREDENTIALS_DIRECTORY:?}/approle.env"
  unset BAO_TOKEN
  BAO_TOKEN="$(python3 - "$cred" <<'PY' | bao write -format=json auth/approle/login - | python3 -c 'import json,sys; print(json.load(sys.stdin)["auth"]["client_token"])'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    fields = dict(line.strip().split("=", 1) for line in f if "=" in line)
print(json.dumps({"role_id":fields["BAO_ROLE_ID"], "secret_id":fields["BAO_SECRET_ID"]}))
PY
  )"
  [[ -n $BAO_TOKEN ]] || die "Login de respaldo fallido"
  export BAO_TOKEN
  scheduled=1
else
  require_token
fi
cleanup_backup() {
  if [[ -n $work ]]; then
    rm -f -- "$work/backup.snap" "$work/sum"
    rmdir -- "$work"
  fi
  if (( scheduled )); then bao token revoke -self >/dev/null; fi
}
work=""
trap cleanup_backup EXIT

dir="${BACKUP_DIR:-$HOME/vault-backups}"
umask 077
dir="$(private_directory "$dir")"
file="$dir/openbao-$(date -u +%Y%m%dT%H%M%S%NZ).snap"
work="$(mktemp -d "$dir/.snapshot.XXXXXX")"
tmp="$work/backup.snap"
bao operator raft snapshot save "$tmp"
[[ -s $tmp ]] || die "Snapshot vacio"
chmod 600 "$tmp"
digest="$(sha256sum < "$tmp")"
printf '%s  %s\n' "${digest%% *}" "${file##*/}" > "$work/sum"
ln -T -- "$tmp" "$file"
ln -T -- "$work/sum" "$file.sha256"
(cd "$dir" && sha256sum --check "${file##*/}.sha256")
ok "Snapshot guardado en $file"
