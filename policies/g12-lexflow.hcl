# Politica: g12-lexflow  (sistema G12, puerto 3012)
#
# Principio de minimo privilegio:
#   - SOLO LECTURA de sus propios secretos.
#   - Sin acceso alguno a secret/g1-control-financiero/ ni a otros prefijos.
#   - Sin acceso a sys/* (politicas, mounts, auth, raft, etc.).
# Las operaciones basicas de token (lookup-self, renew-self, revoke-self)
# las concede la politica "default" que OpenBao adjunta a todo token.

# Leer los valores (ruta de la API: GET /v1/secret/data/g12-lexflow/<nombre>)
path "secret/data/g12-lexflow/*" {
  capabilities = ["read"]
}

# Listar nombres de secretos y ver versiones (sin ver valores)
path "secret/metadata/g12-lexflow/*" {
  capabilities = ["read", "list"]
}

# Solo uso de la clave preexistente, sin gestion ni creacion implicita.
path "transit/encrypt/g12-lexflow" {
  capabilities = ["update"]
}
path "transit/decrypt/g12-lexflow" {
  capabilities = ["update"]
}
