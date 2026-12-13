# P4 · Bóveda digital abierta y gestión de claves con OpenBao

## Entrega de Sistemas Operativos

**P4 listo para integración · [Validación estricta APROBADA](docs/evidencias/validacion-estricta/integral/resultado.json)** sin advertencias en Ubuntu VMware con OpenBao 2.7.3. Se ejecutó sobre `45d1028` en `jhon10-a` y las evidencias se incorporaron en `af37c52`.

- **Servicio instalado** · CPU equivalente a un núcleo lógico, umbral de memoria de 384 MiB, máximo de 512 MiB y swap desactivada para el servicio.
- **Pruebas** · 99 estáticas, 9 de Python, 2 de Node.js y 88 de acceso por cada perfil (HTTPS y HTTP local), todas aprobadas. Los entornos desechables acreditan aislamiento, rotación Transit y restauración Raft. La carga HTTPS completó 960 operaciones sin errores finales.
- **Integración** · Falta validar una operación de negocio en cada aplicación real. El [informe de entrega](docs/entrega.md) distingue las mediciones del servicio y del sandbox y enlaza los registros originales.

| Necesidad | Guía |
|---|---|
| Instalar desde cero o actualizar una VM existente | [Ubuntu Server](docs/instalacion-ubuntu.md) |
| Comunicar máquinas VMware mediante TLS | [Red privada y firewall](docs/red-privada.md) |
| Integrar el backend en 3001 | [G1 Control Financiero](docs/integracion-g1.md) |
| Integrar el backend en 3012 | [G12 LexFlow](docs/integracion-g12.md) |
| Rotar claves, medir recursos, programar copias y recuperar | [Operación y evaluación](docs/operacion-final.md) |
| Revisar alcance, pruebas y tareas pendientes | [Lista de entrega](docs/entrega.md) |

**Validación integral en Ubuntu** desde la raíz del proyecto, con el servicio instalado y activo, sin sudo ni token de la instancia persistente.

```bash
python3 tests/validate.py
```

El resultado queda en una carpeta privada nueva bajo HOME. El script devuelve error ante una prueba fallida. Comprueba los recursos efectivos de systemd en modo lectura y utiliza instancias desechables para las pruebas funcionales, carga y restauración. No instala servicios ni aplica políticas a la bóveda persistente.

Proyecto final del curso de Sistemas Operativos. Instala **OpenBao** de forma nativa en Ubuntu 24.04
(WSL2 o Ubuntu Server), sin Docker, administrado con **systemd**, con almacenamiento **Raft**,
secretos en **KV v2**, interfaz web y acceso separado para dos sistemas:

| Sistema | Puerto de la aplicación | Prefijo de secretos | Política / rol AppRole |
|---|---|---|---|
| G1 Control Financiero | 3001 | `secret/g1-control-financiero/` | `g1-control-financiero` |
| G12 LexFlow | 3012 | `secret/g12-lexflow/` | `g12-lexflow` |

OpenBao escucha en el puerto **8200** (API y UI). Cada sistema solo puede **leer** sus propios secretos KV y usar su clave Transit para cifrar y descifrar. El motor se aprovisiona con setup y el operador de rotación es independiente.

