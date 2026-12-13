#!/usr/bin/env bash
# Inicializa la boveda de forma INTERACTIVA. Se ejecuta UNA sola vez.
#
# Garantias de seguridad:
#   - Las claves de desbloqueo y el root token se muestran UNA vez en la
#     terminal. Este script no las escribe en ningun archivo, no las pasa
#     como argumentos y no las registra.
#   - Se niega a ejecutarse si la salida esta redirigida (> archivo, | tee).
#   - Si la boveda ya esta inicializada, no hace nada.
#
# Uso: ./scripts/init-vault.sh
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

need_cmd bao "Instale OpenBao con ./scripts/install.sh"
[[ -t 0 && -t 1 ]] || die "Este script debe ejecutarse en una terminal interactiva sin redirigir la salida."

state="$(vault_state)"
case "$state" in
  unreachable)   die "No se puede contactar $BAO_ADDR. Ejecute ./scripts/start.sh" ;;
  sealed|unsealed) die "La boveda YA esta inicializada. No se realiza ninguna accion." ;;
  uninitialized) ;;
  *) die "Estado desconocido ($state)." ;;
esac

cat <<'EOF'

INICIALIZACION DE LA BOVEDA
Se generaran N "claves de desbloqueo" (Shamir) y un "root token".
 - Se necesitan K de las N claves para desbloquear la boveda.
 - Si pierde mas de N-K claves, los datos son IRRECUPERABLES.
 - Guarde cada clave en un lugar distinto (gestor de contrasenas cifrado,
   personas distintas). Nunca en el repositorio ni en archivos de texto sin cifrar.
EOF

read -r -p "Numero de claves N [5]: " shares; shares="${shares:-5}"
read -r -p "Umbral K para desbloquear [3]: " threshold; threshold="${threshold:-3}"
[[ $shares =~ ^[0-9]+$ && $threshold =~ ^[0-9]+$ ]] || die "N y K deben ser numeros enteros."
(( shares >= 1 && shares <= 10 )) || die "N debe estar entre 1 y 10."
(( threshold >= 1 && threshold <= shares )) || die "K debe estar entre 1 y N."
if (( threshold == 1 )); then
  warn "K=1: una sola clave desbloquea la boveda. Solo aceptable en laboratorio."
fi

echo
read -r -p "Escriba INICIALIZAR para continuar: " answer
[[ $answer == "INICIALIZAR" ]] || { info "Cancelado."; exit 0; }

echo
echo "==================== COPIE ESTOS DATOS AHORA ===================="
bao operator init -key-shares="$shares" -key-threshold="$threshold"
echo "================================================================="
echo
echo "Estos datos NO se volveran a mostrar y NO se guardaron en ningun archivo."
read -r -p "Cuando los haya guardado de forma segura, presione Enter para limpiar la pantalla..." _
# Limpia pantalla y buffer de desplazamiento para no dejar claves a la vista
printf '\033[3J\033[H\033[2J' || true
ok "Boveda inicializada."

if confirm "¿Desbloquear ahora (se pediran las claves, entrada oculta)?"; then
  exec "$SCRIPT_DIR/unseal.sh"
fi
echo "Siguiente paso: ./scripts/unseal.sh y luego ./scripts/setup-vault.sh --demo"
