// Astro >= 5 con adaptador Node. Importar unicamente en rutas de servidor.
import { getSecret } from 'astro:env/server';
import { createRequire } from 'node:module';
const { OpenBaoClient } = createRequire(import.meta.url)('@p4/openbao-client');

let client;
export function vault() {
  if (!import.meta.env.SSR) throw new Error('Solo disponible en servidor');
  const group = getSecret('P4_GROUP');
  if (!['g1-control-financiero', 'g12-lexflow'].includes(group)) throw new Error('Grupo invalido');
  return client ??= OpenBaoClient.fromFile(getSecret('P4_CREDENTIALS_FILE'), group);
}
