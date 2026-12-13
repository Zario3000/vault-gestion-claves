# Operaciones frecuentes

Para la entrega ampliada consulte [rotación, cgroups, timer y restauración](operacion-final.md). La validación completa es `python3 tests/validate.py`. El procedimiento de etapa 1 se conserva como referencia histórica.

Los comandos `bao ...` de este documento se escriben a mano, y el CLI usa por defecto `https://127.0.0.1:8200`. En el perfil WSL (HTTP) defina antes la dirección, o fallarán con *"server gave HTTP response to HTTPS client"*:

```bash
export BAO_ADDR=http://127.0.0.1:8200
# Perfil server (HTTPS): export BAO_ADDR=https://127.0.0.1:8200 BAO_CACERT=/etc/openbao/server-ca.crt
```

Los comandos necesitan además un token. Use un token de administración, no el root:

```bash
read -rs BAO_TOKEN; export BAO_TOKEN                 # entrada oculta en sesión privada
admin="$(bao token create -field=token -policy=admin-secretos -ttl=8h)" || unset BAO_TOKEN
export BAO_TOKEN="${admin:?No se pudo crear el token}"
unset admin
```

## Cargar o cambiar un secreto real

```bash
# Valor sensible por entrada estándar: no queda en el historial ni en ps
read -rs PGPASS
printf '%s' "$PGPASS" | bao kv patch -mount=secret g1-control-financiero/database db_password=-
unset PGPASS

# Crear un secreto nuevo con varios campos (los no sensibles pueden ir en línea)
bao kv put -mount=secret g12-lexflow/api db_host=10.0.0.5 usuario=lexflow_app
bao kv get -mount=secret g12-lexflow/database >/dev/null  # comprobar lectura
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

## Validación de la etapa 1

Trabaje en una copia de la rama con los cambios locales, sobre el sistema de archivos nativo de Ubuntu y sin sudo. Se necesitan bao, ss, curl, openssl, Python 3 y Node 18 o superior. Instale ShellCheck para incluir el análisis adicional. No hace falta reiniciar el servicio ni ejecutar setup contra la bóveda instalada.

```bash
(
  set -euo pipefail
  [[ $(git branch --show-current) == jhon10-a ]]
  umask 077
  for cmd in bao ss curl openssl python3 node shellcheck; do command -v "$cmd"; done
  bao version
  node --version
  out="$(mktemp -d "$HOME/p4-etapa1.XXXXXXXX")"
  echo "Evidencias nuevas en $out"
  git status --short --branch > "$out/estado.txt"
  git rev-parse HEAD >> "$out/estado.txt"
  ./tests/static-checks.sh 2>&1 | tee "$out/estaticas.txt"
  ./tests/test-access.sh 2>&1 | tee "$out/funcionales-https.txt"
  ./tests/sandbox-test.sh 2>&1 | tee "$out/funcionales-http-local.txt"
)
```

En Windows se valida el bit ejecutable del índice Git. En Ubuntu la suite muestra las rutas con escritura de grupo o terceros, incluida la raíz. Para una copia privada, quite esa escritura únicamente en las rutas revisadas con `chmod go-w -- RUTA`. Los scripts de entrada deben ser ejecutables. Los directorios de credenciales y copias deben pertenecer al operador y tener modo 0700. Los archivos se crean con 0600. Si una ejecución sufre un corte eléctrico o SIGKILL, compruebe si quedaron procesos o directorios privados de esa ejecución en /tmp antes de repetirla.

El sandbox debe terminar con éxito después de eliminar su directorio. Un resumen parcial de permisos no acredita el resto de las pruebas. Los totales varían con la plataforma y las herramientas instaladas. Conserve los registros históricos sin reemplazarlos.

### Alcance administrativo

La política admin-secretos conserva lectura, escritura y borrado recuperable de KV, consultas operativas, snapshots y emisión, listado y retirada por accessor para los dos roles previstos. La configuración de roles queda reservada al aprovisionamiento. La política separada purga-kv permite destruir versiones y eliminar metadatos de forma irreversible. El setup la registra sin asignarla a ninguna aplicación ni al administrador diario. Manténgala reservada para intervenciones excepcionales autorizadas. Las políticas de la VM persistente solo cambiarán cuando se publiquen allí tras la revisión.
