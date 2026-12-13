#!/usr/bin/env bash
# Configura una boveda ya inicializada y desbloqueada:
#   1. Motor de secretos KV v2 en secret/
#   2. Politicas: g1-control-financiero, g12-lexflow, admin-secretos y purga-kv
#   3. Autenticacion AppRole (un rol por sistema, con su politica)
#   4. Verifica que la auditoria (definida en openbao.hcl) este activa
#   5. (opcional, --demo) secretos de demostracion FICTICIOS
#
# Es idempotente: se puede repetir sin perder datos. No sobrescribe
# secretos que ya existan y no elimina nada.
#
# El token (root o con permisos equivalentes) se toma de BAO_TOKEN o se pide
# por teclado con entrada oculta. No se guarda.
#
# Uso: ./scripts/setup-vault.sh [--demo]
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

DEMO=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --demo) DEMO=1 ;;
    -y|--yes) ;;  # aceptado por compatibilidad; este script no pide confirmaciones
    -h|--help) sed -n '2,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "Opcion desconocida: $1" ;;
  esac
  shift
done

need_cmd bao
require_unsealed
require_token

# Verifica que el token funcione antes de cambiar nada
bao token lookup >/dev/null 2>&1 || die "El token no es valido para $BAO_ADDR."

# ---- 1. KV v2 ----
info "Motor de secretos KV v2 en secret/"
if mount_type="$(bao read -field=type sys/mounts/secret 2>/dev/null)"; then
  # Ya existe un motor en secret/: debe ser kv con options.version = 2
  if [[ $mount_type == kv ]] && bao read -format=json sys/mounts/secret | tr -d ' \n' | grep -q '"options":{[^}]*"version":"2"'; then
    ok "secret/ ya es KV v2"
  else
    die "secret/ existe pero NO es KV v2 (tipo: $mount_type). No se modifica para no perder datos. Revise: bao secrets list -detailed"
  fi
else
  bao secrets enable -path=secret -version=2 kv >/dev/null
  ok "KV v2 habilitado en secret/"
fi

# ---- 2. Politicas ----
info "Politicas"
APPS=(g1-control-financiero g12-lexflow)
for p in "${APPS[@]}" admin-secretos purga-kv; do
  bao policy write "$p" "$REPO_ROOT/policies/$p.hcl" >/dev/null
  ok "politica $p"
done

# ---- 3. AppRole ----
info "Autenticacion AppRole"
if bao auth list -format=json | grep -q '"approle/"'; then
  ok "approle/ ya esta habilitado"
else
  bao auth enable approle >/dev/null
  ok "approle/ habilitado"
fi
for app in "${APPS[@]}"; do
  # Un rol por sistema, ligado a SU politica. Tokens de corta vida.
  bao write "auth/approle/role/$app" \
    token_policies="$app" \
    token_ttl=1h token_max_ttl=4h \
    secret_id_ttl=720h secret_id_num_uses=0 \
    bind_secret_id=true >/dev/null
  ok "rol $app  (politica $app, token 1h/max 4h, puerto del sistema: $(app_port "$app"))"
done

# ---- 4. Auditoria (declarativa: se define en el archivo de configuracion) ----
info "Auditoria"
if bao audit list 2>/dev/null | grep -q '^to-file/'; then
  ok "dispositivo de auditoria to-file/ activo (definido en openbao.hcl)"
else
  warn "No hay dispositivo de auditoria activo. En OpenBao 2.7 se define en /etc/openbao/openbao.hcl (bloque audit)."
  die "Reinstale la configuracion con install.sh o revise config/openbao.*.hcl y reinicie el servicio."
fi

# ---- 5. Secretos de demostracion ----
if [[ $DEMO -eq 1 ]]; then
  info "Secretos de demostracion (FICTICIOS)"
  seed() { # seed <app> <nombre> <archivo>
    if bao kv get -mount=secret "$1/$2" >/dev/null 2>&1; then
      ok "secret/$1/$2 ya existe (no se sobrescribe)"
    else
      bao kv put -cas=0 -mount=secret "$1/$2" @"$REPO_ROOT/examples/demo-secrets/$3" >/dev/null
      ok "secret/$1/$2 creado"
    fi
  }
  seed g1-control-financiero database g1-database.json
  seed g1-control-financiero app      g1-app.json
  seed g12-lexflow           database g12-database.json
  seed g12-lexflow           app      g12-app.json
fi

echo
ok "Configuracion terminada."
echo "Siguiente: ./scripts/approle-credentials.sh g1   (y g12)  y  ./tests/test-access.sh"
