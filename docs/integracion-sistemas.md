# Integración de G1 y G12

Use las guías independientes de [G1 Control Financiero](integracion-g1.md) y [G12 LexFlow](integracion-g12.md). Hay clientes reutilizables y un endpoint Astro de servidor. La aceptación de negocio requiere el código y los datos acordados con cada equipo.

## Aceptación por aplicación

El [informe de P4](entrega.md) cubre los clientes de ejemplo en un entorno aislado. Registre la aceptación de cada aplicación por separado.

| Aplicación | Puerto de la aplicación | Identidad de servidor | Estado |
|---|---:|---|---|
| [Control Financiero](integracion-g1.md) | 3001 | `g1-control-financiero` | Pendiente con G1 |
| [LexFlow](integracion-g12.md) | 3012 | `g12-lexflow` | Pendiente con G12 |

1. Acordar los campos KV imprescindibles y el dato que se cifrará si se utiliza Transit. Comunicar nombres y tipos por separado de los valores.
2. Comprobar desde el servidor la conexión HTTPS a OpenBao en 8200. Entre VM, seguir la [guía de red privada](red-privada.md). Entregar únicamente el archivo AppRole del grupo por un canal seguro, con permisos 0600 en un directorio 0700.
3. Configurar el cliente en el backend. En Astro mantener las credenciales fuera de `PUBLIC_*`. Validar una operación autorizada con datos ficticios y comprobar que el navegador y los logs no reciban tokens, secretos KV ni credenciales.
4. En un entorno de integración comprobar la renovación o reautenticación y el manejo de indisponibilidad. Reservar las pruebas de escritura, borrado y acceso cruzado para el sandbox de P4.
5. Registrar grupo, fecha, versión de la aplicación, operación, resultado esperado y observado y responsable. Adjuntar solo evidencia depurada. Una respuesta 204 del ejemplo de salud acredita conectividad y deja pendiente la operación de negocio.

## Lo que ya está listo (por sistema)

| Elemento | G1 | G12 |
|---|---|---|
| Política | `g1-control-financiero` | `g12-lexflow` |
| Rol AppRole | `auth/approle/role/g1-control-financiero` | `auth/approle/role/g12-lexflow` |
| Prefijo de secretos (API) | `secret/data/g1-control-financiero/<nombre>` | `secret/data/g12-lexflow/<nombre>` |
| Secretos de demo | `database`, `app` | `database`, `app` |
| KV v2 | Lectura y metadatos propios | Lectura y metadatos propios |
| Transit | encrypt/decrypt sobre g1-control-financiero | encrypt/decrypt sobre g12-lexflow |
| Tokens | 1 h (máx. 4 h) | 1 h (máx. 4 h) |
| Credenciales | `./scripts/approle-credentials.sh g1` | `./scripts/approle-credentials.sh g12` |

Cada aplicación recibe BAO_ADDR, BAO_ROLE_ID, BAO_SECRET_ID, BAO_SECRET_PREFIX y BAO_CACERT para la CA propia. El cliente consulta KV y Transit desde el backend. Cada ruta de Transit lleva el nombre exacto del grupo.

## Campos de los secretos de demo (ficticios)

`database`: `db_host`, `db_port`, `db_name`, `db_user`, `db_password`
`app`: `app_port`, `jwt_secret`, `api_key_externa`

Estos nombres son una **propuesta**; deben ajustarse a lo que cada sistema realmente necesite (ver preguntas).

## Parámetros que debemos solicitar a cada equipo

### Tecnología y arranque
1. ¿Lenguaje y framework (Node/Express, Python, Java…)? Define cuál ejemplo adaptar y cómo se confía en una CA propia.
2. ¿Cómo carga hoy su configuración (variables de entorno, `.env`, archivo)? Propuesta: obtener los secretos **al arrancar** y mantenerlos en memoria.
3. ¿Se ejecuta como servicio systemd, en consola, en Windows o en WSL? Define cómo se le entrega el archivo de credenciales.
4. ¿Tolera arrancar sin la bóveda disponible (reintentos, modo degradado)? ¿Qué debe pasar si la bóveda está sellada?

### Secretos
5. Lista exacta de secretos por sistema: nombre, campos, si son estáticos o rotan, quién los crea.
6. ¿Cadenas de conexión a PostgreSQL? ¿Base y usuario propios? (Ver [postgresql-opcional.md](postgresql-opcional.md).)
7. Claves de terceros (APIs externas, SMTP, JWT, firma de documentos en LexFlow, pasarelas en Control Financiero).
8. Con qué frecuencia debe rotarse cada secreto y si la aplicación puede recargarlo sin reiniciar.

### Red y acceso
9. IP o nombre desde el que se conectará cada backend para definir las reglas de firewall y evaluar `token_bound_cidrs`.
10. ¿La aplicación corre en el mismo equipo que OpenBao? Si no, HTTPS es obligatorio (ver [seguridad.md](seguridad.md)).
11. Puerto de la aplicación (confirmar 3001 / 3012) y si exponen un endpoint de salud que pueda consultar `GET /v1/sys/health`.

### Operación
12. ¿Quién recibe y custodia el archivo de credenciales? ¿Cómo lo hace llegar a su entorno?
13. ¿Qué librería HTTP usan y qué timeout? (Los ejemplos usan 10 s.)
14. ¿Necesitan **escribir** secretos (p. ej. guardar una clave generada)? Hoy es solo lectura; ampliar la política requiere decisión explícita.
15. Requisitos de auditoría (¿quién lee qué y cuándo?) y retención del registro.

## Cómo añadir un tercer sistema

1. Copie `policies/g12-lexflow.hcl` a `policies/gNN-nombre.hcl` y cambie el prefijo.
2. Añádalo a `APPS` en `scripts/setup-vault.sh` y a `app_fullname` y `app_port` en `scripts/lib/common.sh`.
3. Añada sus pruebas en `tests/test-access.sh` y ejecute `./tests/static-checks.sh`.
