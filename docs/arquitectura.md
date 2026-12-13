# Arquitectura

El proceso Node o Astro SSR autentica su propia identidad AppRole. Consulta KV v2 y usa Transit sobre una clave exclusiva. El texto cifrado se almacena en la aplicación. El navegador solo accede al backend de su grupo. El perfil privado cambia el listener de la API y conserva 8201 en loopback. El rol separado p4-backup alimenta el timer opcional de snapshots. El siguiente dibujo representa el perfil local.

```
                      Ubuntu 24.04 (WSL2 o Server)
 ┌──────────────────────────────────────────────────────────────────┐
 │  systemd ── openbao.service (paquete oficial + drop-in 10-local) │
 │                 │ usuario: openbao (sin shell, sin login)        │
 │                 ▼                                                │
 │   bao server -config=/etc/openbao/openbao.hcl                    │
 │     listener 127.0.0.1:8200  (API + UI /ui/)                     │
 │     storage  raft → /opt/openbao/data      (0700, openbao)       │
 │     audit    file → /var/log/openbao/audit.log                   │
 │                 ▲                          ▲                     │
 │   AppRole login │                          │ AppRole login       │
 │   G1 (3001) ────┘                          └──── G12 (3012)      │
 │   lee secret/g1-control-financiero/*       lee secret/g12-lexflow/* │
 └──────────────────────────────────────────────────────────────────┘
        PostgreSQL 16 de Windows: opcional, solo para pruebas de integración
```

## Decisiones

| Decisión | Motivo |
|---|---|
| Paquete APT oficial (`pkgs.openbao.org/deb`) | Actualizaciones con `apt`, firma GPG verificada, sin Docker. |
| Servicio del paquete + *drop-in* | No se mantiene una unidad propia; el paquete ya trae `ProtectSystem`, `PrivateTmp`, `NoNewPrivileges`, `MemorySwapMax=0`. |
| Raft (almacenamiento integrado) | No requiere PostgreSQL ni otro servicio. Nodo único; ampliable. |
| KV v2 en `secret/` | Versionado de secretos, rollback y recuperación de borrados. |
| Transit en `transit/` | AES-256-GCM por sistema, uso sin exportar claves y rotación administrativa. |
| AppRole (un rol por sistema) | Es la autenticación pensada para aplicaciones (role_id + secret_id), con tokens de corta vida. |
| Auditoría declarativa en `openbao.hcl` | OpenBao 2.7 no deja habilitarla por API. |
| Sin `disable_mlock` | Campo no soportado en 2.7 (genera un WARN). |
| Raft requiere `cluster_addr` | Obligatorio en la documentación de Raft; se fija en 8201. |
| Bóveda sellada al arrancar | Diseño de Shamir: las claves nunca están en el servidor. |

## Puertos

| Puerto | Uso | Exposición |
|---|---|---|
| 8200 | API y UI de OpenBao | Solo 127.0.0.1 |
| 8201 | Tráfico de clúster Raft (nodo único) | Solo 127.0.0.1 |
| 3001 | Aplicación G1 Control Financiero | La define G1 |
| 3012 | Aplicación G12 LexFlow | La define G12 |

## Datos y permisos en el sistema

| Ruta | Propietario | Modo | Contenido |
|---|---|---|---|
| `/etc/openbao/openbao.hcl` | root:openbao | 0640 | Configuración |
| `/etc/openbao/openbao.env` | root:openbao | 0640 | Variables del servicio (vacío) |
| `/opt/openbao/data` | openbao:openbao | 0700 | Datos Raft cifrados |
| `/opt/openbao/tls/` | openbao:openbao | 0700 | Solo perfil server |
| `/var/log/openbao/` | openbao:openbao | 0750 | Auditoría |
| `/etc/systemd/system/openbao.service.d/10-local.conf` | root | 0644 | Endurecimiento adicional |
