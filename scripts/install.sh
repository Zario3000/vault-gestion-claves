#!/usr/bin/env bash
# Instala OpenBao desde el repositorio APT oficial y deja el servicio
# configurado (Raft, UI, puerto 8200). NO inicializa la boveda y NO borra datos.
#
# Uso:
#   ./scripts/install.sh --dry-run              # solo muestra lo que haria
#   sudo ./scripts/install.sh                   # perfil autodetectado
#   sudo ./scripts/install.sh --profile wsl     # HTTP solo en 127.0.0.1
#   sudo ./scripts/install.sh --profile server  # HTTPS (certificado autofirmado de prueba)
#   sudo ./scripts/install.sh --version 2.7.3   # fijar version
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

PROFILE="auto"; VERSION=""; DRY_RUN=0; ASSUME_YES=0

usage() { sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -y|--yes)  ASSUME_YES=1; shift ;;
    -h|--help) usage 0 ;;
    *) err "Opcion desconocida: $1"; usage 1 ;;
  esac
done

# ---- Constantes verificadas contra la documentacion oficial ----
KEY_URL="https://openbao.org/assets/openbao-gpg-pub-20240618.asc"
KEY_FPR="66D15FDD87287219C8E15478D200CD702853E6D0"
KEYRING="/usr/share/keyrings/openbao-archive-keyring.gpg"
SOURCES="/etc/apt/sources.list.d/openbao.sources"
REPO_URI="https://pkgs.openbao.org/deb"
CONF_DST="/etc/openbao/openbao.hcl"
DROPIN_DIR="/etc/systemd/system/openbao.service.d"
DATA_DIR="/opt/openbao/data"
TLS_DIR="/opt/openbao/tls"
AUDIT_DIR="/var/log/openbao"

# ---- Perfil ----
if [[ $PROFILE == auto ]]; then
  if grep -qi microsoft /proc/version 2>/dev/null; then PROFILE=wsl; else PROFILE=server; fi
fi
[[ $PROFILE == wsl || $PROFILE == server ]] || die "Perfil invalido: $PROFILE (use wsl o server)"
CONF_SRC="$REPO_ROOT/config/openbao.${PROFILE}.hcl"
[[ -f $CONF_SRC ]] || die "No existe $CONF_SRC"
[[ -z $VERSION || $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+([~.+-][A-Za-z0-9.~+-]*)?$ ]] || die "Version invalida: $VERSION"

# ---- Ejecutor: imprime y (si no es dry-run) ejecuta ----
run() {
  printf '  + %s\n' "$*"
  [[ $DRY_RUN -eq 1 ]] || "$@"
}

# ---- Plan ----
cat <<EOF

Plan de instalacion (perfil: $PROFILE$([[ $DRY_RUN -eq 1 ]] && echo ", SIMULACION"))
  1. apt-get install: ca-certificates curl gnupg openssl
  2. Descargar la clave GPG de OpenBao, VERIFICAR su huella ($KEY_FPR)
     e instalarla en $KEYRING
  3. Crear $SOURCES  ($REPO_URI, suite stable)
  4. apt-get update && apt-get install openbao${VERSION:+ (version $VERSION)}   [no se actualiza si ya esta instalado]
  5. /etc/openbao pasa a root:openbao (el servicio no puede reescribir su config).
     Si existe $CONF_DST distinto, copiarlo a *.bak-FECHA; instalar la
     configuracion de config/openbao.${PROFILE}.hcl (root:openbao, 0640)
  6. Crear $DATA_DIR (0700, openbao), $AUDIT_DIR (0750, openbao). NO se borra nada.
  7. Copiar config/systemd/10-local.conf a $DROPIN_DIR/ (endurecimiento; se reutiliza openbao.service del paquete)
  8. systemctl daemon-reload y systemctl enable openbao   (NO se inicia, NO se inicializa)
