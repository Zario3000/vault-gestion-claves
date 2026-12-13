'use strict';
// Node >=18. Una instancia por identidad y proceso de servidor.
const fs = require('node:fs');
const http = require('node:http');
const https = require('node:https');
const { setTimeout: wait } = require('node:timers/promises');

class BaoError extends Error {
  constructor(status = 0) {
    super(status ? 'OpenBao HTTP ' + status : 'OpenBao no disponible o respuesta invalida');
    this.status = status;
  }
}

class OpenBaoClient {
  #addr; #credentials; #key; #ca; #token; #pending; #timer;
  #refresh = 0; #expiry = 0; #renewable = false; #closed = false;

  constructor({ addr, roleId, secretId, secretPrefix, cacert, expectedGroup }) {
    const match = /^secret\/data\/(g1-control-financiero|g12-lexflow)$/.exec(secretPrefix);
    if (!match || (expectedGroup && expectedGroup !== match[1]) || !roleId || !secretId ||
        !(/^https:\/\/[a-zA-Z0-9.-]+(:\d+)?\/?$/.test(addr) ||
          /^http:\/\/127\.0\.0\.1:(8200|18200)\/?$/.test(addr))) {
      throw new Error('Configuracion de OpenBao invalida');
    }
    this.#addr = new URL(addr);
    this.#credentials = { role_id: roleId, secret_id: secretId };
    this.#key = match[1];
    if (cacert) this.#ca = fs.readFileSync(cacert);
  }

  static fromFile(file, expectedGroup) {
    const env = Object.create(null);
    for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
      const i = line.indexOf('=');
      if (i > 0 && !line.startsWith('#')) env[line.slice(0, i)] = line.slice(i + 1).trim();
    }
    if (expectedGroup && !env.BAO_ADDR?.startsWith('https://')) throw new Error('HTTPS requerido');
    return new OpenBaoClient({ addr: env.BAO_ADDR, roleId: env.BAO_ROLE_ID,
      secretId: env.BAO_SECRET_ID, secretPrefix: env.BAO_SECRET_PREFIX,
      cacert: env.BAO_CACERT, expectedGroup });
  }

  #send(path, body, token) {
    const transport = this.#addr.protocol === 'https:' ? https : http;
    return new Promise((resolve, reject) => {
      const headers = { 'Content-Type': 'application/json' };
      if (token) headers['X-Vault-Token'] = token;
      const req = transport.request(new URL('/v1/' + path, this.#addr), {
        method: body ? 'POST' : 'GET', headers, ca: this.#ca, rejectUnauthorized: true,
        signal: AbortSignal.timeout(10000),
      }, res => {
        let size = 0;
        const chunks = [];
        res.on('error', () => reject(new BaoError()));
        res.on('data', chunk => {
          size += chunk.length;
          if (size > 4 * 1024 * 1024) res.destroy(new BaoError());
          else chunks.push(chunk);
        });
        res.on('end', () => {
          if (res.statusCode === 204) return resolve({});
          if (res.statusCode !== 200) return reject(new BaoError(res.statusCode));
          try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8'))); }
          catch { reject(new BaoError()); }
        });
      });
      req.on('error', () => reject(new BaoError()));
      req.end(body ? JSON.stringify(body) : undefined);
    });
  }

  async #request(path, body, token) {
    // Solo repetir lecturas seguras. Nunca repetir automaticamente un POST.
    for (let n = 0; ; n++) {
      try { return await this.#send(path, body, token); }
      catch (err) {
        if (body || n >= 2 || ![0, 429, 502, 503, 504].includes(err.status)) throw err;
        await wait(100 * 2 ** n);
      }
    }
  }

  async #authenticate() {
    let auth;
    if (this.#renewable && Date.now() < this.#expiry) {
      try {
        ({ auth } = await this.#request('auth/token/renew-self', {}, this.#token));
      } catch (err) {
        if (![400, 403].includes(err.status)) throw err;
      }
    }
    if (!auth) ({ auth } = await this.#request('auth/approle/login', this.#credentials));
    if (!auth?.client_token || !(auth.lease_duration > 0)) throw new BaoError();
    this.#token = auth.client_token;
    const ttl = auth.lease_duration * 1000;
    this.#renewable = auth.renewable === true;
    this.#expiry = Date.now() + ttl;
    this.#refresh = this.#expiry - ttl * 0.2;
    clearTimeout(this.#timer);
    if (!this.#closed && this.#renewable) {
      // Tras un error la siguiente operacion reintenta, sin bucle de fondo.
      this.#timer = setTimeout(() => this.login().catch(() => {}), Math.ceil(ttl * 0.8));
      this.#timer.unref();
    }
  }

  async login() {
    if (this.#closed) throw new Error('Cliente cerrado');
    if (Date.now() < this.#refresh) return;
    this.#pending ??= this.#authenticate().finally(() => { this.#pending = undefined; });
    await this.#pending;
  }

  async #use(path, body) {
    await this.login();
    const token = this.#token;
    try { return (await this.#request(path, body, token)).data; }
    catch (err) {
      if (err.status === 403 && token === this.#token) {
        // Un permiso denegado no debe provocar un nuevo login si el token sigue vivo.
        try { await this.#request('auth/token/lookup-self', undefined, token); }
        catch (lookup) {
          if (lookup.status === 403 && token === this.#token) {
            clearTimeout(this.#timer);
            this.#refresh = this.#expiry = 0;
          }
        }
      }
      throw err;
    }
  }

  async readSecret(name) {
    if (!/^[a-zA-Z0-9_-]+$/.test(name) || typeof name !== 'string') throw new Error('Nombre invalido');
    return (await this.#use('secret/data/' + this.#key + '/' + name)).data;
  }
  async encrypt(value) {
    const plaintext = Buffer.from(value, 'utf8').toString('base64');
    return (await this.#use('transit/encrypt/' + this.#key, { plaintext })).ciphertext;
  }
  async decrypt(ciphertext) {
    const result = await this.#use('transit/decrypt/' + this.#key, { ciphertext });
    return Buffer.from(result.plaintext, 'base64').toString('utf8');
  }
  async close() {
    this.#closed = true;
    clearTimeout(this.#timer);
    await this.#pending;
    const token = this.#token;
    this.#token = undefined;
    if (token) await this.#request('auth/token/revoke-self', {}, token);
  }
}

async function main() {
  const client = OpenBaoClient.fromFile(process.argv[2]);
  try {
    const data = await client.readSecret(process.argv[3] || 'database');
    if (!Object.keys(data).length || await client.decrypt(await client.encrypt('demo')) !== 'demo') {
      throw new BaoError();
    }
    console.log('Node: KV y Transit correctos');
  } finally { await client.close(); }
}
if (require.main === module) main().catch(() => { console.error('Fallo del cliente Node'); process.exitCode = 1; });
module.exports = { OpenBaoClient, BaoError };
