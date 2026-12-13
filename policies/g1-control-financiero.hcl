# Politica: g1-control-financiero  (sistema G1, puerto 3001)
#
# Principio de minimo privilegio:
#   - SOLO LECTURA de sus propios secretos.
#   - Sin acceso alguno a secret/g12-lexflow/ ni a otros prefijos.
#   - Sin acceso a sys/* (politicas, mounts, auth, raft, etc.).
# Las operaciones basicas de token (lookup-self, renew-self, revoke-self)
# las concede la politica "default" que OpenBao adjunta a todo token.
#
# KV v2 separa datos y metadatos en rutas distintas: secret/data/... y
# secret/metadata/...

# Leer los valores (ruta de la API: GET /v1/secret/data/g1-control-financiero/<nombre>)
path "secret/data/g1-control-financiero/*" {
  capabilities = ["read"]
}

# Listar nombres de secretos y ver versiones (sin ver valores)
path "secret/metadata/g1-control-financiero/*" {
  capabilities = ["read", "list"]
}

# Solo uso de la clave preexistente, sin gestion ni creacion implicita.
path "transit/encrypt/g1-control-financiero" {
  capabilities = ["update"]
}
path "transit/decrypt/g1-control-financiero" {
  capabilities = ["update"]
}