$([[ $PROFILE == server ]] && echo "  9. Generar certificado autofirmado con SAN en $TLS_DIR si no existe
")
EOF

if [[ $DRY_RUN -eq 1 ]]; then
  info "Modo --dry-run: no se modifica nada. Comandos que se ejecutarian:"
else
  [[ $EUID -eq 0 ]] || die "Ejecute con sudo:  sudo $0 $*"
  confirm "¿Continuar con la instalacion?" || { info "Cancelado."; exit 0; }
fi

# ---- Comprobaciones previas ----
# Leer solo ID, sin ejecutar os-release ni importar VERSION.
[[ -r /etc/os-release ]] || die "No se puede leer /etc/os-release"
os_id="$(sed -n 's/^ID=//p' /etc/os-release)"
os_id="${os_id%\"}"; os_id="${os_id#\"}"
os_id="${os_id%\'}"; os_id="${os_id#\'}"
[[ $os_id == ubuntu || $os_id == debian ]] || die "Solo se soporta Ubuntu/Debian (detectado: ${os_id:-desconocido})."
if [[ ! -d /run/systemd/system ]]; then
  if [[ $DRY_RUN -eq 1 ]]; then warn "systemd no esta activo en este entorno."; else
    die "systemd no esta activo. En WSL2 agregue a /etc/wsl.conf:  [boot]  systemd=true  y ejecute 'wsl --shutdown' desde Windows."
  fi
fi
case "$(dpkg --print-architecture)" in amd64|arm64|armhf|ppc64el|riscv64|s390x) ;; *) die "Arquitectura no publicada en el repositorio.";; esac
if grep -qi microsoft /proc/version 2>/dev/null && [[ $PROFILE == server ]]; then
  warn "Instalando perfil 'server' dentro de WSL: es valido, pero el perfil 'wsl' es mas simple."
fi

# ---- 1. Dependencias ----
info "Instalando dependencias"
run apt-get update -qq
run apt-get install -y --no-install-recommends ca-certificates curl gnupg openssl

# ---- 2. Clave GPG verificada ----
info "Clave GPG de OpenBao"
if [[ -f $KEYRING ]]; then
  ok "Ya existe $KEYRING"
elif [[ $DRY_RUN -eq 1 ]]; then
  printf '  + curl -fsSL %s | verificar huella %s | gpg --dearmor > %s\n' "$KEY_URL" "$KEY_FPR" "$KEYRING"
else
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  curl -fsSL "$KEY_URL" -o "$tmp/key.asc"
  got="$(gpg --show-keys --with-colons "$tmp/key.asc" | awk -F: '/^fpr:/{print $10; exit}')"
  [[ $got == "$KEY_FPR" ]] || die "La huella de la clave no coincide. Esperada $KEY_FPR, obtenida ${got:-vacia}. Abortando."
  gpg --dearmor < "$tmp/key.asc" > "$tmp/key.gpg"
  install -m 0644 -o root -g root "$tmp/key.gpg" "$KEYRING"
  ok "Clave verificada e instalada en $KEYRING"
fi

# ---- 3. Repositorio APT ----
info "Repositorio APT"
if [[ -f $SOURCES ]]; then
  ok "Ya existe $SOURCES"
elif [[ $DRY_RUN -eq 1 ]]; then
  printf '  + escribir %s con URIs=%s Suites=stable Components=main Signed-By=%s\n' "$SOURCES" "$REPO_URI" "$KEYRING"
else
  cat > "$SOURCES" <<EOF
Types: deb
URIs: $REPO_URI
Suites: stable
Components: main
Signed-By: $KEYRING
EOF
  chmod 0644 "$SOURCES"
  ok "Creado $SOURCES"
fi

# ---- 4. Paquete ----
info "Paquete openbao"
# Ojo: 'dpkg -s' devuelve 0 tambien para un paquete desinstalado que conserva su
# configuracion (estado "rc"). Se exige el estado "ii" (instalado de verdad).
if [[ "$(dpkg-query -W -f='${db:Status-Abbrev}' openbao 2>/dev/null || true)" == ii* ]] && [[ -z $VERSION ]]; then
  ok "openbao ya esta instalado ($(dpkg-query -W -f='${Version}' openbao)); no se actualiza."
else
  run apt-get update -qq
  # --force-confold: si dpkg detecta que /etc/openbao/openbao.hcl fue modificado (por
  # este instalador), conserva SIEMPRE la version instalada en lugar de preguntar.
  run apt-get install -y -o Dpkg::Options::=--force-confold "openbao${VERSION:+=$VERSION}"
fi

