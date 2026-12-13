#!/usr/bin/env bash
# Muestra el estado del servicio y de la boveda. No modifica nada.
# Codigos de salida: 0 desbloqueada | 1 servicio caido | 2 sellada o sin inicializar
# Uso: ./scripts/status.sh
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

echo "== Servicio systemd =="
if command -v systemctl >/dev/null 2>&1 && systemctl cat openbao >/dev/null 2>&1; then
  printf '  activo:      %s\n' "$(systemctl is-active openbao || true)"
  printf '  habilitado:  %s\n' "$(systemctl is-enabled openbao 2>/dev/null || true)"
else
  echo "  openbao.service no esta instalado"
fi

echo "== Binario =="
if command -v bao >/dev/null 2>&1; then echo "  $(bao version)"; else echo "  bao no encontrado en PATH"; fi

echo "== Puerto 8200 =="
if command -v ss >/dev/null 2>&1; then
  ss -ltn 2>/dev/null | awk 'NR==1 || /:8200 /' | sed 's/^/  /'
  if ss -ltn 2>/dev/null | awk '/:8200 /{print $4}' | grep -qE '^(0\.0\.0\.0|\*|\[::\]):8200$'; then
    warn "OpenBao escucha en TODAS las interfaces. Revise config/openbao.*.hcl (debe ser 127.0.0.1)."
  fi
fi

echo "== Boveda ($BAO_ADDR) =="
state="$(vault_state)"
case "$state" in
  unreachable)   echo "  NO RESPONDE  -> ./scripts/start.sh"; exit 1 ;;
  uninitialized) echo "  SIN INICIALIZAR -> ./scripts/init-vault.sh"; exit 2 ;;
  sealed)        echo "  SELLADA -> ./scripts/unseal.sh"; exit 2 ;;
  unsealed)      echo "  DESBLOQUEADA y operativa" ;;
  *)             echo "  estado desconocido"; exit 1 ;;
esac

# Datos publicos de /sys/seal-status (no requieren token)
api_curl "$BAO_ADDR/v1/sys/seal-status" | tr -d '{}' | tr ',' '\n' \
  | grep -E '"(version|storage_type|t|n)"' \
  | sed -e 's/"t":/  claves necesarias (umbral): /' -e 's/"n":/  claves totales:            /' \
        -e 's/"version":"\(.*\)"/  version:                    \1/' -e 's/"storage_type":"\(.*\)"/  almacenamiento:             \1/'
echo "  Interfaz web: ${BAO_ADDR}/ui/"
