'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const { once } = require('node:events');
const { OpenBaoClient } = require('../examples/node/openbao-client.js');
const options = { addr: 'http://127.0.0.1:18200', roleId: 'demo', secretId: 'demo',
  secretPrefix: 'secret/data/g1-control-financiero' };

test('rechaza HTTP remoto, grupos cruzados y nombres con rutas', async () => {
  assert.throws(() => new OpenBaoClient({ ...options, addr: 'http://192.168.1.1:8200' }));
  assert.throws(() => new OpenBaoClient({ ...options, expectedGroup: 'g12-lexflow' }));
  const client = new OpenBaoClient(options);
  await assert.rejects(client.readSecret('../otro'));
  assert.equal(JSON.stringify(client), '{}');
});

test('20 lectores, renovacion, TTL maximo, reintentos y cierre', async () => {
  let logins = 0, renewals = 0, attempts = 0, revoked = 0;
  let mode = 'ok';
  const server = http.createServer((req, res) => {
    req.resume();
    const reply = (status, data) => { res.writeHead(status); res.end(JSON.stringify(data)); };
    if (req.url.endsWith('/login')) logins++;
    else if (req.url.endsWith('/renew-self')) {
      renewals++;
      if (renewals > 1) return reply(400, {});
    } else if (req.url.endsWith('/revoke-self')) { revoked++; return reply(204); }
    else if (req.url.endsWith('/lookup-self')) return reply(200, {});
    else {
      attempts++;
      if (mode === 'busy') return reply(503, {});
      if (mode === 'denied') return reply(403, {});
      if (mode === 'redirect') return reply(307, {});
      return reply(200, {data: {data: {demo: true}}});
    }
    reply(200, {auth: {client_token: 'demo', renewable: true, lease_duration: 3600}});
  });
  server.listen(18200, '127.0.0.1');
  await once(server, 'listening');
  const client = new OpenBaoClient(options);
  const clock = Date.now;
  let now = clock();
  Date.now = () => now;
  try {
    const burst = () => Promise.all(Array.from({length: 20}, () => client.readSecret('app')));
    await burst();
    assert.equal(logins, 1);
    assert.equal(attempts, 20);
    now += 2900000;
    await burst();
    assert.equal(renewals, 1);
    now += 2900000;
    await burst();
    assert.equal(logins, 2);
    assert.equal(renewals, 2);
    for (const [failure, count] of [['busy',3], ['denied',1], ['redirect',1]]) {
      attempts = 0;
      mode = failure;
      await assert.rejects(client.readSecret('app'));
      assert.equal(attempts, count);
    }
    assert.equal(logins, 2);
    await client.close();
    assert.equal(revoked, 1);
    await assert.rejects(client.readSecret('app'));
  } finally {
    Date.now = clock;
    server.close();
    server.closeAllConnections();
  }
});
