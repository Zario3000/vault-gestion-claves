#!/usr/bin/env bash
# Desbloquea la boveda pidiendo cada clave por teclado (entrada oculta).
# Las claves no se pasan como argumento (no aparecen en 'ps' ni en el historial).
# Uso: ./scripts/unseal.sh
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

need_cmd bao
[[ -t 0 ]] || die "Se necesita una terminal interactiva."

state="$(vault_state)"
case "$state" in
  unreachable)   die "No se puede contactar $BAO_ADDR. Ejecute ./scripts/start.sh" ;;
  uninitialized) die "La boveda no esta inicializada. Ejecute ./scripts/init-vault.sh" ;;
  unsealed)      ok "La boveda ya esta desbloqueada."; exit 0 ;;
esac

threshold="$(api_curl "$BAO_ADDR/v1/sys/seal-status" | sed -n 's/.*"t":\([0-9]*\).*/\1/p')"
info "Se necesitan ${threshold:-?} claves. Cada una se pide con entrada oculta."

# 'bao operator unseal' sin argumento pide la clave con entrada oculta. NO se redirige
# su salida: el aviso "Unseal Key (will be hidden):" sale por stdout y quedaria invisible.
# La tabla de progreso que imprime no contiene secretos.
for _ in $(seq 1 "${threshold:-10}"); do
  bao operator unseal
  [[ "$(vault_state)" == "unsealed" ]] && break
done

if [[ "$(vault_state)" == "unsealed" ]]; then
  ok "Boveda desbloqueada."
else
  die "La boveda sigue sellada. Verifique las claves e intente de nuevo."
fi