# ---- 5. Configuracion persistente ----
info "Configuracion de OpenBao (perfil $PROFILE)"
# El script de instalacion del paquete deja /etc/openbao con propietario openbao;
# el servicio no debe poder reemplazar su propia configuracion: dueno root, grupo
# openbao. Modo 0755 para que los clientes puedan leer la copia publica del CA
# (perfil server); los archivos con datos sensibles van 0640.
run install -d -o root -g openbao -m 0755 /etc/openbao
if [[ -f $CONF_DST ]] && ! cmp -s "$CONF_SRC" "$CONF_DST"; then
  backup="$CONF_DST.bak-$(date +%Y%m%d-%H%M%S)"
  warn "Se conservara una copia de la configuracion actual en $backup"
  run cp -p "$CONF_DST" "$backup"
fi
run install -o root -g openbao -m 0640 "$CONF_SRC" "$CONF_DST"
# El servicio del paquete exige /etc/openbao/openbao.env (EnvironmentFile)
if [[ ! -f /etc/openbao/openbao.env ]]; then
  run install -o root -g openbao -m 0640 /dev/null /etc/openbao/openbao.env
else
  # Ya existe (lo crea el paquete con propietario openbao): se corrige sin tocar su contenido
  run chown root:openbao /etc/openbao/openbao.env
  run chmod 0640 /etc/openbao/openbao.env
fi

# ---- 6. Directorios (sin tocar contenido existente) ----
info "Directorios de datos y auditoria"
run install -d -o openbao -g openbao -m 0750 /opt/openbao
run install -d -o openbao -g openbao -m 0700 "$DATA_DIR"
run install -d -o openbao -g openbao -m 0750 "$AUDIT_DIR"
if [[ -d $DATA_DIR ]] && [[ -n "$(ls -A "$DATA_DIR" 2>/dev/null)" ]]; then
  warn "$DATA_DIR ya contiene datos. No se modifican; se reutilizaran al iniciar."
fi

# ---- 7. Drop-in systemd ----
info "Servicio systemd (se reutiliza openbao.service del paquete)"
run install -d -m 0755 "$DROPIN_DIR"
run install -m 0644 "$REPO_ROOT/config/systemd/10-local.conf" "$DROPIN_DIR/10-local.conf"

# ---- 9. TLS de prueba (solo perfil server) ----
if [[ $PROFILE == server ]]; then
  info "Certificado TLS"
  if [[ -f $TLS_DIR/server.crt && -f $TLS_DIR/server.key ]]; then
    ok "Ya existe un certificado en $TLS_DIR; no se modifica."
  else
    run install -d -o openbao -g openbao -m 0700 "$TLS_DIR"
    san="DNS:localhost,DNS:$(hostname),IP:127.0.0.1"
    old_umask="$(umask)"; umask 077
    run openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -sha256 -days 365 \
      -keyout "$TLS_DIR/server.key" -out "$TLS_DIR/server.crt" \
      -subj "/O=OpenBao-Lab/CN=$(hostname)" -addext "subjectAltName=$san"
    umask "$old_umask"
    run chown openbao:openbao "$TLS_DIR/server.key" "$TLS_DIR/server.crt"
    run chmod 0600 "$TLS_DIR/server.key"
    run chmod 0644 "$TLS_DIR/server.crt"
    # Copia publica del certificado para que los clientes lo usen como CA (BAO_CACERT)
    run install -m 0644 "$TLS_DIR/server.crt" /etc/openbao/server-ca.crt
  fi
fi

# ---- 8. systemd ----
run systemctl daemon-reload
run systemctl enable openbao

echo
if [[ $DRY_RUN -eq 1 ]]; then
  info "Simulacion terminada. No se modifico nada."
else
  ok "Instalacion completada: $(/usr/bin/bao version 2>/dev/null || echo 'bao no encontrado')"
  cat <<EOF

Siguientes pasos:
  1. ./scripts/start.sh        # iniciar el servicio
  2. ./scripts/init-vault.sh   # inicializar (UNA sola vez, interactivo)
  3. ./scripts/unseal.sh       # desbloquear
  4. ./scripts/setup-vault.sh --demo
EOF
  if [[ $PROFILE == server ]]; then
    cat <<EOF

Perfil server: cree un .env con las lineas
  BAO_ADDR=https://127.0.0.1:8200
  BAO_CACERT=/etc/openbao/server-ca.crt
EOF
  fi
fi
