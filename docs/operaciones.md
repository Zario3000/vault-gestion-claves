# Operaciones frecuentes

Los comandos `bao ...` de este documento se escriben a mano, y el CLI usa por defecto `https://127.0.0.1:8200`. En el perfil WSL (HTTP) defina antes la dirección, o fallarán con *"server gave HTTP response to HTTPS client"*:

```bash
export BAO_ADDR=http://127.0.0.1:8200
# Perfil server (HTTPS): export BAO_ADDR=https://127.0.0.1:8200 BAO_CACERT=/etc/openbao/server-ca.crt
```

Los comandos necesitan además un token. Use un token de administración, no el root:

```bash
export BAO_TOKEN=<root token>                        # solo para esta línea
bao token create -policy=admin-secretos -ttl=8h      # copie el "token" que muestra
unset BAO_TOKEN; read -rs BAO_TOKEN; export BAO_TOKEN   # pegue el token admin (entrada oculta)
```

## Cargar o cambiar un secreto real

```bash
# Valor sensible por entrada estándar: no queda en el historial ni en ps
read -rs PGPASS
bao kv patch -mount=secret g1-control-financiero/database db_password=- <<<"$PGPASS"; unset PGPASS

# Crear un secreto nuevo con varios campos (los no sensibles pueden ir en línea)
bao kv put -mount=secret g12-lexflow/api db_host=10.0.0.5 usuario=lexflow_app
bao kv get -mount=secret g12-lexflow/database          # ver (muestra valores)
bao kv list -mount=secret g12-lexflow                  # listar nombres
bao kv metadata get -mount=secret g12-lexflow/database # versiones
```

KV v2 guarda versiones: `bao kv rollback -mount=secret -version=1 RUTA`, `bao kv delete`, `bao kv undelete -versions=2 RUTA`.

## Rotar o revocar credenciales AppRole de un sistema

```bash
./scripts/approle-credentials.sh g1 --force            # genera un secret_id NUEVO y reemplaza el archivo
bao list auth/approle/role/g1-control-financiero/secret-id            # accessors vigentes
bao write auth/approle/role/g1-control-financiero/secret-id-accessor/destroy secret_id_accessor=<ACCESSOR>
```

Los `secret_id` anteriores siguen válidos hasta destruirlos o hasta que caducan (720 h). Tras entregar el nuevo, destruya los viejos.

## Respaldo

```bash
./scripts/backup.sh                    # ~/vault-backups/openbao-FECHA.snap (0600)
```

Restaurar en la misma instalación: `bao operator raft snapshot restore ARCHIVO.snap`. Si la bóveda queda sellada, `./scripts/unseal.sh` con las claves vigentes cuando se hizo el snapshot. El snapshot **no** sustituye a las claves de desbloqueo.

## Revisar auditoría

```bash
sudo tail -f /var/log/openbao/audit.log
```
Cada línea es JSON. Los valores de secretos y tokens aparecen con HMAC, no en claro. Rote el archivo con `logrotate` y reinicie/recargue el servicio si lo mueve.

## Estado de Raft

```bash
bao operator raft list-peers
```
