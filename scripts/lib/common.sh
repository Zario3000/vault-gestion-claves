#!/usr/bin/env bash
# Funciones compartidas por los scripts. Se carga con "source"; no se ejecuta.
#
# No contiene secretos. Lee un .env opcional pero SOLO acepta una lista
# blanca de variables no sensibles (nunca BAO_TOKEN).

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export REPO_ROOT

# ---------- Salida con colores (solo si hay terminal) ----------
if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GRN=$'\033[32m'; C_YEL=$'\033[33m'; C_BLU=$'\033[34m'; C_RST=$'\033[0m'
else
  C_RED=""; C_GRN=""; C_YEL=""; C_BLU=""; C_RST=""
fi
info() { printf '%s[INFO]%s %s\n' "$C_BLU" "$C_RST" "$*"; }
ok()   { printf '%s[ OK ]%s %s\n' "$C_GRN" "$C_RST" "$*"; }
warn() { printf '%s[AVISO]%s %s\n' "$C_YEL" "$C_RST" "$*" >&2; }
err()  { printf '%s[ERROR]%s %s\n' "$C_RED" "$C_RST" "$*" >&2; }
die()  { err "$*"; exit 1; }

# ---------- Carga controlada de .env ----------
load_env() {
  local file="$REPO_ROOT/.env" key val
  [[ -f $file ]] || return 0
  while IFS='=' read -r key val || [[ -n $key ]]; do
    key="${key//[[:space:]]/}"
    [[ -z $key || $key == \#* ]] && continue
    val="${val%\"}"; val="${val#\"}"; val="${val%\'}"; val="${val#\'}"
    case "$key" in
      BAO_ADDR|BAO_CACERT|BAO_CREDS_DIR|BACKUP_DIR)
        # Las variables ya definidas en el entorno tienen prioridad
        if [[ -z ${!key:-} && -n $val ]]; then export "$key=$val"; fi
        ;;
    esac
  done < "$file"
  return 0
}
if [[ ${BAO_TEST_ISOLATED:-0} == 1 ]]; then
  [[ ${BAO_ADDR:-} =~ ^https?://127\.0\.0\.1:18200$ ]] || die "Destino fuera del sandbox"
else
  load_env
  export BAO_ADDR="${BAO_ADDR:-http://127.0.0.1:8200}"
fi

# ---------- Sistemas contemplados ----------
# alias -> nombre completo (coincide con politica, rol AppRole y prefijo KV)
app_fullname() {
  case "${1:-}" in
    g1|G1|g1-control-financiero)  echo "g1-control-financiero" ;;
    g12|G12|g12-lexflow)          echo "g12-lexflow" ;;
    *) return 1 ;;
  esac
}
app_port() {
  case "$1" in
    g1-control-financiero) echo 3001 ;;
    g12-lexflow)           echo 3012 ;;
  esac
}
APPS=(g1-control-financiero g12-lexflow)

# ---------- Utilidades ----------
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "Falta el comando '$1'. ${2:-}"; }

as_root() {
  if [[ $EUID -eq 0 ]]; then "$@"; else sudo "$@"; fi
}

# confirm "pregunta"  (respeta ASSUME_YES=1)
confirm() {
  [[ ${ASSUME_YES:-0} -eq 1 ]] && return 0
  [[ -t 0 ]] || die "Se requiere confirmacion interactiva (o use --yes)."
  local ans
  read -r -p "$1 [s/N]: " ans
  [[ $ans =~ ^([sS]|[sS][iI]|[yY]|[yY][eE][sS])$ ]]
}

# curl hacia la API sin token (estado del sello)
api_curl() {
  curl -sS --max-time 5 ${BAO_CACERT:+--cacert "$BAO_CACERT"} "$@"
}

# Estado de la boveda: unreachable | uninitialized | sealed | unsealed | unknown
vault_state() {
  local body
  if ! body="$(api_curl "$BAO_ADDR/v1/sys/seal-status" 2>/dev/null)"; then
    echo unreachable; return 0
  fi
  if   grep -q '"initialized":false' <<<"$body"; then echo uninitialized
  elif grep -q '"sealed":true'       <<<"$body"; then echo sealed
  elif grep -q '"sealed":false'      <<<"$body"; then echo unsealed
  else echo unknown
  fi
}

# Pide el token por teclado (oculto) si BAO_TOKEN no esta definido.
# Nunca se escribe en disco ni se pasa como argumento de un comando.
require_token() {
  if [[ -z ${BAO_TOKEN:-} ]]; then
    [[ -t 0 ]] || die "BAO_TOKEN no esta definido y no hay terminal para pedirlo."
    read -r -s -p "Token con permisos de administracion (entrada oculta, no se guarda): " BAO_TOKEN
    echo
  fi
  [[ -n $BAO_TOKEN ]] || die "Token vacio."
  export BAO_TOKEN
}

require_unsealed() {
  local s; s="$(vault_state)"
  case "$s" in
    unsealed) return 0 ;;
    unreachable)   die "No se puede contactar $BAO_ADDR. Ejecute ./scripts/start.sh" ;;
    uninitialized) die "La boveda no esta inicializada. Ejecute ./scripts/init-vault.sh" ;;
    sealed)        die "La boveda esta sellada. Ejecute ./scripts/unseal.sh" ;;
    *)             die "Estado desconocido de la boveda ($s)." ;;
  esac
}

# Resolver tambien padres inexistentes antes de crear archivos sensibles.
private_directory() {
  local dest root
  dest="$(realpath -m -- "$1")" || return 1
  root="$(realpath -e -- "$REPO_ROOT")" || return 1
  case "$dest" in
    /|"$HOME"|"$root"|"$root"/*) die "Directorio privado no permitido" ;;
  esac
  mkdir -p -- "$dest" || return 1
  [[ -O $dest && $(stat -c %a "$dest") == 700 ]] || die "Se requiere un directorio propio con modo 0700: $dest"
  printf '%s\n' "$dest"
}
