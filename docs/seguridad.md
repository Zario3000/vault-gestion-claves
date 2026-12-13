# Seguridad

## Modelo de amenazas del laboratorio

- Se protege contra: exposición accidental en Git, lectura cruzada entre G1 y G12, acceso desde la red, reutilización de tokens robados (TTL corto) y errores humanos sobre secretos (KV v2 versionado).
- **No** se protege contra: un administrador con `root` en la máquina (puede volcar memoria), ni contra la pérdida de las claves de desbloqueo.

## HTTP local vs HTTPS

El perfil `wsl` usa **HTTP sin cifrar**. Es aceptable *solo* porque:

1. el listener está en `127.0.0.1` (el tráfico no sale de la máquina), y
2. los datos son ficticios.

No convierta ese HTTP en "seguro" cambiando la dirección a `0.0.0.0` o a una IP de red: cualquiera en la red leería los tokens y secretos en claro. `tests/static-checks.sh` falla si algún perfil escucha en `0.0.0.0`.

## HTTPS para un despliegue real

1. Obtenga un certificado para el nombre DNS del servidor (CA interna o Let's Encrypt). Debe incluir ese nombre en el SAN.
2. Copie `fullchain.pem` y la clave a `/opt/openbao/tls/` con `openbao:openbao`, modo `0600` para la clave, y apunte `tls_cert_file`/`tls_key_file` en `/etc/openbao/openbao.hcl` (como en `config/openbao.server.hcl`).
3. Ajuste `api_addr` al nombre público (`https://vault.ejemplo.org:8200`) y, si hay más clientes, cambie `address` a la **IP privada** del servidor (nunca `0.0.0.0` ni IP pública) con firewall:
   ```bash
   sudo ufw allow from 10.0.0.0/24 to any port 8200 proto tcp
   ```
4. Reinicie y desbloquee: `sudo systemctl restart openbao && ./scripts/unseal.sh`.
5. En los clientes use `https://` y confíe en su CA: `BAO_CACERT=/ruta/ca.pem` (CLI), `--cacert` (curl), `NODE_EXTRA_CA_CERTS` (Node).
6. Nunca use `curl -k` ni `verify=False`; las pruebas lo prohíben.

El certificado autofirmado que genera `install.sh --profile server` es solo para probar el flujo HTTPS en el propio servidor.

## Manejo de secretos del propio proyecto

| Elemento | Dónde vive | Cómo se protege |
|---|---|---|
| Claves de desbloqueo (N, umbral K) | Gestor de contraseñas, personas distintas | Se muestran una vez; el script no las guarda |
| Root token | Gestor de contraseñas | Solo para `setup-vault.sh` y emergencias |
| Token de administración diario | Sesión de terminal | `bao token create -policy=admin-secretos -ttl=8h` |
| `role_id` / `secret_id` | `~/.config/vault-gestion-claves/*.env` | `0600`, directorio `0700`, fuera del repo |
| Snapshots Raft | `~/vault-backups/` | `0600`, fuera del repo |
| Valores reales de BD | Dentro de la bóveda (`kv put`) | Nunca en archivos ni en Git |

Buenas prácticas:

- No ponga secretos como argumentos (`password=xyz`): quedan en el historial y en `ps`. Use `db_password=- <<<"$VALOR"` (stdin) o `@archivo`.
- Revoque credenciales que ya no use: ver [operaciones.md](operaciones.md).
- Rote los `secret_id` periódicamente (caducan a las 720 h).
- Considere `token_bound_cidrs` y `secret_id_bound_cidrs` en cada rol AppRole si conoce las IP de G1 y G12.
- Si la máquina tiene swap, el servicio ya lo bloquea para OpenBao (`MemorySwapMax=0`). En WSL2 hay swap de 2 GB, que no se usa para el proceso `bao`.

## Lo que el proyecto NO hace a propósito

- No inicializa la bóveda al instalar.
- No guarda claves ni tokens en disco.
- No borra datos salvo `uninstall.sh --purge-data` con confirmación escrita.
- No usa `chmod 777`, `curl -k`, modo `-dev` ni Docker.
