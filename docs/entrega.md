# P4 · Informe de entrega

**Módulo listo para integración.** La validación de P4 está cerrada en Ubuntu VMware. La aceptación de cada aplicación corresponde a su equipo junto con P4.

## Validación estricta en Ubuntu VMware

**APROBADO sin advertencias** el 13 de diciembre de 2026, con OpenBao 2.7.3 y límites obligatorios. El [registro de Git](evidencias/validacion-estricta/integral/commit.txt) identifica `45d1028` en [jhon10-a](evidencias/validacion-estricta/integral/estado.txt). El commit `af37c52` agregó las evidencias sin cambiar el código ejecutado. En el [resultado integral](evidencias/validacion-estricta/integral/resultado.json) los ceros indican salida correcta de cada etapa.

| Requisito | Resultado acreditado | Evidencia |
|---|---|---|
| Configuración, scripts, permisos y políticas | 99 correctas, 0 fallos, con ShellCheck 0.11.0 | [Estáticas](evidencias/validacion-estricta/integral/estaticas.txt) |
| Controles locales | 9/9 en Python, incluidos TLS, cgroups y separación del código de servidor Astro | [Python](evidencias/validacion-estricta/integral/local.txt) |
| Cliente Node.js | 2/2 con simulación de 20 lectores, renovación, TTL máximo, reintentos, cierre y rechazo de HTTP remoto | [Node](evidencias/validacion-estricta/integral/node-test.txt) |
| Acceso con AppRole y KV v2 | 88/88 por HTTPS y 88/88 por HTTP de loopback. La misma batería se ejecutó en dos perfiles | [HTTPS](evidencias/validacion-estricta/integral/https.txt) · [HTTP local](evidencias/validacion-estricta/integral/http-local.txt) |
| Servicio nativo y cuotas | Servicio activo, `Restart=on-failure`, CPU y memoria habilitadas en el padre y el servicio | [systemd](evidencias/validacion-estricta/integral/servicio.txt) · [cgroups v2](evidencias/validacion-estricta/integral/cgroups.txt) |

### Seguridad, Transit y recuperación

Los dos registros funcionales incluyen comprobaciones adicionales a las 88 de acceso. Se usaron instancias desechables con datos ficticios. El validador consultó el estado y los contadores del servicio instalado.

- **Aislamiento.** Las aplicaciones pudieron leer sus secretos y renovar sus tokens. Se denegaron accesos cruzados y escrituras KV. Los ejemplos curl, Python y Node completaron KV y Transit para ambas identidades. Se registraron eventos de auditoría y se confirmó la limpieza del directorio temporal y los puertos al terminar.
- **Transit.** El segundo aprovisionamiento conservó las claves. Cada grupo cifró y descifró con su propia clave. Se rechazaron el uso de la clave ajena, la exportación, configuración y rotación desde la aplicación. El operador rotó de v1 a v2 sin acceso a KV ni a descifrado. Los mensajes anteriores siguieron siendo legibles con la clave correcta.
- **Raft.** Tras reiniciar, la instancia quedó sellada. Después del desbloqueo persistió el puerto 3012 de G12. La [prueba de restauración](../tests/sandbox-test.sh) verificó el snapshot con SHA-256, recuperó el estado previo, descartó un marcador posterior y comprobó la versión de Transit. El ensayo cubre la misma instancia desechable.
- **Respaldo programado.** La ejecución HTTPS produjo una copia con la identidad del temporizador, sin acceso a KV ni Transit. La verificación de unidades terminó con código 0. La activación del temporizador en destino y la custodia de copias externas requieren confirmación operativa.

### Recursos efectivos del servicio instalado

La [primera validación](evidencias/final/resultado.json) registró CPU sin habilitar en el padre y ausencia de `cpu.max`. Entre las capturas [anterior](evidencias/validacion-estricta/recursos/estado-antes.txt) y [posterior](evidencias/validacion-estricta/recursos/estado-despues.txt) se mantuvieron el PID 1698 y `NRestarts=0`. La [lectura estricta](evidencias/validacion-estricta/recursos/cgroups-estricto.json) confirmó estos valores en `/sys/fs/cgroup/system.slice/openbao.service`.

| Control | Antes | Valor efectivo | Interpretación |
|---|---|---|---|
| `cpu.max` | Sin cuota en systemd | `100000 100000` | 100 % de una CPU lógica por período |
| `memory.high` | Sin límite | 402653184 bytes | Umbral de presión de 384 MiB |
| `memory.max` | Sin límite | 536870912 bytes | Máximo de 512 MiB |
| `memory.swap.max` | 0 | 0 bytes | Sin swap para el servicio |

`memory.current` fue 181694464 bytes (173,28 MiB). Los [eventos finales](evidencias/validacion-estricta/recursos/memory-events-final.txt) de presión, máximo y OOM quedaron a cero. La captura acredita los límites en ejecución. Su persistencia tras reiniciar la VM depende de la [configuración de systemd](operacion-final.md).

### Rendimiento HTTPS del sandbox

[Diez muestras](evidencias/validacion-estricta/integral/rendimiento.json) de [carga moderada](../tests/load.py). Cada identidad tuvo 2 s de reposo y cuatro series de 120 operaciones, mitad lectura KV y mitad cifrado Transit. **960 operaciones medidas, 480 por grupo, 0 errores finales**. Los grupos se midieron por separado.

