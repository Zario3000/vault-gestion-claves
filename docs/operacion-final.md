# Operación y evaluación de P4

La [validación estricta del 13 de diciembre de 2026](entrega.md) acreditó una cuota de CPU del 100 %, MemoryHigh de 384 MiB, MemoryMax de 512 MiB y MemorySwapMax de 0. Los procedimientos siguientes sirven para instalar, mantener o comprobar cambios futuros. Conserve las [evidencias originales](evidencias/validacion-estricta/) y guarde cada ejecución nueva en un directorio distinto.

## Claves Transit y política de rotación

El operador de aprovisionamiento crea dos claves AES-256-GCM no exportables. El setup comprueba el tipo y rechaza claves derivadas, exportables, con borrado o respaldo en claro permitido. Una segunda ejecución no cambia su versión. Cada aplicación dispone exclusivamente de update en sus rutas de encrypt y decrypt, además de lectura KV y metadatos propios. No puede crear claves, exportarlas, rotarlas ni configurar el motor. La política transit-rotacion queda reservada al operador de claves. No la combine con la identidad de aplicación.

Con BAO_ADDR y BAO_CACERT configuradas, introduzca un token temporal de ese operador en una subsesión. Esta operación sí aumenta la versión de una clave. Ejecútela solo durante una rotación planificada. Sustituya el nombre por g12-lexflow para el otro sistema.

```bash
(
  set -e
  read -rs -p 'Token de rotación: ' BAO_TOKEN
  export BAO_TOKEN
  k=g1-control-financiero
  bao read -field=latest_version "transit/keys/$k"
  bao write -f "transit/keys/$k/rotate" >/dev/null
  bao read -field=latest_version "transit/keys/$k"
)
```

Guardar una copia antes y después. Los textos cifrados previos siguen dependiendo de sus versiones originales. No aumente la versión mínima de descifrado sin migrar y verificar los registros. Transit protege campos seleccionados por el backend, mientras KV almacena configuración. Determinar los campos con cada equipo. No se implementó firma documental.

## Rendimiento y recursos del sistema operativo

`python3 tests/validate.py` genera una carpeta privada nueva en HOME. En HTTPS, por grupo, se hacen cinco lecturas de calentamiento, dos segundos de reposo y 120 operaciones por nivel con 1, 5, 10 y 20 trabajadores. La mitad lee KV y la otra mitad cifra una cadena fija. Se comparte un token por cliente. Los grupos se miden consecutivamente. No hay solicitudes a las aplicaciones de producción.

En `rendimiento.json` compare por grupo la fila de concurrencia 0 con las siguientes. CPU es el incremento de ticks del proceso bao dividido por tiempo real, con 100 % equivalente a un núcleo. La memoria es el máximo RSS observado al inicio, al final y en intervalos de unos 50 ms. El rendimiento se expresa en éxitos por segundo. Los percentiles p50, p95 y p99 se calculan sobre solicitudes correctas con reloj monotónico y rango más próximo por exceso. Se incluyen establecimiento de conexión y TLS. Un error invalida la corrida. Repita tres veces con la misma VM, recursos y carga externa. Informe mediana y dispersión. Sin un objetivo acordado con los equipos no hay umbral de latencia de aprobación.

### Límites opcionales y cgroups v2

La validación normal no exige instalar cuotas. El kernel puede exponer `cpu.stat` aunque el grupo padre no haya habilitado CPU para el servicio. En ese caso la ausencia de `cpu.max` queda registrada como `null` en `cgroups.txt` y se continúan los ensayos aislados. Si todos pasan, `resultado.json` indica `APROBADO_CON_ADVERTENCIAS`. Una interfaz ausente no equivale al valor explícito `max`. El modo estricto exige los controladores, todas las interfaces y los valores del perfil.

Diagnóstico de solo lectura desde la raíz del repositorio:

```bash
python3 scripts/check-cgroups.py
systemctl show openbao.service -p ControlGroup -p CPUQuotaPerSecUSec -p MemoryMax
systemctl show system.slice -p DisableControllers
```

Si CPU está disponible en la raíz y falta en el padre, systemd puede habilitarla al solicitar una cuota. Si la raíz no la ofrece, revise la jerarquía v2 y el soporte del kernel antes de cambiar propiedades. No escriba directamente en cgroup.subtree_control. El validador falla ante errores de permisos, grupo inexistente, contadores inválidos o interfaces obligatorias ausentes. No aplica cambios al servicio.

`python3 scripts/check-cgroups.py` lee el grupo real de openbao.service. El complemento opcional fija una CPU equivalente, presión de memoria a 384 MiB, máximo de 512 MiB y swap cero. Son valores de ensayo. Una cuota demasiado baja puede ralentizar Raft o provocar OOM. Dimensionar en una VM de laboratorio antes de adoptar. Use una ventana con custodios disponibles y copia verificada. Conservar cualquier complemento anterior.

