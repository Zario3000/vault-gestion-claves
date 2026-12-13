#!/usr/bin/env node
/**
 * Cliente minimo de OpenBao por API HTTP para Node.js >= 18 (usa fetch nativo,
 * sin dependencias). Util si G1 (puerto 3001) o G12 (puerto 3012) son Node/Express.
 *
 * NOTA: ejemplo no ejecutado en este entorno (Node no esta instalado en la
 * maquina de desarrollo). Su logica replica examples/python/openbao_client.py.
 *
 * Uso de demostracion (no imprime valores):
 *   node openbao-client.js ~/.config/vault-gestion-claves/g12-lexflow.env database
 *
 * Variables esperadas (las del archivo generado por approle-credentials.sh):
 *   BAO_ADDR, BAO_ROLE_ID, BAO_SECRET_ID, BAO_SECRET_PREFIX
 * Con HTTPS y certificado propio, ejecute Node con NODE_EXTRA_CA_CERTS=<ruta del CA>.
 */
'use strict';
const fs = require('node:fs');
const os = require('node:os');

function loadEnvFile(path) {
  const env = {};
  for (const line of fs.readFileSync(path, 'utf8').split('\n')) {
    const t = line.trim();
    if (!t || t.startsWith('#') || !t.includes('=')) continue;
    const i = t.indexOf('=');
    env[t.slice(0, i).trim()] = t.slice(i + 1).trim();
  }
  return env;
}

class OpenBaoClient {
  constructor({ addr, roleId, secretId, secretPrefix }) {
    this.addr = addr.replace(/\/$/, '');
    this.roleId = roleId;
    this.secretId = secretId;
    this.prefix = secretPrefix.replace(/^\/|\/$/g, '');
    this.token = null;
    this.expiresAt = 0;
  }

  async #request(method, path, body, auth = true) {
    const headers = { 'Content-Type': 'application/json' };
    if (auth) headers['X-Vault-Token'] = this.token;
    const res = await fetch(`${this.addr}/v1/${path}`, {
      method,
      headers,
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(10_000),
    });
    if (res.status === 403) throw new Error(`403: sin permiso para ${path}`);
    if (!res.ok) throw new Error(`HTTP ${res.status} en ${path}`);
    return res.json();
  }

  async login() {
    const { auth } = await this.#request(
      'POST', 'auth/approle/login',
      { role_id: this.roleId, secret_id: this.secretId }, false,
    );
    this.token = auth.client_token;
    this.expiresAt = Date.now() + auth.lease_duration * 800; // 80 % de la vida
  }

  async readSecret(name) {
    if (!this.token || Date.now() >= this.expiresAt) await this.login();
    const body = await this.#request('GET', `${this.prefix}/${name}`);
    return body.data.data; // KV v2: data.data
  }
}

async function main() {
  const file = process.argv[2];
  if (!file) { console.error('Uso: node openbao-client.js <archivo.env> [secreto]'); process.exit(1); }
  const env = loadEnvFile(file.replace(/^~/, os.homedir()));
  const name = process.argv[3] || 'database';
  const client = new OpenBaoClient({
    addr: env.BAO_ADDR, roleId: env.BAO_ROLE_ID,
    secretId: env.BAO_SECRET_ID, secretPrefix: env.BAO_SECRET_PREFIX,
  });
  const secret = await client.readSecret(name);
  console.log(`Secreto '${name}' leido correctamente. Campos:`, Object.keys(secret).sort());
  // En una aplicacion real: usar secret.db_password, etc. NUNCA imprimirlos ni registrarlos.
}

if (require.main === module) main().catch((e) => { console.error(e.message); process.exit(1); });
module.exports = { OpenBaoClient };
