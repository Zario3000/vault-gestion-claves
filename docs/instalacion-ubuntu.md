# Instalación nativa en Ubuntu Server 24.04

La VM debe tener systemd activo, cgroups v2, reloj sincronizado, salida HTTPS y un disco persistente. Use una cuenta de operador con sudo y el sistema de archivos de Ubuntu. El repositorio de esta entrega debe incluir `tests/validate.py`. Compruebe que la copia contiene los cambios finales antes de empezar.

```bash
sudo apt update
sudo apt install -y git python3 curl openssl iproute2 shellcheck nodejs
node --version
shellcheck --version
umask 022
git clone --branch jhon10-a --single-branch https://github.com/Zario3000/vault-gestion-claves.git
cd vault-gestion-claves
git branch --show-current
test -f tests/validate.py
```

Node debe ser 18 o superior para los ejemplos. Use una versión soportada por su proyecto Astro para el backend. La referencia del laboratorio es OpenBao 2.7.3 y ShellCheck 0.11.0. Si APT no ofrece esa versión de ShellCheck, verifique la versión instalada antes de comparar resultados.

## Primera instalación local

```bash
./scripts/install.sh --dry-run --profile server --version 2.7.3
sudo ./scripts/install.sh --profile server --version 2.7.3
bao version
export BAO_ADDR=https://127.0.0.1:8200
export BAO_CACERT=/etc/openbao/server-ca.crt
(umask 077; set -C; printf 'BAO_ADDR=%s\nBAO_CACERT=%s\n' "$BAO_ADDR" "$BAO_CACERT" > .env)
./scripts/start.sh
./scripts/init-vault.sh
./scripts/unseal.sh
./scripts/status.sh
```

La creación de .env falla deliberadamente si ya existe. Revise el archivo existente y las variables exportadas, que tienen prioridad. El CLI manual requiere las exportaciones en cada terminal. Guarde las participaciones Shamir por separado, con umbral acordado, y el token inicial en custodia. No capture la pantalla de inicialización ni la redirija. Si la VM **ya está inicializada**, omita instalación e inicialización. Verifique el perfil efectivo y desbloquee solo si corresponde.

## Configurar P4

En una VM existente haga una copia con `./scripts/backup.sh` antes de actualizar. Revise si ya existen políticas o roles con los nombres del proyecto, pues setup los vuelve a escribir. El script conserva montajes compatibles y no rota las claves existentes.

```bash
./scripts/setup-vault.sh
./scripts/approle-credentials.sh g1
./scripts/approle-credentials.sh g12
```

Utilice el token de aprovisionamiento mediante la entrada oculta y luego un operador con admin-secretos para las aplicaciones. Los archivos se generan fuera del repositorio. El setup sin argumentos no crea valores KV. En un laboratorio vacío use `./scripts/setup-vault.sh --demo` únicamente para datos ficticios. Para integrar equipos reales confirme los campos y cárguelos por entrada estándar desde una sesión protegida. No mezcle las demos con los datos de servicio.

Para otras máquinas complete primero [red privada](red-privada.md) y genere los archivos con la dirección final. Configure cada backend con su propio usuario sin acceso al directorio del otro. Termine con `python3 tests/validate.py` sin sudo. La validación ensaya el software en puertos de prueba y lee los parámetros del servicio. No aplica automáticamente las políticas a la VM.
