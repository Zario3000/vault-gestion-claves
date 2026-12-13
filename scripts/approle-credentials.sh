#!/usr/bin/env bash
# Genera credenciales AppRole (role_id + secret_id) para un sistema y las
# guarda en un archivo 0600 FUERA del repositorio. Entregue ese archivo al
# equipo del sistema por un canal seguro.
#
# Cada ejecucion crea un secret_id NUEVO; los anteriores siguen validos
# hasta caducar (720 h). Para revocar uno concreto consulte docs/operaciones.md.
#
# Uso: ./scripts/approle-credentials.sh <g1|g12> [--force]
#      Requiere un token con permisos sobre auth/approle (admin-secretos o root).
#      BAO_CREDS_DIR cambia el destino (defecto: ~/.config/vault-gestion-claves)
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

FORCE=0; app_arg=""
for a in "$@"; do
  case "$a" in
    --force) FORCE=1 ;;
    -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) app_arg="$a" ;;
  esac
done
app="$(app_fullname "$app_arg")" || die "Indique el sistema: g1 (Control Financiero) o g12 (LexFlow)."

need_cmd bao
require_unsealed
require_token

dir="${BAO_CREDS_DIR:-$HOME/.config/vault-gestion-claves}"
out="$dir/$app.env"
case "$(cd "$(dirname "$dir")" 2>/dev/null && pwd -P)/$(basename "$dir")" in
  "$REPO_ROOT"|"$REPO_ROOT"/*) die "El destino ($dir) esta dentro del repositorio. Use un directorio externo." ;;
esac
[[ ! -e $out || $FORCE -eq 1 ]] || die "$out ya existe. Use --force para generar un secret_id nuevo y reemplazarlo."

role_id="$(bao read -field=role_id "auth/approle/role/$app/role-id")"
secret_id="$(bao write -f -field=secret_id "auth/approle/role/$app/secret-id")"

umask 077
mkdir -p "$dir"; chmod 700 "$dir"
{
  echo "# Credenciales AppRole de $app. CONFIDENCIAL. No subir a Git."
  echo "BAO_ADDR=$BAO_ADDR"
  [[ -n ${BAO_CACERT:-} ]] && echo "BAO_CACERT=$BAO_CACERT"
  echo "BAO_ROLE_ID=$role_id"
  echo "BAO_SECRET_ID=$secret_id"
  echo "BAO_SECRET_PREFIX=secret/data/$app"
} > "$out"
chmod 600 "$out"
ok "Credenciales de $app (puerto $(app_port "$app")) guardadas en $out (modo 600)"
