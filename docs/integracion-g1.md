# G1 Control Financiero · Integración con P4

El backend escucha en **3001**. El único consumidor de OpenBao es el proceso de servidor. La identidad AppRole, la política y la clave Transit se llaman `g1-control-financiero`. El backend no debe tener acceso a los archivos de `g12-lexflow`.

## Entrega del operador

Ejecute en P4 `./scripts/approle-credentials.sh g1` con admin-secretos. El archivo se genera en `~/.config/vault-gestion-claves/g1-control-financiero.env`. Transfiéralo por un canal privado al usuario de servicio g1, con modo 0600 y directorio propio 0700. No lo coloque en src, public, Git ni en la raíz del frontend. Distribuya la CA pública con huella verificada. No entregue claves de desbloqueo ni tokens de administración.

| Campo dentro del archivo | Valor |
|---|---|
| BAO_ADDR | `https://127.0.0.1:8200` si comparte VM, o `https://192.168.56.10:8200` en la [red privada propuesta](red-privada.md) |
| BAO_CACERT | Ruta local de la CA de P4 en ese servidor, por ejemplo `/etc/p4/ca.crt` |
| BAO_ROLE_ID, BAO_SECRET_ID | Valores generados por el operador para esta aplicación |
| BAO_SECRET_PREFIX | `secret/data/g1-control-financiero` |

Los nombres y tipos de los datos de demostración son una propuesta. `app` contiene app_port como cadena "3001", jwt_secret y api_key_externa. `database` contiene db_host, db_port, db_name, db_user y db_password. Confirmar antes de usar con datos reales. Para registros financieros, acordar qué campos se cifran y qué consultas necesitan esos datos.

## Prueba sin mostrar secretos

Desde la raíz de P4 en el backend de ensayo, con los datos de demo ya cargados y un archivo configurado para esta máquina:

```bash
export P4_CREDENTIALS_FILE=/etc/p4/g1/g1-control-financiero.env
export P4_GROUP=g1-control-financiero
export PORT=3001
./examples/curl/read-secret.sh "$P4_CREDENTIALS_FILE" app
python3 examples/python/openbao_client.py "$P4_CREDENTIALS_FILE" database
node examples/node/openbao-client.js "$P4_CREDENTIALS_FILE" app
```

Los ejemplos prueban ida y vuelta con texto ficticio, revocan su token al terminar y no imprimen los datos. La aplicación real debe reutilizar un cliente por proceso. Instale el paquete Node desde la raíz de la aplicación, indicando la ruta local del proyecto P4.

```bash
P4="$HOME/vault-gestion-claves"
npm install --install-links "$P4/examples/node"
```

Conserve esa ruta relativa en despliegues que usen dependencias locales o distribuya el paquete privado al entorno de compilación. El paquete debe estar presente en node_modules del servidor en ejecución.

```js
// Módulo CommonJS del backend. Nunca importar desde componentes de navegador.
const { OpenBaoClient } = require('@p4/openbao-client');
const vault = OpenBaoClient.fromFile(process.env.P4_CREDENTIALS_FILE, 'g1-control-financiero');

async function cargarConfiguracion() {
  const db = await vault.readSecret('database');
  // Entregar db directamente al controlador de la base de datos.
  if (!db.db_password) throw new Error('Configuración incompleta');
}
async function protegerCampo(texto) {
  return vault.encrypt(texto);
}
async function recuperarCampo(cifrado) {
  return vault.decrypt(cifrado);
}
module.exports = { cargarConfiguracion, protegerCampo, recuperarCampo, cerrar: () => vault.close() };
```

Guarde el texto cifrado íntegro con su versión en la base de datos. No lo convierta en un número ni elimine el prefijo. Controle primero la autorización de usuario en la aplicación. No exponga un servicio de descifrado arbitrario.

## Astro 5 con servidor Node

Requiere un adaptador de servidor. Si el sitio es estático, mantenga las llamadas en su backend Node externo. En un proyecto Astro 5 con `@astrojs/node` 9 y el paquete de P4 ya instalado, integre `output: 'server'` y `adapter: node({mode:'standalone'})` en astro.config.mjs, importando node desde `@astrojs/node`. Conserve la configuración propia del equipo.

```bash
mkdir -p src/lib/astro src/pages/api
cp -n "$P4/examples/astro/openbao.server.mjs" src/lib/astro/
cp -n "$P4/examples/astro/ready.js" src/pages/api/
npm run build
HOST=127.0.0.1 PORT=3001 node dist/server/entry.mjs
```

Confirme que los archivos de destino no estaban ocupados. Defina P4_GROUP y P4_CREDENTIALS_FILE en el entorno del servicio al arrancar. Ninguna variable debe llevar PUBLIC_. El módulo lee los parámetros con astro:env/server. Desde otra terminal ejecute `curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3001/api/ready`. Se espera 204 con app accesible o 503 sin datos internos. Restrinja esta ruta a supervisión interna. No serialice secretos como props, HTML, JS, errores, trazas o cuerpos de respuesta.

## Contrato HTTP

| Método | Ruta bajo /v1 | Uso |
|---|---|---|
| POST | auth/approle/login | role_id y secret_id. Usar auth.client_token y lease_duration |
| POST | auth/token/renew-self | Renovar token propio si es renovable |
| POST | auth/token/revoke-self | Cierre de cliente |
| GET | secret/data/g1-control-financiero/app | Configuración desde data.data |
| GET | secret/data/g1-control-financiero/database | Credenciales desde data.data |
| GET | secret/metadata/g1-control-financiero/?list=true | Nombres propios |
| POST | transit/encrypt/g1-control-financiero | plaintext en Base64 UTF-8, devuelve data.ciphertext |
| POST | transit/decrypt/g1-control-financiero | ciphertext completo, devuelve data.plaintext en Base64 |

Después del login se utiliza X-Vault-Token por HTTPS. Node renueva al 80 % de la concesión y Python al volver a solicitar datos desde ese punto. Si la renovación ya no está permitida, se autentican de nuevo. Un 403 de acceso se comunica al llamador. Si el token ha dejado de ser válido se invalida la caché para la siguiente llamada. Los GET tienen hasta tres intentos ante errores transitorios, con espera de 100 y 200 ms. Se aplica un límite de 10 s por intento de red, sin repetir automáticamente POST. No arranque con contraseñas de prueba si falla la bóveda.

## Aceptación del equipo

Verificar una operación real de G1 Control Financiero, ausencia de datos sensibles en navegador y logs, separación de usuarios, recarga de credenciales y recuperación tras indisponibilidad. Al cambiar SecretID, desplegar el archivo nuevo, reiniciar el proceso, verificar la operación y retirar el anterior por accessor. Las lecturas cruzadas y las negativas de escritura se ensayan únicamente en el sandbox.
