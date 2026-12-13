# HTTPS entre máquinas virtuales

Ejemplo para una red VMware host-only sin reenvío de puertos. P4 usa 192.168.56.10, G1 usa 192.168.56.11 y G12 usa 192.168.56.12. Sustituya direcciones e interfaz por las de la VM. Mantenga el perfil local si los procesos comparten máquina. El generador solo admite IPv4 RFC1918 y mantiene el clúster en loopback. Use una IP estable.

## Identidad del servidor

Solicite a la CA interna un certificado de servidor para la IP privada exacta. Para prepararlo en P4 use un directorio privado fuera del repositorio. No envíe la clave privada a la CA.

```bash
umask 077
TLS="$(mktemp -d "$HOME/p4-tls.XXXXXXXX")"
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -keyout "$TLS/server.key" -out "$TLS/server.csr" -subj '/CN=p4.interno' \
  -addext 'subjectAltName=IP:192.168.56.10' -addext 'extendedKeyUsage=serverAuth'
```

Entregue solo el CSR. Deposite el certificado firmado en `$TLS/server.crt` y el certificado público de la CA en `$TLS/ca.crt`. Se presupone una CA de laboratorio que firma directamente. Verifique la huella de la CA por otro canal. Conserve el material privado bajo control del operador. Ejecute desde la raíz del proyecto.

```bash
python3 scripts/private-profile.py 192.168.56.10 --ca "$TLS/ca.crt" \
  --cert "$TLS/server.crt" --key "$TLS/server.key" > "$TLS/private.hcl"
```

Continúe solo si el comando termina con éxito. Verifica confianza, SAN de IP, uso como servidor, vigencia restante superior a un día y correspondencia de clave. El archivo generado conserva Raft, auditoría y TLS del perfil server.

## Firewall antes de cambiar el listener

Use la consola VMware. Revise `ip -br addr` y `sudo ufw status numbered`. Quite permisos anteriores amplios sobre 8200. Si administra por SSH, conserve previamente una regla limitada a su host de administración. Ejemplo para la interfaz privada ens37 y UFW con política de entrada restrictiva.

```bash
sudo ufw default deny incoming
sudo ufw allow in on ens37 from 192.168.56.11 to 192.168.56.10 port 8200 proto tcp
sudo ufw allow in on ens37 from 192.168.56.12 to 192.168.56.10 port 8200 proto tcp
sudo ufw enable
sudo ufw status verbose
```

No abra 8201 ni publique 8200 mediante NAT. 3001 y 3012 son puertos de las aplicaciones, nunca credenciales ni filtros de identidad. La UI comparte el listener de la API.

## Activación controlada en una VM ya instalada

Prepare copia Raft, las participaciones para desbloquear y una ventana de mantenimiento. No aplique sobre el servicio si la generación o el firewall fallaron.

```bash
(
 set -eu
 test -s "$TLS/private.hcl"
 OLD="$(sudo mktemp -d /root/p4-perfil.XXXXXXXX)"
 echo "Respaldo del perfil en $OLD"
 sudo cp -a /etc/openbao/openbao.hcl /etc/openbao/server-ca.crt /opt/openbao/tls "$OLD/"
 sudo install -o openbao -g openbao -m 0600 "$TLS/server.key" /opt/openbao/tls/server.key
 sudo install -o openbao -g openbao -m 0644 "$TLS/server.crt" /opt/openbao/tls/server.crt
 sudo install -m 0644 "$TLS/ca.crt" /etc/openbao/server-ca.crt
 sudo install -o root -g openbao -m 0640 "$TLS/private.hcl" /etc/openbao/openbao.hcl
 sudo systemctl restart openbao
)
export BAO_ADDR=https://192.168.56.10:8200
export BAO_CACERT=/etc/openbao/server-ca.crt
./scripts/unseal.sh
./scripts/status.sh
```

Actualice también .env, la dirección del timer y los archivos de aplicación. La VM deja de escuchar en 127.0.0.1:8200. Distribuya solo la CA pública a los clientes y use su ruta local. Desde cada origen permitido pruebe `curl -fsS --cacert /etc/p4/ca.crt https://192.168.56.10:8200/v1/sys/seal-status`. Confirme que una tercera VM no conecta y que una CA o nombre incorrectos fallan. Un sello activo requiere intervención de los custodios. Para revertir, restaure el HCL, el certificado de confianza y la carpeta TLS guardados conservando propietarios, reinicie y desbloquee. Reinstalar el perfil server reemplaza el HCL privado.
