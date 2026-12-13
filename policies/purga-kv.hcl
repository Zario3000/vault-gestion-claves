# Uso excepcional. No asignar a aplicaciones ni al administrador diario.
path "secret/metadata/*" {
  capabilities = ["delete"]
}
path "secret/destroy/*" {
  capabilities = ["update"]
}
