#!/usr/bin/env bash
# Inicia el servicio openbao (systemd) y comprueba que responde.
# Uso: ./scripts/start.sh
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

need_cmd systemctl
systemctl cat openbao >/dev/null 2>&1 || die "El servicio openbao no existe. Ejecute primero: sudo ./scripts/install.sh"

if systemctl is-active --quiet openbao; then
  ok "El servicio ya estaba activo."
else
  info "Iniciando openbao.service"
  if ! as_root systemctl start openbao; then
    err "No se pudo iniciar. Ultimas lineas del registro:"
    as_root journalctl -u openbao -n 25 --no-pager >&2 || true
    exit 1
  fi
fi

info "Esperando respuesta de $BAO_ADDR (maximo 30 s)"
state="unreachable"
for _ in $(seq 1 30); do
  state="$(vault_state)"
  [[ $state != unreachable ]] && break
  sleep 1
done

case "$state" in
  uninitialized) ok "Servicio activo. La boveda NO esta inicializada -> ./scripts/init-vault.sh" ;;
  sealed)        ok "Servicio activo. La boveda esta SELLADA -> ./scripts/unseal.sh" ;;
  unsealed)      ok "Servicio activo y boveda DESBLOQUEADA." ;;
  unreachable)
    err "El servicio esta activo pero $BAO_ADDR no responde."
    err "Revise BAO_ADDR/BAO_CACERT (.env) y: sudo journalctl -u openbao -n 50"
    exit 1 ;;
  *) warn "Respuesta inesperada de la API (estado: $state)." ;;
esac
echo "Interfaz web: ${BAO_ADDR}/ui/"
