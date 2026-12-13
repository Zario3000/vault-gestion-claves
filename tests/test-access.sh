#!/usr/bin/env bash
# Ejecutado directamente, inicia un sandbox HTTPS sin usar la sesion.
set -Eeuo pipefail
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  exec "$(dirname "${BASH_SOURCE[0]}")/sandbox-test.sh" --tls
fi
# Solo se carga desde el servidor temporal ya verificado.
[[ ${BAO_TEST_ISOLATED:-} == 1 && $BAO_ADDR =~ ^https?://127\.0\.0\.1:18200$ ]] || exit 1
check_test_server
TMP="${T:?}"
PASS=0; FAIL=0

# api METHOD RUTA [TOKEN] [JSON] -> cuerpo + "\n" + codigo HTTP
api() {
  local m="$1" p="$2" t="${3:-}" d="${4:-}" a
  check_test_server || return 1
  a=(-sS --max-time 10 -X "$m" -w '\n%{http_code}')
  [[ -n ${BAO_CACERT:-} ]] && a+=(--cacert "$BAO_CACERT")
  if [[ -n $t ]]; then printf 'X-Vault-Token: %s\n' "$t" > "$TMP/h"; a+=(-H "@$TMP/h"); fi
  [[ -n $d ]] && a+=(--data-binary @-)
  printf '%s' "$d" | curl -q "${a[@]}" "$BAO_ADDR/v1/$p" 2>/dev/null || printf '\n000'
}
code() { api "$@" | tail -n1; }
body() { api "$@" | sed '$d'; }

expect() { # expect "descripcion" esperado obtenido
  if [[ $2 == "$3" ]]; then printf '  [ OK ] %s (HTTP %s)\n' "$1" "$3"; PASS=$((PASS+1))
  else printf '  [FALLA] %s: esperado %s, obtenido %s\n' "$1" "$2" "$3"; FAIL=$((FAIL+1)); fi
}
expect_true() { # expect_true "descripcion" comando...
  local d="$1"; shift
  if "$@"; then printf '  [ OK ] %s\n' "$d"; PASS=$((PASS+1)); else printf '  [FALLA] %s\n' "$d"; FAIL=$((FAIL+1)); fi
}

not() { ! "$@"; }
has_policy() { grep -q "\"$1\"" <<<"$2"; }                 # has_policy <politica> <json de lookup-self>
ttl_ok() { [[ -n $1 && $1 -gt 0 && $1 -le 3600 ]]; }

echo "== Infraestructura =="
expect_true "KV v2 montado en secret/" bash -c "bao read -format=json sys/mounts/secret | tr -d ' \n' | grep -q '\"version\":\"2\"'"
expect_true "AppRole habilitado" bash -c "bao auth list | grep -q '^approle/'"
expect_true "auditoria activa (to-file/)" bash -c "bao audit list | grep -q '^to-file/'"
for p in g1-control-financiero g12-lexflow admin-secretos; do
  expect_true "politica $p existe" bash -c "bao policy read $p >/dev/null"
done
expect_true "demo cargada (secret/g1-control-financiero/database)" bash -c "bao kv get -mount=secret g1-control-financiero/database >/dev/null"
expect_true "demo cargada (secret/g12-lexflow/database)" bash -c "bao kv get -mount=secret g12-lexflow/database >/dev/null"

test_app() {
  local app="$1" other="$2" rid sid login tok
  echo "== Sistema $app (puerto $(app_port "$app")) =="
  rid="$(bao read -field=role_id "auth/approle/role/$app/role-id")"
  sid="$(bao write -field=secret_id "auth/approle/role/$app/secret-id" num_uses=1 ttl=5m)"
  login="$(body POST auth/approle/login "" "{\"role_id\":\"$rid\",\"secret_id\":\"$sid\"}")"
  tok="$(sed -n 's/.*"client_token":"\([^"]*\)".*/\1/p' <<<"$login")"
  expect_true "login AppRole entrega token" test -n "$tok"
  [[ -n $tok ]] || return 0

  local me; me="$(body GET auth/token/lookup-self "$tok")"
  expect_true "token tiene la politica $app" has_policy "$app" "$me"
  expect_true "token NO tiene la politica del otro sistema ($other)" not has_policy "$other" "$me"
  expect_true "token NO tiene admin-secretos" not has_policy admin-secretos "$me"
  expect_true "token NO tiene root" not has_policy root "$me"
  local ttl; ttl="$(sed -n 's/.*"ttl":\([0-9]*\).*/\1/p' <<<"$me" | head -n1)"
  expect_true "TTL del token <= 3600 s (actual: ${ttl:-?})" ttl_ok "${ttl:-}"

  expect "lee su secreto database"                   200 "$(code GET "secret/data/$app/database" "$tok")"
  expect "lee su secreto app"                        200 "$(code GET "secret/data/$app/app" "$tok")"
  expect "lista sus secretos"                        200 "$(code GET "secret/metadata/$app/?list=true" "$tok")"
  expect "NO lee secretos de $other"                 403 "$(code GET "secret/data/$other/database" "$tok")"
  expect "NO lista secretos de $other"               403 "$(code GET "secret/metadata/$other/?list=true" "$tok")"
  expect "NO lee metadatos de $other"                403 "$(code GET "secret/metadata/$other/database" "$tok")"
  expect "NO lee otros prefijos (secret/otro/x)"     403 "$(code GET "secret/data/otro/x" "$tok")"
  expect "NO escribe en su propio prefijo"           403 "$(code POST "secret/data/$app/intruso" "$tok" '{"data":{"x":"1"}}')"
  expect "NO modifica su secreto existente"          403 "$(code POST "secret/data/$app/database" "$tok" '{"data":{"db_password":"x"}}')"
  expect "NO borra su secreto"                       403 "$(code DELETE "secret/data/$app/database" "$tok")"
  expect "NO destruye versiones"                     403 "$(code POST "secret/destroy/$app/database" "$tok" '{"versions":[1]}')"
  expect "NO lee politicas (sys/policies/acl)"       403 "$(code GET sys/policies/acl "$tok")"
  expect "NO lee montajes (sys/mounts)"              403 "$(code GET sys/mounts "$tok")"
  expect "NO lee auditoria (sys/audit)"              403 "$(code GET sys/audit "$tok")"
  expect "NO lee roles AppRole"                      403 "$(code GET "auth/approle/role/$app/role-id" "$tok")"
  expect "NO genera secret_id"                       403 "$(code POST "auth/approle/role/$app/secret-id" "$tok")"
  expect "NO accede a Raft (snapshot)"               403 "$(code GET sys/storage/raft/snapshot "$tok")"
  expect "NO puede sellar la boveda"                 403 "$(code PUT sys/seal "$tok")"
  expect "puede consultar su propio token"           200 "$(code GET auth/token/lookup-self "$tok")"
  expect "puede renovar su propio token"             200 "$(code POST auth/token/renew-self "$tok")"

  expect "sin token: lectura rechazada"              403 "$(code GET "secret/data/$app/database")"
  expect "token invalido: lectura rechazada"         403 "$(code GET "secret/data/$app/database" "token-falso-de-prueba")"
  expect "login con secret_id incorrecto rechazado"  400 "$(code POST auth/approle/login "" "{\"role_id\":\"$rid\",\"secret_id\":\"00000000-0000-0000-0000-000000000000\"}")"

  # Tras revocar su token, deja de funcionar
  expect "revoke-self funciona"                      204 "$(code POST auth/token/revoke-self "$tok")"
  expect "token revocado ya no lee"                  403 "$(code GET "secret/data/$app/database" "$tok")"
}

test_app g1-control-financiero g12-lexflow
test_app g12-lexflow g1-control-financiero

# Cruce de credenciales: el role_id de G1 con un secret_id de G12 no debe funcionar
echo "== Aislamiento entre sistemas =="
rid1="$(bao read -field=role_id auth/approle/role/g1-control-financiero/role-id)"
sid12="$(bao write -field=secret_id auth/approle/role/g12-lexflow/secret-id num_uses=1 ttl=5m)"
expect "role_id de G1 + secret_id de G12 rechazado" 400 "$(code POST auth/approle/login "" "{\"role_id\":\"$rid1\",\"secret_id\":\"$sid12\"}")"

printf '%s' "$sid12" | bao write auth/approle/role/g12-lexflow/secret-id/destroy secret_id=- >/dev/null
rid12="$(bao read -field=role_id auth/approle/role/g12-lexflow/role-id)"
sid1="$(bao write -field=secret_id auth/approle/role/g1-control-financiero/secret-id num_uses=1 ttl=5m)"
expect "role_id de G12 + secret_id de G1 rechazado" 400 "$(code POST auth/approle/login "" "{\"role_id\":\"$rid12\",\"secret_id\":\"$sid1\"}")"
printf '%s' "$sid1" | bao write auth/approle/role/g1-control-financiero/secret-id/destroy secret_id=- >/dev/null
echo "== Politica admin-secretos =="
adm="$(bao token create -policy=admin-secretos -ttl=5m -field=token 2>/dev/null || true)"
if [[ -z $adm ]]; then
  die "No se pudo crear el token de prueba"
else
  expect "admin escribe un secreto"                  200 "$(code POST secret/data/_prueba-admin/probe "$adm" '{"data":{"k":"v"}}')"
  expect "admin lee ese secreto"                     200 "$(code GET secret/data/_prueba-admin/probe "$adm")"
  expect "admin lee secretos de G1"                  200 "$(code GET secret/data/g1-control-financiero/database "$adm")"
  expect "admin NO purga el secreto de prueba"     403 "$(code DELETE secret/metadata/_prueba-admin/probe "$adm")"
  expect "admin admite borrado reversible" 204 "$(code DELETE secret/data/_prueba-admin/probe "$adm")"
  expect "admin NO destruye versiones" 403 "$(code POST secret/destroy/_prueba-admin/probe "$adm" '{"versions":[1]}')"
  for group in g1-control-financiero g12-lexflow; do
    expect "admin NO modifica el rol $group" 403 "$(code POST "auth/approle/role/$group" "$adm" '{}')"
    expect "admin consulta role_id $group" 200 "$(code GET "auth/approle/role/$group/role-id" "$adm")"
  done
  expect "admin NO puede sellar la boveda"           403 "$(code PUT sys/seal "$adm")"
  expect "admin NO accede a sys/raw"                 403 "$(code GET sys/raw/core/keyring "$adm")"
  expect "admin NO modifica politicas"               403 "$(code PUT sys/policies/acl/g1-control-financiero "$adm" '{"policy":"path \"*\" {capabilities=[\"sudo\"]}"}')"
  expect "admin NO deshabilita la auditoria"         403 "$(code DELETE sys/audit/to-file "$adm")"
  expect "admin NO crea tokens root"                 403 "$(code POST auth/token/create "$adm" '{"policies":["root"]}')"
  expect "revoca token administrativo" 204 "$(code POST auth/token/revoke-self "$adm")"
fi

echo "Resultado: $PASS correctas, $FAIL con fallo"
[[ $FAIL -eq 0 ]]
