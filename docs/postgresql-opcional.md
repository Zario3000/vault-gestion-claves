# PostgreSQL de Windows (opcional)

OpenBao **no** necesita PostgreSQL: usa Raft. El PostgreSQL 16 de Windows solo sirve como destino de **pruebas de integración** de G1 y G12 (las aplicaciones leen sus credenciales de BD desde OpenBao). No instale otro PostgreSQL en Ubuntu para esto.

Los secretos de demo apuntan a `127.0.0.1:5432` con usuarios y contraseñas **ficticios**; para probar de verdad, reemplácelos en la bóveda (no en archivos del repo).

## 1. Crear bases y usuarios con mínimos privilegios (pgAdmin o psql en Windows)

```sql
CREATE ROLE g1_app LOGIN PASSWORD 'cambie-esto';          -- una clave real, solo en su máquina
CREATE DATABASE g1_control_financiero OWNER g1_app;
CREATE ROLE g12_app LOGIN PASSWORD 'cambie-esto-tambien';
CREATE DATABASE g12_lexflow OWNER g12_app;
REVOKE CONNECT ON DATABASE g1_control_financiero FROM PUBLIC;
REVOKE CONNECT ON DATABASE g12_lexflow FROM PUBLIC;
GRANT CONNECT ON DATABASE g1_control_financiero TO g1_app;
GRANT CONNECT ON DATABASE g12_lexflow TO g12_app;
```

Así G1 no puede entrar a la base de G12 y viceversa.

## 2. Alcanzar PostgreSQL de Windows desde WSL2

- **WSL2 en modo *mirrored*** (Windows 11 22H2+): en `%UserProfile%\.wslconfig` ponga `[wsl2]` y `networkingMode=mirrored`, ejecute `wsl --shutdown`; entonces `127.0.0.1:5432` en WSL llega a Windows.
- **Modo NAT (por defecto)**: la IP de Windows vista desde WSL es la puerta de enlace:
  ```bash
  ip route show default | awk '{print $3}'
  ```
  En Windows, PostgreSQL debe aceptar esa conexión: `listen_addresses` en `postgresql.conf` (no use `*` si puede evitarlo), una línea en `pg_hba.conf` solo para el rango de WSL con `scram-sha-256`, y una regla del Firewall de Windows para el puerto 5432 limitada a esa subred. **No abra 5432 a toda la red.**

## 3. Guardar los datos reales en la bóveda

(Requiere `export BAO_ADDR=http://127.0.0.1:8200` y un token de administración; ver [operaciones.md](operaciones.md).)

```bash
bao kv patch -mount=secret g1-control-financiero/database db_host=<IP> db_user=g1_app
read -rs P; bao kv patch -mount=secret g1-control-financiero/database db_password=- <<<"$P"; unset P
```

Repita para G12 con `g12-lexflow/database`.

## 4. Comprobar conectividad (si tiene el cliente `psql`)

```bash
sudo apt-get install -y postgresql-client      # solo el cliente; no instala un servidor
pg_isready -h <IP> -p 5432
```

La conexión a la base real la hará la aplicación con los datos obtenidos de OpenBao; no hay ningún script que imprima contraseñas.
