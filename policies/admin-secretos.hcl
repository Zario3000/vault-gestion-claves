# Politica: admin-secretos
#
# Para la persona administradora que carga y rota secretos, en lugar de
# usar el root token en el dia a dia. NO se asigna a ningun sistema (G1/G12).
#
# Crear un token de administracion de corta duracion (con el root token):
#   bao token create -policy=admin-secretos -ttl=8h
#
# Esta politica NO permite: leer claves de desbloqueo, cambiar el sello,
# deshabilitar auditoria, ni acceder a sys/raw.

# --- Secretos KV v2 -----------------------------------------------------
path "secret/data/*" {
  capabilities = ["create", "read", "update", "patch", "delete", "list"]
}
path "secret/metadata/*" {
  capabilities = ["create", "read", "update", "delete", "list"]
}
path "secret/delete/*" {
  capabilities = ["update"]
}
path "secret/undelete/*" {
  capabilities = ["update"]
}
path "secret/destroy/*" {
  capabilities = ["update"]
}

# --- Politicas (lectura) y roles AppRole de los sistemas ---------------
path "sys/policies/acl" {
  capabilities = ["list"]
}
path "sys/policies/acl/*" {
  capabilities = ["read", "list"]
}
path "auth/approle/role" {
  capabilities = ["list"]
}
path "auth/approle/role/*" {
  capabilities = ["create", "read", "update", "delete", "list"]
}

# --- Informacion de solo lectura ---------------------------------------
path "sys/mounts" {
  capabilities = ["read"]
}
path "sys/auth" {
  capabilities = ["read"]
}
path "sys/audit" {
  capabilities = ["read"]
}

# --- Respaldo Raft ------------------------------------------------------
path "sys/storage/raft/snapshot" {
  capabilities = ["read"]
}
