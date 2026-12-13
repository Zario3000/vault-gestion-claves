#!/usr/bin/env bash
# Uso: ./read-secret.sh archivo.env [app|database]
set -Eeuo pipefail
CREDS="${1:?Indique el archivo de credenciales}"
NAME="${2:-database}"
[[ $NAME == database || $NAME == app ]] || exit 2
unset BAO_ADDR BAO_ROLE_ID BAO_SECRET_ID BAO_SECRET_PREFIX BAO_CACERT
while IFS='=' read -r key value; do
  value="${value%$'\r'}"
  case "$key" in
    BAO_ADDR|BAO_ROLE_ID|BAO_SECRET_ID|BAO_SECRET_PREFIX|BAO_CACERT)
      printf -v "$key" '%s' "$value" ;;
  esac
done < "$CREDS"
[[ $BAO_ADDR =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?$ || $BAO_ADDR =~ ^http://127\.0\.0\.1:[0-9]+$ ]] || exit 2
[[ $BAO_SECRET_PREFIX == secret/data/g1-control-financiero || $BAO_SECRET_PREFIX == secret/data/g12-lexflow ]] || exit 2
CURL=(curl -q -fsS --max-time 10)
[[ -z ${BAO_CACERT:-} ]] || CURL+=(--cacert "$BAO_CACERT")
TOKEN="$(printf '%s\n' "$BAO_ROLE_ID" "$BAO_SECRET_ID" |
  python3 -c 'import json,sys; print(json.dumps(dict(role_id=input(),secret_id=input())))' |
  "${CURL[@]}" -H 'Content-Type: application/json' --data-binary @- "$BAO_ADDR/v1/auth/approle/login" |
  python3 -c 'import json,sys; print(json.load(sys.stdin)["auth"]["client_token"])' 2>/dev/null)" || { echo "Login fallido" >&2; exit 1; }
TOKEN="${TOKEN%$'\r'}"
[[ $TOKEN =~ ^[A-Za-z0-9._-]+$ ]] || exit 1
request() {
  printf 'X-Vault-Token: %s\n' "$TOKEN" | "${CURL[@]}" -H @- "$@"
}
trap 'request -X POST "$BAO_ADDR/v1/auth/token/revoke-self" >/dev/null' EXIT
request "$BAO_ADDR/v1/$BAO_SECRET_PREFIX/$NAME" |
  python3 -c 'import json,sys; data=json.load(sys.stdin)["data"]["data"]; sys.exit(0 if isinstance(data,dict) and data else 1)' 2>/dev/null || { echo 'Lectura KV fallida' >&2; exit 1; }
echo "Lectura KV correcta"
group="${BAO_SECRET_PREFIX##*/}"
cipher="$(request -H 'Content-Type: application/json' --data '{"plaintext":"ZGVtbw=="}' \
  "$BAO_ADDR/v1/transit/encrypt/$group" |
  python3 -c 'import json,sys; print(json.dumps({"ciphertext":json.load(sys.stdin)["data"]["ciphertext"]}))')"
# Pasar cabecera y cuerpo por stdin sin incluirlos en los argumentos.
printf '%s\n' "$TOKEN" "$cipher" |
  python3 -c 'import json; print("header = "+json.dumps("X-Vault-Token: "+input())); print("data = "+json.dumps(input()))' |
  "${CURL[@]}" -K - -H 'Content-Type: application/json' \
  "$BAO_ADDR/v1/transit/decrypt/$group" |
  python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin)["data"]["plaintext"] == "ZGVtbw==" else 1)'
echo "Transit correcto"
