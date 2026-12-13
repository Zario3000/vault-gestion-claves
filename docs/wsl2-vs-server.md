# WSL2 vs Ubuntu Server

El mismo repositorio sirve para ambos. La diferencia está en un único archivo de configuración y en una variable.

| Aspecto | Perfil `wsl` | Perfil `server` |
|---|---|---|
| Selección | `--profile wsl` (autodetectado si `/proc/version` menciona Microsoft) | `--profile server` (valor por defecto fuera de WSL) |
| Configuración | `config/openbao.wsl.hcl` | `config/openbao.server.hcl` |
| Protocolo | HTTP en `127.0.0.1:8200` | **HTTPS** en `127.0.0.1:8200` |
| TLS | No | Certificado autofirmado de prueba (`/opt/openbao/tls/server.*`) o el suyo |
| `.env` | No hace falta | `BAO_ADDR=https://127.0.0.1:8200` y `BAO_CACERT=/etc/openbao/server-ca.crt` |
| Acceso desde Windows | `http://localhost:8200/ui/` (reenvío de localhost de WSL2) | No aplica |
| systemd | Requiere `[boot] systemd=true` en `/etc/wsl.conf` | Nativo |
| Arranque automático | Solo mientras la distribución WSL esté en ejecución | Con el sistema (`systemctl enable`) |
| Desbloqueo tras reinicio | Manual | Manual |

## Notas WSL2

- Si `systemctl` falla con "System has not been booted with systemd", añada a `/etc/wsl.conf`:
  ```ini
  [boot]
  systemd=true
  ```
  y ejecute `wsl --shutdown` desde PowerShell.
- WSL2 apaga la distribución cuando no hay sesiones abiertas: la bóveda quedará sellada al volver.
- El acceso desde Windows depende del **reenvío de localhost** de WSL (`localhostForwarding`, activo por defecto): Windows `localhost:8200` llega al `127.0.0.1:8200` de Linux. Probado: el reenvío entrega la API y la UI (HTTP 200), mientras que la IP de WSL (`wsl hostname -I`) **no responde**, porque el listener es solo loopback. Por eso **no** debe usarse esa IP, ni cambiar la dirección de escucha a `0.0.0.0` para "arreglarlo".
- Si `localhost:8200` no abre desde Windows: confirme que `%UserProfile%\.wslconfig` no contiene `localhostForwarding=false` en `[wsl2]`, ejecute `wsl --shutdown` en PowerShell, vuelva a abrir Ubuntu y ejecute `./scripts/start.sh`. Verifique también que ningún programa de Windows use el 8200 (`netstat -ano | findstr :8200`).
- Para los comandos `bao` manuales defina `export BAO_ADDR=http://127.0.0.1:8200` (el CLI usa `https://` por defecto).
- El perfil `wsl` guarda los datos dentro del sistema de archivos de Linux (`/opt/openbao`), nunca en `/mnt/c`: permisos y rendimiento son los correctos.

## Notas Ubuntu Server

- Abra solo lo necesario en el firewall. Con el listener en `127.0.0.1` no hay nada que abrir.
- Para atender a otros equipos: ver [seguridad.md](seguridad.md), sección HTTPS para un despliegue real.
- Automatizar el desbloqueo con las claves en disco anula el objetivo de Shamir. Si lo necesita, estudie *auto-unseal* con un KMS/HSM.