| Grupo | Concurrencia | Éxitos/s | p50 ms | p95 ms | p99 ms | CPU % | RSS pico MiB |
|---|---:|---:|---:|---:|---:|---:|---:|
| G1 | Reposo | 0 | — | — | — | 0,5 | 95,3 |
| G1 | 1 | 230,76 | 3,84 | 6,65 | 10,44 | 69,23 | 95,92 |
| G1 | 5 | 379,85 | 11,1 | 25,31 | 32,65 | 94,96 | 101,55 |
| G1 | 10 | 351,3 | 25,36 | 50,23 | 62,17 | 90,75 | 102,3 |
| G1 | 20 | 311,68 | 55,66 | 99,33 | 114,93 | 93,51 | 101,62 |
| G12 | Reposo | 0 | — | — | — | 0,5 | 96,92 |
| G12 | 1 | 224,42 | 3,96 | 7,02 | 11,89 | 65,46 | 96,92 |
| G12 | 5 | 332,13 | 11,86 | 39,29 | 46,53 | 96,87 | 100,17 |
| G12 | 10 | 334,67 | 26,68 | 48,47 | 53,23 | 100,4 | 103,81 |
| G12 | 20 | 345,56 | 48,02 | 82,3 | 97,37 | 97,91 | 103,94 |

Con 20 solicitudes concurrentes, el 95 % terminó en hasta 99,33 ms para G1 y 82,30 ms para G12. La CPU se expresa respecto de un núcleo y el RSS es la memoria residente muestreada del proceso temporal. Las series duraron menos de un segundo. Estos datos no miden el servicio bajo sus cuotas, la red entre VM ni la latencia de las aplicaciones reales.

## Entrega a los equipos

- [ ] [G1 Control Financiero](integracion-g1.md) en 3001 y [G12 LexFlow](integracion-g12.md) en 3012 deben confirmar por separado los campos, el responsable y una operación de negocio según el [protocolo de aceptación](integracion-sistemas.md).
- [ ] Si se usan VM distintas, comprobar CA, SAN y firewall desde los orígenes permitidos y uno excluido según la [guía de red privada](red-privada.md).
- [ ] En destino, asignar responsables de desbloqueo y respaldo. Registrar una ejecución programada y la ubicación protegida de la copia externa si se habilita la automatización. El reinicio controlado del sandbox no mide el tiempo de recuperación ante un fallo del servicio instalado.
- [ ] Distribuir solo código, guías y evidencias revisadas. Excluir credenciales, claves privadas, snapshots y registros de auditoría sin depurar.

## Evidencias anteriores

- [x] Registros originales conservados en [docs/evidencias](evidencias/).
- [x] Etapa 1 en Ubuntu sobre 616a403, con 99 estáticas y 88 por cada perfil funcional. La ejecución corregida de ShellCheck es la referencia. El registro anterior se conserva como historial.

## Comprobaciones de la ampliación en Windows

- [x] ShellCheck 0.11.0, 14 scripts Bash sin avisos. Git Bash valida los modos de Git y deja la comprobación POSIX para Ubuntu.
- [x] OpenBao 2.7.3 nativo temporal, datos ficticios, Raft y auditoría. Dos ejecuciones del setup sin rotación ni sobrescritura. Las 88 comprobaciones de acceso pasaron tanto por HTTPS como por HTTP en loopback.
- [x] Transit de G1 y G12. Uso, denegaciones cruzadas, incompatibilidad del texto cifrado con la otra clave, rotación y descifrado anterior. Renovación de token y separación de privilegios.
- [x] Clientes curl, Python y Node con ambos roles. Pruebas locales de autenticación concurrente, TTL, rechazo de rutas y reintentos. En la simulación de Node, 20 lecturas iniciales comparten un único login.
- [x] Compilación temporal de Astro 5 con adaptador Node 9. GET /api/ready devolvió 204 sin contenido en 3001 y 3012 en ejecuciones independientes. El proyecto de prueba no contiene pantallas ni lógica real de los equipos.
- [x] Copia y restauración reales en la misma instancia desechable, con eliminación de un marcador posterior al snapshot y comprobación de la versión de clave. Cierre del proceso y limpieza del directorio.
- [x] Certificado de prueba con IP privada, rechazo de SAN incorrecto, controles de red y archivos simulados de cgroups. La prueba local de Windows adaptó la comprobación de PID a netstat y usó el CLI nativo. El flujo integral de Ubuntu conserva ss, permisos Unix y systemd.

### Medición local del 13 de diciembre de 2026

[Diez muestras de Windows](resultados/windows-carga.json) para 960 operaciones HTTPS, 480 por identidad, sin errores finales. Solo se mide el proceso OpenBao de prueba. Una fila de carga representa 120 solicitudes, mitad KV y mitad Transit. La CPU se expresa en porcentaje de un núcleo. En Windows se observa el conjunto de trabajo del proceso.

| Grupo | Concurrencia | CPU % | Memoria máxima observada MiB | p95 ms | p99 ms |
|---|---:|---:|---:|---:|---:|
| G1 | Reposo | 0,00 | 72,73 | — | — |
| G1 | 20 | 50,59 | 78,88 | 18,67 | 21,52 |
| G12 | Reposo | 0,00 | 73,83 | — | — |
| G12 | 20 | 89,99 | 84,66 | 25,53 | 27,92 |

Las corridas de concurrencia alta duraron fracciones de segundo. La granularidad del reloj y el orden de las muestras influyen en CPU y memoria. Los resultados demuestran ejecución de la prueba. No permiten elegir cuotas definitivas ni extrapolar capacidad de producción.