> Todos los secretos incluidos son **ficticios**. Nada sensible se guarda en Git (ver [Seguridad](#seguridad)).

---

## 1. Estructura

```
scripts/      install, start, status, init-vault, unseal, setup-vault, approle-credentials, backup, uninstall
config/       openbao.wsl.hcl (HTTP en loopback) · openbao.server.hcl (HTTPS) · systemd/10-local.conf
policies/     G1 · G12 · admin-secretos · purga-kv · transit-rotacion · backup-raft
examples/     demo-secrets/ (JSON ficticios) · curl/ · python/ · node/ · astro/
tests/        validate.py · estáticas · clientes · sandbox · Transit · carga
docs/         arquitectura · seguridad · wsl2-vs-server · integracion-sistemas · operaciones · postgresql-opcional
.env.example  variables no sensibles (copiar a .env si hace falta)
```

## 2. Requisitos

- Ubuntu 24.04 LTS con **systemd** activo y acceso a `sudo`.
- En **WSL2**, `/etc/wsl.conf` debe contener (si no, ejecute `wsl --shutdown` en Windows tras añadirlo):
  ```ini
  [boot]
  systemd=true
  ```
- Internet para descargar el paquete desde `https://pkgs.openbao.org/deb`.
- `install.sh` instala por su cuenta: `ca-certificates curl gnupg openssl`. Para las pruebas se usa `python3` (ya viene en Ubuntu).

## 3. Instalación

```bash
git clone --branch jhon10-a --single-branch https://github.com/Zario3000/vault-gestion-claves.git
cd vault-gestion-claves

# 1) Simulación: muestra qué haría, no modifica nada ni pide sudo
./scripts/install.sh --dry-run

# 2) Instalación real (muestra el plan y pide confirmación)
sudo ./scripts/install.sh                  # detecta el perfil: wsl o server
# o explícitamente:
sudo ./scripts/install.sh --profile wsl
sudo ./scripts/install.sh --profile server
sudo ./scripts/install.sh --version 2.7.3   # fijar versión
```

Qué hace `install.sh` (cada paso se imprime):

1. Instala dependencias, descarga la clave GPG de OpenBao y **verifica su huella** `66D1 5FDD 8728 7219 C8E1 5478 D200 CD70 2853 E6D0` antes de confiar en ella.
2. Crea `/etc/apt/sources.list.d/openbao.sources` (repositorio oficial, firmado con esa clave) e instala el paquete `openbao`.
3. Copia la configuración del perfil a `/etc/openbao/openbao.hcl` (`root:openbao`, `0640`). Si ya existía otra distinta, guarda antes una copia `openbao.hcl.bak-FECHA`. **El `openbao.hcl` que trae el paquete no se usa**: escucha en `0.0.0.0` y su almacenamiento cambió entre versiones.
4. Crea `/opt/openbao/data` (`0700`) y `/var/log/openbao` (`0750`) para el usuario `openbao`. **No borra ni toca datos existentes.**
5. Reutiliza el `openbao.service` del paquete y le añade un *drop-in* de endurecimiento (`LimitCORE=0`, `UMask=0077`, `ProtectHome=yes`).
6. `systemctl enable openbao`. **No inicia el servicio y no inicializa la bóveda.**

Perfil `server`: además genera un certificado autofirmado de prueba (con SAN) y su copia pública en `/etc/openbao/server-ca.crt`. Cree entonces un `.env`:

```bash
cp .env.example .env     # y deje activas estas dos líneas:
# BAO_ADDR=https://127.0.0.1:8200
# BAO_CACERT=/etc/openbao/server-ca.crt
```

Diferencias entre perfiles: [docs/wsl2-vs-server.md](docs/wsl2-vs-server.md).

## 4. Primera puesta en marcha

```bash
./scripts/start.sh            # inicia el servicio y espera a que responda
./scripts/init-vault.sh       # UNA sola vez: genera claves de desbloqueo y root token
./scripts/unseal.sh           # introduce K claves (entrada oculta)
./scripts/setup-vault.sh --demo   # Solo laboratorio. Sin --demo para sistemas reales
./scripts/status.sh
```

**`init-vault.sh`** es interactivo: pide N (claves, por defecto 5) y K (umbral, por defecto 3), exige escribir `INICIALIZAR`, y muestra las claves y el *root token* **una única vez en pantalla**. No las escribe en ningún archivo, rechaza ejecutarse si la salida está redirigida, y limpia la pantalla al terminar. **Guárdelas en un gestor de contraseñas, repartidas entre personas distintas.** Si ya está inicializada, no hace nada.

**`setup-vault.sh`** pide un token (variable `BAO_TOKEN` o entrada oculta; use el root token solo aquí). Es idempotente y no sobrescribe secretos existentes. Se niega a tocar `secret/` si ya existe un motor que no sea KV v2.

La interfaz local de Ubuntu Server usa **https://127.0.0.1:8200/ui/** con su certificado de confianza. En el laboratorio WSL2 se usa **http://localhost:8200/ui/** mediante reenvío de localhost. VMware no comparte el localhost del anfitrión.

Si Windows no abre `localhost:8200`: **no use la IP de WSL** (`wsl hostname -I`); el listener es solo loopback y esa IP no responde (comprobado). Revise en cambio:

1. Que el servicio está activo: `./scripts/status.sh`.
2. Que `%UserProfile%\.wslconfig` **no** tenga `localhostForwarding=false` bajo `[wsl2]` (por defecto está activo; con `networkingMode=mirrored` también funciona).
3. Reinicie WSL desde PowerShell con `wsl --shutdown`, abra Ubuntu de nuevo y ejecute `./scripts/start.sh`.
4. Que otro programa de Windows no esté usando el puerto 8200: `netstat -ano | findstr :8200`.

### Comandos `bao` manuales: defina `BAO_ADDR`

Los scripts del repositorio ya usan `http://127.0.0.1:8200` por defecto (o lo que diga su `.env`). Pero los comandos `bao ...` que escriba **a mano** (en este README y en `docs/operaciones.md`) usan por defecto `https://127.0.0.1:8200` y fallarán en el perfil WSL con *"http: server gave HTTP response to HTTPS client"*. Defina la dirección en la terminal antes de usarlos:

```bash
export BAO_ADDR=http://127.0.0.1:8200        # perfil wsl (HTTP en loopback)
# Perfil server (HTTPS):
# export BAO_ADDR=https://127.0.0.1:8200
# export BAO_CACERT=/etc/openbao/server-ca.crt
```

Para que quede fija en cada sesión, añada la línea `export` a `~/.bashrc`. **Nunca** exporte ahí `BAO_TOKEN`: el token se pide por teclado o se exporta solo en la sesión actual.

### Entregar credenciales a cada sistema

```bash
./scripts/approle-credentials.sh g1     # → ~/.config/vault-gestion-claves/g1-control-financiero.env (modo 600)
./scripts/approle-credentials.sh g12
```

Cada archivo contiene `BAO_ADDR`, `BAO_ROLE_ID` y `BAO_SECRET_ID`. Entréguelo al equipo del sistema por un canal seguro; el repositorio rechaza escribirlo dentro de sí mismo. Qué debemos pedir a cada equipo: [docs/integracion-sistemas.md](docs/integracion-sistemas.md).

### Uso diario

| Acción | Comando |
|---|---|
| Iniciar | `./scripts/start.sh` |
| Estado | `./scripts/status.sh` (salida: 0 desbloqueada · 1 caída · 2 sellada/sin inicializar) |
| Desbloquear tras un reinicio | `./scripts/unseal.sh` |
| Detener | `sudo systemctl stop openbao` |
| Registros | `sudo journalctl -u openbao -f` |
| Respaldo | `./scripts/backup.sh` |

La bóveda **siempre queda sellada** al reiniciar el servicio o la máquina; es el comportamiento esperado.

## 5. Ejemplos de integración (API HTTP)

```bash
./examples/curl/read-secret.sh  ~/.config/vault-gestion-claves/g1-control-financiero.env database
python3 examples/python/openbao_client.py ~/.config/vault-gestion-claves/g12-lexflow.env app
node    examples/node/openbao-client.js   ~/.config/vault-gestion-claves/g12-lexflow.env app   # Node ≥ 18
```

Flujo: `POST /v1/auth/approle/login` → `client_token` (1 h) → `GET /v1/secret/data/<sistema>/<secreto>` con la cabecera `X-Vault-Token`. En KV v2 el valor viene en `data.data`.

## 6. Pruebas

```bash
./tests/static-checks.sh        # sin OpenBao: sintaxis, permisos, secretos en el repo, config y políticas
./tests/test-access.sh          # sandbox HTTPS con pruebas de permisos, sin token externo
./tests/sandbox-test.sh         # extremo a extremo en una instancia desechable (puerto 18200), sin sudo
./tests/sandbox-test.sh --tls   # equivale a test-access.sh
```

`test-access.sh` verifica, para G1 y G12: login, TTL ≤ 1 h, lectura de lo propio (200), **lectura/listado de lo ajeno (403)**, escritura/borrado/destrucción propios (403), acceso a `sys/*`, a AppRole y a Raft (403), token ausente/falso/revocado (403), credenciales cruzadas (400) y los límites de `admin-secretos`.
`sandbox-test.sh` necesita ss, curl, OpenSSL, Python 3, Node >= 18 y el binario `bao` en el `PATH` (o `BAO_BIN=/ruta/bao`).

Ambas entradas funcionales crean un servidor temporal en Ubuntu como usuario normal. Ignoran las credenciales de la sesión y el archivo .env local. Necesitan los puertos 18200 y 18201 libres. Los intentos de escritura, borrado y sellado se realizan exclusivamente allí. La prueba valida las plantillas del repositorio. Consulte la [validación de la etapa 1](docs/operaciones.md#validación-de-la-etapa-1).

## 7. Recuperación

| Situación | Qué hacer |
|---|---|
| **La máquina o el servicio se reinició** | `./scripts/start.sh` y `./scripts/unseal.sh`. |
| **El servicio no arranca** | `sudo journalctl -u openbao -n 50`. Causas típicas: error en `/etc/openbao/openbao.hcl`; propietario de `/opt/openbao/data` distinto de `openbao`; puerto 8200 ocupado (`ss -ltnp \| grep 8200`); `systemd` inactivo en WSL. Para validar la configuración, compare con `config/openbao.<perfil>.hcl`. |
| **Se modificó o borró un secreto** | (Con `BAO_ADDR` definida, ver arriba.) KV v2 conserva versiones: `bao kv rollback -mount=secret -version=1 g1-control-financiero/database`, o `bao kv undelete -mount=secret -versions=2 RUTA`. |
| **Quiere volver a un estado anterior de toda la bóveda** | Con un snapshot hecho por `./scripts/backup.sh`: `bao operator raft snapshot restore ARCHIVO.snap` (misma instalación; token con permisos), y luego `./scripts/unseal.sh` si queda sellada. Probado en la misma instancia. |
| **Reinstalar el sistema conservando la bóveda** | `./scripts/uninstall.sh` **conserva** `/opt/openbao/data`. Reinstale con `install.sh` y desbloquee con las **mismas** claves; no hace falta volver a inicializar. Si copia la carpeta de datos a otra máquina, hágalo con el servicio detenido y conserve `0700 openbao:openbao`. |
| **Se perdió el root token** | Desde OpenBao 2.6, `bao operator generate-root` es un endpoint **autenticado**: necesita otro token con permiso `sudo` sobre `sys/generate-root-token/*` y K claves de desbloqueo. Si ningún token así existe, solo queda el [modo de recuperación](https://openbao.org/docs/concepts/recovery-mode/) del servidor, de uso avanzado. Por eso: guarde el root token en un gestor de contraseñas y use `admin-secretos` en el día a día (ver [docs/operaciones.md](docs/operaciones.md)). |
| **Se perdieron más de N−K claves de desbloqueo** | **Irrecuperable** por diseño: el contenido no se puede descifrar. Solo puede reinicializar una bóveda nueva (se pierden los secretos). Ver abajo cómo hacerlo sin borrar nada. |

Reinicializar una bóveda de laboratorio **sin borrar** la anterior:

```bash
sudo systemctl stop openbao
sudo mv /opt/openbao/data /opt/openbao/data.antiguo-$(date +%Y%m%d)
sudo install -d -o openbao -g openbao -m 0700 /opt/openbao/data
./scripts/start.sh && ./scripts/init-vault.sh
```

## 8. Desinstalación

```bash
./scripts/uninstall.sh --dry-run              # ver qué haría
sudo ./scripts/uninstall.sh                   # detiene y quita el paquete; CONSERVA datos y configuración
sudo ./scripts/uninstall.sh --remove-repo     # además quita el repositorio APT y su clave
sudo ./scripts/uninstall.sh --purge-data      # además BORRA /opt/openbao, /etc/openbao y /var/log/openbao
```

`--purge-data` es irreversible y exige escribir `BORRAR-DATOS`. Antes, haga un `./scripts/backup.sh` y guarde las claves de desbloqueo si quiere poder restaurar.
El usuario de sistema `openbao` se conserva (para quitarlo: `sudo userdel openbao`).

## 9. Seguridad

- **Nada sensible en Git**: `.gitignore` excluye `.env`, claves, certificados, snapshots y credenciales; `tests/static-checks.sh` busca tokens y claves en el repo.
- Claves y tokens solo se muestran por pantalla o se piden con entrada oculta; nunca van como argumento de comando.
- Credenciales AppRole y snapshots: archivos `0600` en directorios `0700` **fuera del repositorio**.
- Permisos: configuración `root:openbao 0640`, datos `0700`, sin `777` en ningún sitio (verificado por pruebas).
- OpenBao escucha solo en **127.0.0.1**; no se expone a la red. No se usa modo `-dev`.
- Cada sistema puede leer su KV, consultar sus metadatos y cifrar o descifrar con su propia clave Transit. Sus tokens duran 1 h y se pueden renovar hasta un máximo de 4 h.
- Auditoría activa en `/var/log/openbao/audit.log` (los valores van con HMAC, no en claro).
- **HTTP no es seguro.** El perfil `wsl` usa HTTP únicamente porque el tráfico no sale de `127.0.0.1` en una máquina de laboratorio. Para cualquier despliegue real use HTTPS con certificado de una CA propia o pública. Guía: [docs/seguridad.md](docs/seguridad.md).

## 10. Limitaciones conocidas

- `unseal.sh` y `init-vault.sh` requieren terminal interactiva (es intencional).
- La prueba de integración con **PostgreSQL de Windows** es opcional y manual: [docs/postgresql-opcional.md](docs/postgresql-opcional.md). Los datos de conexión de demo apuntan a `127.0.0.1` y son ficticios.
- No hay código de G1 ni G12 en este repositorio: los ejemplos son genéricos y las preguntas pendientes para cada equipo están en [docs/integracion-sistemas.md](docs/integracion-sistemas.md).
- Nodo único (sin alta disponibilidad). Raft lo permite ampliar, pero queda fuera del alcance.
- Restaurar un snapshot en una instalación *nueva* con otras claves no está validado; el procedimiento verificado es restaurar en la misma instancia o conservar el directorio de datos.
- La validación de cuotas acredita la configuración activa durante la captura. La aplicación de ejemplo Astro sirve para comprobar la conexión desde el servidor.
