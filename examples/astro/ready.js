// Copiar a src/pages/api/ready.js. No admite rutas ni datos enviados por el usuario.
import { vault } from '../../lib/astro/openbao.server.mjs';
export const prerender = false;

export async function GET() {
  let status = 503;
  try {
    const app = await vault().readSecret('app');
    if (app && Object.keys(app).length) status = 204;
  } catch {
    // No enviar mensajes internos, credenciales ni datos de KV.
  }
  return new Response(null, { status, headers: { 'Cache-Control': 'no-store' } });
}
