# P4 · Lista de entrega y límites de validación

**Base del trabajo** 062d479, rama jhon10-a. El repositorio contiene la implementación del servicio y ejemplos de aplicación. Las casillas pendientes requieren la VM de destino o el código de los compañeros.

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

## Pendiente en Ubuntu VMware y con los equipos

- [ ] Confirmar versión y cambios locales, revisar el [procedimiento de instalación](instalacion-ubuntu.md) y ejecutar `python3 tests/validate.py` sin sudo. Adjuntar la carpeta nueva revisada, incluido resultado.json. Si figura APROBADO_CON_ADVERTENCIAS, documentar los recursos no verificables de cgroups.txt. Para acreditar las cuotas del perfil se requiere APROBADO con `--require-limits`.
- [ ] Revisar permisos 0600 y 0700, ambas ejecuciones del sandbox, auditoría, ausencia de archivos temporales y puertos 18200 y 18201 libres al finalizar.
- [ ] Verificar las unidades con systemd, copia por el timer, SHA-256, copia externa y caducidad del SecretID. Registrar responsables de custodia y recuperación.
- [ ] Medir cgroups efectivos, repetir carga y comparar reposo con carga. Si se instala el perfil de cuotas, repetir con `--require-limits`. Documentar cualquier evento de presión u OOM.
- [ ] Registrar recuperación de un fallo real o ensayo autorizado en laboratorio. Separar tiempo de reinicio, intervención Shamir y recuperación funcional.
- [ ] Si hay otras máquinas, comprobar IP y SAN, CA local, acceso desde las dos VM permitidas y denegación desde otra. No publicar la API.
- [ ] Ejecutar una operación de negocio con [G1](integracion-g1.md) y otra con [G12](integracion-g12.md). Confirmar campos reales, usuarios distintos, control de acceso de aplicación y ausencia de secretos en el navegador.
- [ ] Antes de distribuir, excluir .env, claves, credenciales, snapshots, dumps y logs de auditoría. No adjuntar capturas de inicialización ni tokens.
