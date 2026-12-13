#!/usr/bin/env bash
# Ejemplo: un sistema (G1 o G12) lee un secreto usando solo la API HTTP.
#
#   1. POST /v1/auth/approle/login      -> client_token (dura 1 h)
#   2. GET  /v1/secret/data/<sistema>/<nombre> con el token
#
# Uso: ./read-secret.sh <archivo-credenciales.env> [nombre-del-secreto]
#   El archivo lo genera: ./scripts/approle-credentials.sh g1
#   Ejemplo: ./read-secret.sh ~/.config/vault-gestion-claves/g1-control-financiero.env database
#
# ATENCION: imprime los valores del secreto. Solo para demostracion con datos ficticios.
set -Eeuo pipefail

CREDS="${1:?Indique el archivo de credenciales (.env generado por approle-credentials.sh)}"
NAME="${2:-database}"
[[ -r $CREDS ]] || { echo "No puedo leer $CREDS" >&2; exit 1; }

# Cargar BAO_ADDR, BAO_ROLE_ID, BAO_SECRET_ID, BAO_SECRET_PREFIX (y BAO_CACERT si hay HTTPS)
set -a; source "$CREDS"; set +a

CURL=(curl -sS --max-time 10 ${BAO_CACERT:+--cacert "$BAO_CACERT"})

# 1) Login con AppRole
login="$("${CURL[@]}" -X POST \
  -d "{\"role_id\":\"$BAO_ROLE_ID\",\"secret_id\":\"$BAO_SECRET_ID\"}" \
  "$BAO_ADDR/v1/auth/approle/login")"
TOKEN="$(sed -n 's/.*"client_token":"\([^"]*\)".*/\1/p' <<<"$login")"
[[ -n $TOKEN ]] || { echo "Login fallido: $login" >&2; exit 1; }

# 2) Leer el secreto. El token va en una cabecera; con -H @<(...) no aparece
#    en la lista de procesos (ps), a diferencia de -H "X-Vault-Token: $TOKEN".
"${CURL[@]}" -H @<(printf 'X-Vault-Token: %s\n' "$TOKEN") \
  "$BAO_ADDR/v1/$BAO_SECRET_PREFIX/$NAME"
echo
# La respuesta KV v2 tiene la forma:
# {"data":{"data":{"db_host":"...","db_password":"..."},"metadata":{"version":1,...}},...}
