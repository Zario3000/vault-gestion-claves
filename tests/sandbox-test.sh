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
# Requisitos: bao, ss, Node >= 18, Python 3, curl y openssl.
# Uso: ./tests/sandbox-test.sh [--tls]
set -Eeuo pipefail
umask 077
for key in "${!BAO_@}" "${!VAULT_@}"; do
  [[ $key == BAO_BIN ]] || unset "$key"
done
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy NODE_OPTIONS NODE_EXTRA_CA_CERTS
unset CURL_HOME XDG_CONFIG_HOME SSL_CERT_FILE SSL_CERT_DIR CURL_CA_BUNDLE BASH_ENV
export BAO_TEST_ISOLATED=1
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE=wsl; [[ ${1:-} == "--tls" ]] && PROFILE=server
BAO="${BAO_BIN:-$(command -v bao || true)}"
[[ -x $BAO ]] || { echo "No se encuentra 'bao'. Instale OpenBao o defina BAO_BIN." >&2; exit 1; }

BAO="$(realpath -e "$BAO")"
T="$(mktemp -d /tmp/p4-test.XXXXXXXX)"
export HOME="$T"
PORT=18200; CPORT=18201
SERVER_PID=""
cleanup() {
  if [[ -n $SERVER_PID ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" || exit 1
    wait "$SERVER_PID" || true
  fi
  rm -rf -- "${T:?}" || exit 1
  echo "(sandbox eliminado)"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
for cmd in ss python3 node curl openssl; do
  command -v "$cmd" >/dev/null || { echo "Falta $cmd"; exit 1; }
done
listeners="$(ss -H -ltn 'sport = :18200 or sport = :18201')"
[[ -z $listeners ]] || { echo "Puertos ocupados"; exit 1; }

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

# No iniciar si la plantilla deja rutas persistentes o direcciones reales.
python3 - "$T" "$ROOT/examples/demo-secrets" "$PROFILE" <<'PY'
import json, pathlib, re, sys
temp = pathlib.Path(sys.argv[1])
for group in ("g1", "g12"):
    for kind in ("database", "app"):
        fixture = pathlib.Path(sys.argv[2]) / f"{group}-{kind}.json"
        data = json.loads(fixture.read_text())
        fields = ("db_password",) if kind == "database" else ("jwt_secret", "api_key_externa")
        if fixture.is_symlink() or not data["DEMO"].startswith("DATOS FICTICIOS") or not all(
                data[field].startswith(f"FICTICIO-{group}-") for field in fields):
            sys.exit("Datos de prueba no validos")
config = (temp / "openbao.hcl").read_text()
protocol = "https" if sys.argv[3] == "server" else "http"
expected = {
    "path": str(temp / "data"),
    "file_path": str(temp / "audit/audit.log"),
    "address": "127.0.0.1:18200",
    "cluster_address": "127.0.0.1:18201",
    "api_addr": f"{protocol}://127.0.0.1:18200",
    "cluster_addr": f"{protocol}://127.0.0.1:18201",
}
if protocol == "https":
    expected.update(tls_cert_file=str(temp / "tls/server.crt"),
                    tls_key_file=str(temp / "tls/server.key"))
entries = re.findall(r'^\s*(path|file_path|tls_cert_file|tls_key_file|address|cluster_address|api_addr|cluster_addr)\s*=\s*"([^"]+)"', config, re.M)
if len(entries) != len(expected) or dict(entries) != expected:
    sys.exit("Configuracion fuera del sandbox")
PY

if [[ $PROFILE == server ]]; then
  export NODE_EXTRA_CA_CERTS="$T/tls/server.crt"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -sha256 -days 1 \
    -keyout "$T/tls/server.key" -out "$T/tls/server.crt" -subj "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" 2>/dev/null
  export BAO_ADDR="https://127.0.0.1:$PORT" BAO_CACERT="$T/tls/server.crt"
else
  export BAO_ADDR="http://127.0.0.1:$PORT"
fi
export BAO_CREDS_DIR="$T/creds"

check_test_server() {
  ss -H -ltnp "sport = :$PORT" | grep -F "pid=$SERVER_PID," >/dev/null
}

unseal_test() {
  printf '{"key":"%s"}' "$UNSEAL_KEY" |
    curl -q -fsS ${BAO_CACERT:+--cacert "$BAO_CACERT"} --data-binary @- "$BAO_ADDR/v1/sys/unseal" >/dev/null
  [[ $(vault_state) == unsealed ]]
}

# shellcheck source=../scripts/lib/common.sh
source "$ROOT/scripts/lib/common.sh"
readonly BAO_ADDR
start_server() {
  env -u BAO_TOKEN "$BAO" server -config="$T/openbao.hcl" >"$T/server.log" 2>&1 &
  SERVER_PID=$!
  for _ in $(seq 1 30); do
    if check_test_server && curl -q -fs ${BAO_CACERT:+--cacert "$BAO_CACERT"} "$BAO_ADDR/v1/sys/seal-status" >/dev/null 2>&1; then return 0; fi
    kill -0 "$SERVER_PID" 2>/dev/null || { echo "El servidor no arranco:";  exit 1; }
    sleep 1
  done
  echo "Tiempo agotado esperando al servidor";  exit 1
}

echo "### [1/6] Arranque con config/openbao.$PROFILE.hcl ($BAO_ADDR)"
"$BAO" version
start_server
if grep -Eq '\[(WARN|ERROR)\]' "$T/server.log"; then echo "FALLA: el servidor emitio avisos/errores al arrancar con la config del repo"; exit 1; fi
echo "OK: arranque sin avisos ni errores (la config del repo es valida para esta version)"
state="$(vault_state)"
if [[ $state != uninitialized ]]; then
  die "FALLA: se esperaba una boveda sin inicializar, estado $state"
fi
echo "OK: arranca SIN inicializar (no hay auto-inicializacion)"

echo "### [2/6] Inicializacion (1 clave, solo para la prueba)"
out="$("$BAO" operator init -key-shares=1 -key-threshold=1)"
UNSEAL_KEY="$(awk '/Unseal Key 1:/{print $NF}' <<<"$out")"
export BAO_TOKEN; BAO_TOKEN="$(awk '/Initial Root Token:/{print $NF}' <<<"$out")"
[[ -n $UNSEAL_KEY && -n $BAO_TOKEN ]]
unset out
unseal_test
echo "OK: boveda inicializada y desbloqueada"

echo "### [3/6] setup-vault.sh --demo"
"$ROOT/scripts/setup-vault.sh" --demo --yes

echo "### [3b] setup-vault.sh de nuevo (idempotencia)"
"$ROOT/scripts/setup-vault.sh" --demo --yes
for group in g1-control-financiero g12-lexflow; do
  for name in app database; do
    [[ $(bao read -field=current_version "secret/metadata/$group/$name") == 1 ]]
  done
done

echo "### [4/6] tests/test-access.sh"
# shellcheck source=test-access.sh
source "$ROOT/tests/test-access.sh"
check_test_server
python3 "$ROOT/tests/transit.py"

echo "### [5/6] Credenciales y clientes"
ROOT_TOKEN="$BAO_TOKEN"
for group in g1-control-financiero g12-lexflow; do
  BAO_TOKEN="$(bao token create -policy=admin-secretos -ttl=5m -field=token)"
  "$ROOT/scripts/approle-credentials.sh" "$group"
  file="$T/creds/$group.env"
  [[ $(bao kv get -mount=secret -field=app_port "$group/app") == "$(app_port "$group")" ]]
  if [[ $group == g1-control-financiero ]]; then
    BACKUP_DIR="$T/backup" "$ROOT/scripts/backup.sh"
    snapshots=("$T/backup/"*.snap)
    [[ -s ${snapshots[0]} && $(stat -c %a "${snapshots[0]}") == 600 ]]
  fi
  [[ $(stat -c %a "$T/creds") == 700 && $(stat -c %a "$file") == 600 ]]
  env -u BAO_TOKEN "$ROOT/examples/curl/read-secret.sh" "$file" app
  env -u BAO_TOKEN python3 "$ROOT/examples/python/openbao_client.py" "$file" database
  env -u BAO_TOKEN node "$ROOT/examples/node/openbao-client.js" "$file" app
  if [[ $PROFILE == server ]]; then
    env -u BAO_TOKEN python3 "$ROOT/tests/load.py" "$file" "$SERVER_PID"
  fi
  accessor="$(bao list -format=json "auth/approle/role/$group/secret-id" |
    python3 -c 'import json,sys; a,=json.load(sys.stdin); print(a)')"
  bao write "auth/approle/role/$group/secret-id-accessor/destroy" secret_id_accessor="$accessor" >/dev/null
  rm -- "$file"
  [[ $(code POST auth/token/revoke-self "$BAO_TOKEN") == 204 ]]
  BAO_TOKEN="$ROOT_TOKEN"
done

if [[ $PROFILE == server ]]; then
  check_test_server
  "$ROOT/scripts/approle-credentials.sh" backup
  mv "$T/creds/p4-backup.env" "$T/creds/approle.env"
  env -u BAO_TOKEN CREDENTIALS_DIRECTORY="$T/creds" BACKUP_DIR="$T/timer" \
    "$ROOT/scripts/backup.sh" --scheduled
  (cd "$T/timer" && sha256sum --check ./*.sha256)
  accessor="$(bao list -format=json auth/approle/role/p4-backup/secret-id |
    python3 -c 'import json,sys; a,=json.load(sys.stdin); print(a)')"
  bao write auth/approle/role/p4-backup/secret-id-accessor/destroy secret_id_accessor="$accessor" >/dev/null
  rm -- "$T/creds/approle.env"
  echo "OK: copia con identidad exclusiva del timer"
fi

echo "### [6/6] Persistencia Raft tras reinicio"
kill "$SERVER_PID"; wait "$SERVER_PID" 2>/dev/null || true; SERVER_PID=""
start_server
state="$(vault_state)"
if [[ $state != sealed ]]; then
  die "FALLA: se esperaba una boveda sellada, estado $state"
fi
echo "OK: tras reiniciar queda SELLADA"
unseal_test
"$BAO" kv get -mount=secret -field=app_port g12-lexflow/app | grep -x 3012 >/dev/null
echo "OK: los secretos persisten (G12 app_port=3012)"
ui_html="$(curl -q -fsS ${BAO_CACERT:+--cacert "$BAO_CACERT"} "$BAO_ADDR/ui/")"
if grep -qi 'openbao' <<<"$ui_html"; then echo "OK: la interfaz web responde en /ui/"; else echo "FALLA: /ui/ no devolvio la interfaz"; exit 1; fi
# Restauracion exclusivamente en esta instancia y con su propia copia.
check_test_server
[[ $BAO_ADDR == *://127.0.0.1:18200 && $T == /tmp/p4-test.* && -d $T/data ]]
BACKUP_DIR="$T/restore" "$ROOT/scripts/backup.sh"
copies=("$T/restore/"*.snap)
[[ ${#copies[@]} == 1 && -s ${copies[0]} ]]
(cd "$T/restore" && sha256sum --check ./*.sha256)
bao kv put -mount=secret _prueba-admin/restore estado=posterior >/dev/null
[[ $(bao kv get -mount=secret -field=estado _prueba-admin/restore) == posterior ]]
check_test_server
bao operator raft snapshot restore "${copies[0]}"
for _ in $(seq 1 45); do
  if [[ $(vault_state) == sealed ]]; then unseal_test; fi
  if bao kv get -mount=secret -field=app_port g12-lexflow/app 2>/dev/null | grep -x 3012 >/dev/null &&
     [[ $(api_curl -H @<(printf 'X-Vault-Token: %s\n' "$BAO_TOKEN") -o /dev/null -w '%{http_code}' "$BAO_ADDR/v1/secret/data/_prueba-admin/restore") == 404 ]]; then
    break
  fi
  sleep 1
done
check_test_server
[[ $(api_curl -H @<(printf 'X-Vault-Token: %s\n' "$BAO_TOKEN") -o /dev/null -w '%{http_code}' "$BAO_ADDR/v1/secret/data/_prueba-admin/restore") == 404 ]]
for group in g1-control-financiero g12-lexflow; do
  [[ $(bao kv get -mount=secret -field=app_port "$group/app") == "$(app_port "$group")" ]]
  [[ $(bao read -field=latest_version "transit/keys/$group") == 2 ]]
done
echo "OK: restauracion Raft y versiones Transit"
[[ -s $T/audit/audit.log ]]
echo "OK: el registro de auditoria contiene eventos"
# La auditoria NO debe contener secretos en claro (usan HMAC)
python3 - "$T/audit/audit.log" <<'PY'
import sys
with open(sys.argv[1], encoding="utf8") as log:
    if any("FICTICIO-g" in line for line in log):
        sys.exit("FALLA: valor de demo visible en auditoria")
PY

cleanup
trap - EXIT
[[ ! -e $T ]]
listeners="$(ss -H -ltn 'sport = :18200 or sport = :18201')"
[[ -z $listeners ]] || die "Quedaron puertos de prueba ocupados"
echo "OK: sin directorio temporal ni listeners del sandbox"
echo "SANDBOX COMPLETADO CON EXITO"
