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
  capabilities = ["create", "read", "update", "patch", "delete"]
}
path "secret/metadata/*" {
  capabilities = ["read", "list"]
}
path "secret/delete/*" {
  capabilities = ["update"]
}
path "secret/undelete/*" {
  capabilities = ["update"]
}
# --- Politicas (lectura) y roles AppRole de los sistemas ---------------
path "sys/policies/acl" {
  capabilities = ["list"]
}
path "sys/policies/acl/*" {
  capabilities = ["read", "list"]
}
# Emision y retirada solo para los dos roles existentes.
path "auth/approle/role/g1-control-financiero/role-id" {
  capabilities = ["read"]
}
path "auth/approle/role/g1-control-financiero/secret-id" {
  capabilities = ["update", "list"]
}
path "auth/approle/role/g1-control-financiero/secret-id-accessor/destroy" {
  capabilities = ["update"]
}
path "auth/approle/role/g12-lexflow/role-id" {
  capabilities = ["read"]
}
path "auth/approle/role/g12-lexflow/secret-id" {
  capabilities = ["update", "list"]
}
path "auth/approle/role/g12-lexflow/secret-id-accessor/destroy" {
  capabilities = ["update"]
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
