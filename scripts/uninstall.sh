#!/usr/bin/env bash
# Desinstala OpenBao. Por DEFECTO CONSERVA los datos (/opt/openbao/data),
# la configuracion y el registro de auditoria, de modo que una reinstalacion
# recupera la boveda (con las mismas claves de desbloqueo).
#
# Uso:
#   ./scripts/uninstall.sh --dry-run
#   sudo ./scripts/uninstall.sh                  # detiene y quita el paquete; conserva datos
#   sudo ./scripts/uninstall.sh --remove-repo    # ademas quita el repositorio APT y su clave
#   sudo ./scripts/uninstall.sh --purge-data     # ademas BORRA DATOS (irreversible; pide confirmacion escrita)
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

DRY_RUN=0; REMOVE_REPO=0; PURGE=0; ASSUME_YES=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY_RUN=1 ;;
    --remove-repo) REMOVE_REPO=1 ;;
    --purge-data) PURGE=1 ;;
    -y|--yes) ASSUME_YES=1 ;;
    -h|--help) sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "Opcion desconocida: $a" ;;
  esac
done

run() { printf '  + %s\n' "$*"; [[ $DRY_RUN -eq 1 ]] || "$@"; }

cat <<EOF

Plan de desinstalacion$([[ $DRY_RUN -eq 1 ]] && echo " (SIMULACION)")
  - systemctl stop / disable openbao
  - apt-get remove openbao        (conserva /etc/openbao y /opt/openbao)
  - eliminar el drop-in /etc/systemd/system/openbao.service.d/10-local.conf
$([[ $REMOVE_REPO -eq 1 ]] && echo "  - eliminar /etc/apt/sources.list.d/openbao.sources y /usr/share/keyrings/openbao-archive-keyring.gpg")
$([[ $PURGE -eq 1 ]] && echo "  - BORRAR /opt/openbao, /etc/openbao y /var/log/openbao  (¡IRREVERSIBLE!)")
$([[ $PURGE -eq 0 ]] && echo "  - Los datos de la boveda NO se borran.")

EOF

if [[ $DRY_RUN -eq 0 ]]; then
  [[ $EUID -eq 0 ]] || die "Ejecute con sudo."
  confirm "¿Continuar?" || { info "Cancelado."; exit 0; }
  if [[ $PURGE -eq 1 ]]; then
    warn "Se borraran TODOS los secretos y las claves de la boveda. Sin las claves y sin un snapshot no hay recuperacion."
    read -r -p "Escriba BORRAR-DATOS para confirmar: " ans
    [[ $ans == "BORRAR-DATOS" ]] || { info "Cancelado. No se borro nada."; exit 0; }
  fi
fi

systemctl cat openbao >/dev/null 2>&1 && { run systemctl stop openbao || true; run systemctl disable openbao || true; }
dpkg -s openbao >/dev/null 2>&1 && run apt-get remove -y openbao
run rm -f /etc/systemd/system/openbao.service.d/10-local.conf
run rmdir --ignore-fail-on-non-empty /etc/systemd/system/openbao.service.d
run systemctl daemon-reload

if [[ $REMOVE_REPO -eq 1 ]]; then
  run rm -f /etc/apt/sources.list.d/openbao.sources /usr/share/keyrings/openbao-archive-keyring.gpg
  run apt-get update -qq
fi
if [[ $PURGE -eq 1 ]]; then
  run rm -rf /opt/openbao /etc/openbao /var/log/openbao
fi

if [[ $DRY_RUN -eq 1 ]]; then info "Simulacion terminada. No se modifico nada."; else ok "Desinstalacion terminada."; fi
