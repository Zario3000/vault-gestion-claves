# =====================================================================
# OpenBao - perfil WSL2 / laboratorio local
# Se instala en /etc/openbao/openbao.hcl con scripts/install.sh
#
# AVISO DE SEGURIDAD
#   Este perfil usa HTTP SIN CIFRAR. Solo es aceptable porque el listener
#   esta atado a 127.0.0.1 (loopback) en una maquina de laboratorio.
#   NUNCA cambie la direccion a 0.0.0.0 ni a una IP de red con este perfil.
#   Para un servidor real use config/openbao.server.hcl (HTTPS).
# =====================================================================

# Interfaz web en http://localhost:8200/ui/
ui = true

# Nota: OpenBao 2.7 ya no admite "disable_mlock" (se ignora con un WARN).
# El servicio systemd del paquete evita el swap con MemorySwapMax=0.
log_level = "info"

# Direcciones que OpenBao anuncia. Raft exige cluster_addr.
api_addr     = "http://127.0.0.1:8200"
cluster_addr = "http://127.0.0.1:8201"

# Almacenamiento integrado Raft (nodo unico). El directorio lo crea
# install.sh con permisos 0700 y propietario openbao:openbao.
storage "raft" {
  path    = "/opt/openbao/data"
  node_id = "openbao-1"
}

listener "tcp" {
  address         = "127.0.0.1:8200"
  cluster_address = "127.0.0.1:8201"
  tls_disable     = true
}

# Auditoria declarativa (OpenBao 2.7 no permite activarla por API).
# Registra cada peticion; los valores sensibles van con HMAC, no en claro.
# El directorio lo crea install.sh (openbao:openbao, 0750).
audit "file" "to-file" {
  description = "Registro de auditoria en archivo"
  options = {
    file_path = "/var/log/openbao/audit.log"
  }
}