```bash
sudo install -m 0644 config/systemd/20-resources.conf /etc/systemd/system/openbao.service.d/20-resources.conf
sudo systemctl daemon-reload
sudo systemctl restart openbao
./scripts/unseal.sh
python3 scripts/check-cgroups.py --require-limits
python3 tests/validate.py --require-limits
```

El proceso del sandbox no pertenece al servicio persistente. Para comparar el ensayo sin cuotas y con ellas, repita la segunda corrida dentro de un ámbito transitorio del usuario con controladores delegados.

```bash
systemd-run --user --scope -p CPUQuota=100% -p MemoryHigh=384M -p MemoryMax=512M -p MemorySwapMax=0 python3 tests/validate.py
```

Ese ámbito incluye también el generador de carga. Registre esa diferencia. Revise cpu.stat, en particular nr_throttled, y memory.events para high, oom y oom_kill. Para desactivar el complemento retire únicamente el archivo que instaló o restaure su versión previa, recargue systemd y reinicie en ventana controlada.

### Recuperación del servicio

En la copia de laboratorio registre hora y estado de partida con `systemctl show openbao -p Restart -p NRestarts -p MainPID -p ActiveState`. Ante una caída revise `sudo journalctl -u openbao --since '15 minutes ago'` y compare PID y contador. Si Restart=on-failure recuperó el proceso, confirme el estado con `./scripts/status.sh`. Si quedó inactivo, corrija la causa y use `./scripts/start.sh`. El sello Shamir requiere intervención con `./scripts/unseal.sh`. Verifique el acceso de cada backend y mida hasta la primera operación correcta. El reinicio explícito del sandbox demuestra persistencia, no recuperación automática por systemd. No provoque caídas en la VM compartida.

## Copias y restauración

`./scripts/backup.sh` crea el snapshot y su SHA-256 en un directorio externo propio 0700. Ambos archivos son 0600. Compruebe el par con `sha256sum -c nombre.snap.sha256` en su directorio. Solo transfiera pares verificados. El hash detecta corrupción accidental. Proteja aparte una copia autenticada del manifiesto, las participaciones Shamir y la configuración TLS. Mantenga una copia cifrada fuera de la VM. Como propuesta, conservar siete copias diarias y cuatro semanales, con revisión de capacidad y eliminación autorizada por el operador. No hay borrado automático.

### Timer opcional

El setup registra p4-backup con la política backup-raft, lectura de snapshot y operaciones propias de token. La credencial AppRole caduca a las 720 horas. Rotarla antes del día 30, verificar una nueva copia y retirar el accessor anterior. El servicio inicia sesión en cada ejecución y revoca su token al terminar. systemd entrega el archivo mediante LoadCredential. Los secretos nunca deben escribirse en la unidad.

Desde el directorio del proyecto tras el aprovisionamiento, en una VM sin configuración previa del timer:

```bash
./scripts/approle-credentials.sh backup
id p4-backup >/dev/null 2>&1 || sudo useradd --system --user-group --home-dir /nonexistent --shell /usr/sbin/nologin p4-backup
sudo install -d -m 0755 /usr/local/lib/p4/scripts/lib
sudo install -m 0755 scripts/backup.sh /usr/local/lib/p4/scripts/
sudo install -m 0644 scripts/lib/common.sh /usr/local/lib/p4/scripts/lib/
sudo install -d -m 0700 /etc/p4-backup
sudo install -m 0600 "$HOME/.config/vault-gestion-claves/p4-backup.env" /etc/p4-backup/approle.env
sudo install -m 0644 config/systemd/p4-backup.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload
```

En perfil privado cambie antes de iniciar el servicio la variable BAO_ADDR mediante `sudo systemctl edit p4-backup.service` con sección [Service] y `Environment=BAO_ADDR=https://192.168.56.10:8200`. Verifique la ruta del CA. Realice primero una prueba manual.

```bash
sudo systemctl start p4-backup.service
sudo journalctl -u p4-backup.service -n 20 --no-pager
sudo ls -l /var/lib/p4-backup
sudo systemctl enable --now p4-backup.timer
systemctl list-timers p4-backup.timer
```

El horario es 03:00 local más hasta cinco minutos. Una bóveda sellada, una credencial caducada o un disco lleno impiden la copia. Revise el diario y vuelva a ejecutar el servicio tras corregir la causa. Para suspender las copias use `sudo systemctl disable --now p4-backup.timer`. Retire el timer antes de desinstalar OpenBao.

### Ensayo de restauración

Solo `tests/sandbox-test.sh` ejecuta la restauración automática. Verifica PID, loopback, directorio temporal, suma del snapshot y un dato de control escrito después. Después de restaurar, espera la disponibilidad, desbloquea con la clave efímera si corresponde y confirma la desaparición del control, los puertos de demo y las versiones de Transit. Nunca acepta una copia externa ni usa restauración forzada. Para un incidente real conserve la instancia original, aísle la recuperación, compruebe integridad y disponibilidad del umbral de claves originales y valide con ambos equipos antes del cambio de servicio. Una copia cada 24 h no garantiza ese intervalo si falla el timer. Registre la antigüedad de la última copia válida y el tiempo hasta recuperar el servicio.
