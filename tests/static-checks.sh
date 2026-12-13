#!/usr/bin/env bash
# Comprobaciones estaticas del repositorio. NO requieren OpenBao ni root.
#   - sintaxis de los scripts (y shellcheck si esta instalado)
#   - permisos y practicas inseguras
#   - ausencia de secretos reales en el repositorio
#   - configuracion y politicas coherentes con las decisiones del proyecto
# Uso: ./tests/static-checks.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1
cd "$ROOT" || exit 1
PASS=0; FAIL=0
t() { # t "descripcion" comando...
  local d="$1"; shift
  if "$@" >/dev/null 2>&1; then printf '  [ OK ] %s\n' "$d"; PASS=$((PASS+1)); else printf '  [FALLA] %s\n' "$d"; FAIL=$((FAIL+1)); fi
}
git_executable() {
  git ls-files -s -- "$1" | grep '^100755 ' >/dev/null
}
demo_markers() {
  local file
  for file in examples/demo-secrets/*.json; do
    grep -q FICTICIO "$file" || return 1
  done
}
no_tracked_ignored() {
  local ignored
  ignored="$(git ls-files -ci --exclude-standard)" || return 1
  [[ -z $ignored ]]
}
sandbox_rejects() {
  local status=0
  env BAO_TEST_ISOLATED=1 BAO_ADDR="$1" bash scripts/lib/common.sh || status=$?
  [[ $status == 1 ]]
}

echo "== Scripts =="
for f in scripts/*.sh scripts/lib/*.sh tests/*.sh examples/curl/*.sh; do
  t "sintaxis bash: $f" bash -n "$f"
done
python_cmd=python3
command -v python3 >/dev/null || python_cmd=python
t "python: sintaxis de openbao_client.py" "$python_cmd" -c "import ast,sys; ast.parse(open('examples/python/openbao_client.py').read())"
if command -v shellcheck >/dev/null; then
  if shellcheck -x -P SCRIPTDIR scripts/*.sh scripts/lib/*.sh tests/*.sh examples/curl/*.sh; then
    echo "  [ OK ] shellcheck"
    PASS=$((PASS+1))
  else
    echo "  [FALLA] shellcheck"
    FAIL=$((FAIL+1))
  fi
else
  echo "  [OMITIDO] shellcheck no esta instalado"
fi
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    echo "[OMITIDO] permisos POSIX pendientes en Ubuntu. Se comprueba el indice Git."
    for f in scripts/*.sh tests/*.sh examples/curl/*.sh; do
      t "modo Git 100755: $f" git_executable "$f"
    done ;;
  *)
    for f in scripts/*.sh tests/*.sh examples/curl/*.sh; do
      t "ejecutable: $f" test -x "$f"
    done
    unsafe="$(find . -path ./.git -prune -o \( -type f -o -type d \) -perm /022 -printf '%m %p\n')" || exit 1
    t "sin escritura para grupo u otros en archivos y directorios" test -z "$unsafe"
    if [[ -n $unsafe ]]; then printf '%s\n' "$unsafe"; fi ;;
esac
t "ningun script usa chmod 777/666" bash -c "! grep -rEn --exclude=static-checks.sh 'chmod[[:space:]]+(-R[[:space:]]+)?(0?777|0?666|a\+rwx|o\+w)' scripts tests examples"
t "ningun script usa 'curl -k' / --insecure" bash -c "! grep -rEn 'curl[^|]*(-k[[:space:]]|--insecure)' scripts examples"
t "sin modo dev (bao server -dev)" bash -c "! grep -rEn 'server[[:space:]]+-dev' scripts config examples"
t "sin Docker" bash -c "! grep -rilE '^[^#]*docker' scripts config"

echo "== Correcciones de auditoria (C1-C6) =="
t "C1 install.sh detecta 'instalado' con dpkg-query (estado ii), no con dpkg -s" bash -c "grep -q 'db:Status-Abbrev' scripts/install.sh && ! grep -Eq '^[^#]*dpkg -s openbao' scripts/install.sh"
t "C2 unseal.sh no oculta el aviso de la clave (sin >/dev/null en 'operator unseal')" bash -c "grep -q 'bao operator unseal' scripts/unseal.sh && ! grep -E '^[^#]*bao operator unseal.*>/dev/null' scripts/unseal.sh"
t "C3 README/wsl2-vs-server mencionan localhostForwarding" bash -c "grep -q localhostForwarding README.md && grep -q localhostForwarding docs/wsl2-vs-server.md"
t "C3 ningun documento aconseja usar la IP de WSL como acceso" bash -c "! grep -Ei 'use la IP de .wsl|pruebe .wsl hostname -I. y use' README.md docs/*.md"
t "C4 /etc/openbao queda root:openbao (no openbao:openbao)" bash -c "grep -q 'install -d -o root -g openbao -m 0755 /etc/openbao' scripts/install.sh"
t "C4 openbao.env se corrige a root:openbao 0640" bash -c "grep -q 'chown root:openbao /etc/openbao/openbao.env' scripts/install.sh && grep -q 'chmod 0640 /etc/openbao/openbao.env' scripts/install.sh"
t "C5 README documenta export BAO_ADDR=http://127.0.0.1:8200" grep -q 'export BAO_ADDR=http://127.0.0.1:8200' README.md
t "C5 operaciones.md documenta export BAO_ADDR=http://127.0.0.1:8200" grep -q 'export BAO_ADDR=http://127.0.0.1:8200' docs/operaciones.md
t "C6 apt-get install usa --force-confold" grep -q 'Dpkg::Options::=--force-confold' scripts/install.sh

echo "== Secretos y Git =="
t ".gitignore ignora .env" bash -c "grep -qx '\.env' .gitignore"
t ".gitignore ignora claves y certificados privados" bash -c "grep -q '^\*\.key' .gitignore && grep -q '^\*\.pem' .gitignore"
t ".gitignore ignora snapshots" bash -c "grep -q '^\*\.snap' .gitignore"
t ".env.example existe" test -f .env.example
t ".env.example no contiene token ni claves" bash -c "! grep -Eiq '^[^#]*(TOKEN|UNSEAL|PASSWORD|SECRET_ID)=[^[:space:]]' .env.example"
t "sin tokens reales (hvs./hvb./s.xxxx) en el repo" bash -c "! grep -rIEn '\b(hvs|hvb|hvr)\.[A-Za-z0-9_-]{20,}|\bs\.[A-Za-z0-9]{24}\b' --exclude-dir=.git --exclude=static-checks.sh ."
t "sin claves privadas PEM en el repo" bash -c "! grep -rIl 'BEGIN [A-Z ]*PRIVATE KEY' --exclude-dir=.git --exclude=static-checks.sh ."
t "sin salidas de init (Unseal Key N: / Initial Root Token:) con valores" bash -c "! grep -rIEn '(Unseal Key [0-9]+|Initial Root Token):[[:space:]]+[A-Za-z0-9+/=._-]{20,}' --exclude-dir=.git --exclude=static-checks.sh ."
t "secretos de demo marcados como FICTICIOS" demo_markers
if git rev-parse --git-dir >/dev/null 2>&1; then
  for name in .env .env.__probe g1-control-financiero.env g12-lexflow.env app.env.local app.token ca.key.old tls.p12 backup.snap.gz; do
    t "git ignora $name" git check-ignore -q --no-index "$name"
  done
  t "git permite .env.example" bash -c '! git check-ignore -q --no-index .env.example'
  t "sin archivos rastreados ignorados" no_tracked_ignored
  t "git: no hay archivos sensibles versionados" bash -c "! git ls-files | grep -Eq '(^|/)\.env$|\.(key|pem|snap|token)$'"
fi

echo "== Configuracion =="
for addr in '' http://127.0.0.1:8200 https://127.0.0.1:8200 https://example.invalid:18200; do
  t "sandbox rechaza destino ${addr:-vacio}" sandbox_rejects "$addr"
done
for addr in http://127.0.0.1:18200 https://127.0.0.1:18200; do
  t "sandbox acepta $addr" env BAO_TEST_ISOLATED=1 BAO_ADDR="$addr" bash scripts/lib/common.sh
done
for p in wsl server; do
  c="config/openbao.$p.hcl"
  t "$c: almacenamiento raft" grep -q 'storage "raft"' "$c"
  t "$c: ui = true" grep -Eq '^ui[[:space:]]*=[[:space:]]*true' "$c"
  t "$c: escucha en 127.0.0.1:8200" grep -q 'address[[:space:]]*=[[:space:]]*"127.0.0.1:8200"' "$c"
  t "$c: no escucha en 0.0.0.0" bash -c "! grep -E '^[^#]*0\.0\.0\.0' '$c'"
  t "$c: cluster_addr definido (obligatorio con Raft)" grep -Eq '^cluster_addr' "$c"
  t "$c: auditoria declarativa (audit \"file\")" grep -q '^audit "file"' "$c"
  t "$c: sin campos obsoletos (disable_mlock)" bash -c "! grep -E '^[^#]*disable_mlock' '$c'"
done
t "perfil wsl: HTTP solo con loopback (tls_disable + 127.0.0.1)" bash -c "grep -q 'tls_disable *= *true' config/openbao.wsl.hcl"
t "perfil server: HTTPS (tls_cert_file / tls_key_file) y sin tls_disable" bash -c "grep -q tls_cert_file config/openbao.server.hcl && grep -q tls_key_file config/openbao.server.hcl && ! grep -Eq '^[^#]*tls_disable' config/openbao.server.hcl"
t "drop-in systemd no redefine ExecStart" bash -c "! grep -q '^ExecStart' config/systemd/10-local.conf"

echo "== Politicas =="
t "admin sin purga ni control global de roles" bash -c '! grep -E "secret/destroy/|auth/approle/role/\\*" policies/admin-secretos.hcl'
t "purga separada" grep -q 'path "secret/destroy/' policies/purga-kv.hcl
for pair in "g1-control-financiero:g12-lexflow" "g12-lexflow:g1-control-financiero"; do
  a="${pair%%:*}"; o="${pair##*:}"; f="policies/$a.hcl"
  t "$f: solo menciona rutas propias" bash -c "! grep -E '^[^#]*path' '$f' | grep -v '$a' | grep -q ."
  t "$f: no menciona al otro sistema en rutas" bash -c "! grep -E '^[^#]*path' '$f' | grep -q '$o'"
  t "$f: sin comodines amplios (secret/*, +, sudo, delete, update, create)" bash -c "! grep -E '^[^#]*(\"secret/\*\"|sudo|\"delete\"|\"update\"|\"create\"|\"patch\")' '$f'"
  t "$f: sin acceso a sys/" bash -c "! grep -E '^[^#]*path *\"sys/' '$f'"
done
t "admin-secretos no concede sudo ni sys/raw ni sys/seal" bash -c "! grep -E '^[^#]*(sudo|sys/raw|sys/seal|sys/audit-hash)' policies/admin-secretos.hcl"
t "ninguna politica es 'path \"*\"'" bash -c "! grep -E '^[^#]*path *\"(\*|secret/\*)\"' policies/*.hcl"

echo
echo "Resultado: $PASS correctas, $FAIL con fallo"
[[ $FAIL -eq 0 ]]
