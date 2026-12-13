#!/usr/bin/env bash
# Prueba de extremo a extremo SIN INSTALAR NADA y SIN root.
#
# Levanta una instancia DESECHABLE de OpenBao con un usuario normal:
#   - directorio temporal (se borra al terminar), puerto 18200 (no 8200)
#   - usa las MISMAS configuraciones del repo (config/openbao.<perfil>.hcl),
#     cambiando solo rutas y puertos con sed
#   - inicializa con 1 clave (solo para la prueba), ejecuta setup-vault.sh,
#     tests/test-access.sh y comprueba que los datos sobreviven a un reinicio
#
# Requisito: el binario 'bao' en PATH (o BAO_BIN=/ruta/a/bao).
# Uso: ./tests/sandbox-test.sh [--tls]
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE=wsl; [[ ${1:-} == "--tls" ]] && PROFILE=server
BAO="${BAO_BIN:-$(command -v bao || true)}"
[[ -x $BAO ]] || { echo "No se encuentra 'bao'. Instale OpenBao o defina BAO_BIN." >&2; exit 1; }

T="$(umask 077; mktemp -d)"
PORT=18200; CPORT=18201
SERVER_PID=""
cleanup() {
  [[ -n $SERVER_PID ]] && kill "$SERVER_PID" 2>/dev/null && wait "$SERVER_PID" 2>/dev/null || true
  rm -rf "$T"
  echo "(sandbox eliminado)"
}
trap cleanup EXIT

mkdir -p "$T/data" "$T/tls" "$T/bin" "$T/audit"
ln -s "$BAO" "$T/bin/bao"
export PATH="$T/bin:$PATH"

# Configuracion = la del repo con rutas/puertos de prueba
sed -e "s#/opt/openbao/data#$T/data#g" \
    -e "s#/opt/openbao/tls#$T/tls#g" \
    -e "s#/var/log/openbao#$T/audit#g" \
    -e "s#127.0.0.1:8200#127.0.0.1:$PORT#g" \
    -e "s#127.0.0.1:8201#127.0.0.1:$CPORT#g" \
    "$ROOT/config/openbao.$PROFILE.hcl" > "$T/openbao.hcl"

if [[ $PROFILE == server ]]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -sha256 -days 1 \
    -keyout "$T/tls/server.key" -out "$T/tls/server.crt" -subj "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" 2>/dev/null
  export BAO_ADDR="https://127.0.0.1:$PORT" BAO_CACERT="$T/tls/server.crt"
else
  export BAO_ADDR="http://127.0.0.1:$PORT"
fi
export BAO_CREDS_DIR="$T/creds"

start_server() {
  "$BAO" server -config="$T/openbao.hcl" >"$T/server.log" 2>&1 &
  SERVER_PID=$!
  for _ in $(seq 1 30); do
    curl -s ${BAO_CACERT:+--cacert "$BAO_CACERT"} "$BAO_ADDR/v1/sys/seal-status" >/dev/null 2>&1 && return 0
    kill -0 "$SERVER_PID" 2>/dev/null || { echo "El servidor no arranco:"; cat "$T/server.log"; exit 1; }
    sleep 1
  done
  echo "Tiempo agotado esperando al servidor"; cat "$T/server.log"; exit 1
}

echo "### [1/6] Arranque con config/openbao.$PROFILE.hcl ($BAO_ADDR)"
"$BAO" version
start_server
if grep -E '\[(WARN|ERROR)\]' "$T/server.log"; then echo "FALLA: el servidor emitio avisos/errores al arrancar con la config del repo"; exit 1; fi
echo "OK: arranque sin avisos ni errores (la config del repo es valida para esta version)"
state="$(source "$ROOT/scripts/lib/common.sh"; vault_state)"
[[ $state == uninitialized ]] && echo "OK: arranca SIN inicializar (no hay auto-inicializacion)" || { echo "FALLA: estado $state"; exit 1; }

echo "### [2/6] Inicializacion (1 clave, solo para la prueba)"
out="$("$BAO" operator init -key-shares=1 -key-threshold=1)"
UNSEAL_KEY="$(awk '/Unseal Key 1:/{print $NF}' <<<"$out")"
export BAO_TOKEN; BAO_TOKEN="$(awk '/Initial Root Token:/{print $NF}' <<<"$out")"
"$BAO" operator unseal "$UNSEAL_KEY" >/dev/null
echo "OK: boveda inicializada y desbloqueada"

echo "### [3/6] setup-vault.sh --demo"
"$ROOT/scripts/setup-vault.sh" --demo --yes

echo "### [3b] setup-vault.sh de nuevo (idempotencia)"
"$ROOT/scripts/setup-vault.sh" --demo --yes | grep -E 'ya existe|ya es|ya esta' >/dev/null && echo "OK: segunda ejecucion no sobrescribe"

echo "### [4/6] tests/test-access.sh"
"$ROOT/tests/test-access.sh"

echo "### [5/6] Credenciales AppRole y ejemplos de integracion"
"$ROOT/scripts/approle-credentials.sh" g1
"$ROOT/scripts/approle-credentials.sh" g12
[[ "$(stat -c %a "$T/creds/g1-control-financiero.env")" == 600 ]] && echo "OK: credenciales con modo 600"
[[ "$(stat -c %a "$T/creds")" == 700 ]] && echo "OK: directorio de credenciales con modo 700"
resp="$("$ROOT/examples/curl/read-secret.sh" "$T/creds/g1-control-financiero.env" app)"
grep -q '"app_port":"3001"' <<<"$resp" && echo "OK: ejemplo curl (G1) leyo app_port=3001 por la API HTTP"
python3 "$ROOT/examples/python/openbao_client.py" "$T/creds/g12-lexflow.env" database
if command -v node >/dev/null; then node "$ROOT/examples/node/openbao-client.js" "$T/creds/g12-lexflow.env" app; else echo "(node no instalado: ejemplo Node omitido)"; fi

echo "### [6/6] Persistencia Raft tras reinicio"
kill "$SERVER_PID"; wait "$SERVER_PID" 2>/dev/null || true; SERVER_PID=""
start_server
state="$(source "$ROOT/scripts/lib/common.sh"; vault_state)"
[[ $state == sealed ]] && echo "OK: tras reiniciar queda SELLADA" || { echo "FALLA: estado $state"; exit 1; }
"$BAO" operator unseal "$UNSEAL_KEY" >/dev/null
"$BAO" kv get -mount=secret -field=app_port g12-lexflow/app | grep -qx 3012 && echo "OK: los secretos persisten (G12 app_port=3012)"
ui_html="$(curl -sL ${BAO_CACERT:+--cacert "$BAO_CACERT"} "$BAO_ADDR/ui/")"
if grep -qi 'openbao' <<<"$ui_html"; then echo "OK: la interfaz web responde en /ui/"; else echo "FALLA: /ui/ no devolvio la interfaz"; exit 1; fi
"$BAO" operator raft snapshot save "$T/test.snap" >/dev/null && [[ -s $T/test.snap ]] && echo "OK: snapshot Raft generado"
[[ -s $T/audit/audit.log ]] && echo "OK: el registro de auditoria contiene eventos"
# La auditoria NO debe contener secretos en claro (usan HMAC)
if grep -q 'FICTICIO-g1-jwt-secret' "$T/audit/audit.log"; then echo "FALLA: valor secreto en claro en la auditoria"; exit 1; else echo "OK: ningun valor secreto aparece en claro en la auditoria"; fi

echo
echo "SANDBOX COMPLETADO CON EXITO"
