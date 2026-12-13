# =====================================================================
# OpenBao - perfil Ubuntu Server (HTTPS)
# Se instala en /etc/openbao/openbao.hcl con: scripts/install.sh --profile server
#
# install.sh genera un certificado AUTOFIRMADO con SAN (localhost,
# 127.0.0.1, nombre del equipo) si no existe uno. Es util para pruebas
# en el propio servidor. En produccion real reemplace server.crt y
# server.key por un certificado emitido por su CA (ver docs/seguridad.md).
#
# Por defecto escucha SOLO en loopback: los sistemas G1 y G12 corren en
# el mismo servidor. Para atender a otros equipos de una red privada,
# cambie 127.0.0.1 por la IP privada del servidor (nunca 0.0.0.0, nunca
# una IP publica), actualice api_addr y restrinja el puerto 8200 con
# firewall (ufw allow from <subred> to any port 8200 proto tcp).
# =====================================================================

ui = true

# Nota: OpenBao 2.7 ya no admite "disable_mlock" (se ignora con un WARN).
# El servicio systemd del paquete evita el swap con MemorySwapMax=0.
log_level = "info"

api_addr     = "https://127.0.0.1:8200"
cluster_addr = "https://127.0.0.1:8201"

storage "raft" {
  path    = "/opt/openbao/data"
  node_id = "openbao-1"
}

listener "tcp" {
  address         = "127.0.0.1:8200"
  cluster_address = "127.0.0.1:8201"
  tls_cert_file   = "/opt/openbao/tls/server.crt"
  tls_key_file    = "/opt/openbao/tls/server.key"
  tls_min_version = "tls12"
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
