// Local launcher for private releases. Use the host's embedding API so older
// builds can relay World Chat without enabling the management API.
import { createServer } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import { pathToFileURL } from 'node:url';

const entry = pathToFileURL(process.argv[2]);
const { startDedicatedServer } = await import(new URL('dedicated.ts', entry));
const { chatText } = await import(new URL('../src/shared/netProtocol.ts', entry));
const { ASEANCITY_BRIDGE_TOKEN: token, ASEANCITY_WEBHOOK_SECRET: secret } = process.env;
if (!token || !secret || token === secret) throw Error('Missing ASEAN City Discord credentials');
const bearer = Buffer.from('Bearer ' + token);
const targets = JSON.parse(process.env.WEBHOOKS ?? '[]');
targets.push({
  id: 'amc-discord', url: 'http://127.0.0.1:7012/webhooks/aseancity', secret,
  // Older builds use announcements for inbound messages. Never reflect them.
  events: ['chat.message', 'player.joined', 'player.left', 'player.world_changed',
    'server.started', 'server.stopping', 'server.admission'],
});
const host = await startDedicatedServer({ ...process.env, WEBHOOKS: JSON.stringify(targets) });
const game = host.convoy();
const native = typeof game.discordMessage === 'function';
console.log('ASEAN City Discord relay:', native ? 'native chat' : 'announcement compatibility');

const api = createServer(async (req, res) => {
  const reply = (status, data) => res.writeHead(status, {
    'Content-Type': 'application/json', 'Cache-Control': 'no-store',
  }).end(JSON.stringify(data));
  try {
    if (req.method === 'GET' && req.url === '/api/v1/status') {
      const response = await fetch('http://127.0.0.1:' + host.port + '/api/v1/status', {
        redirect: 'error', signal: AbortSignal.timeout(3000),
      });
      return reply(response.status, await response.json());
    }
    const auth = Buffer.from(req.headers.authorization ?? '');
    if (auth.length !== bearer.length || !timingSafeEqual(auth, bearer))
      return reply(401, { error: 'unauthorized' });
    if (req.method === 'GET' && req.url === '/api/v1/discord/players') {
      const players = game.players().filter(p => p.world !== 'private_shift')
        .map(({ id, name, world }) => ({ id, name, world }));
      return reply(200, { players });
    }
    if (req.method !== 'POST' || req.url !== '/api/v1/discord/chat')
      return reply(404, { error: 'unknown_route' });
    if (!/^application\/json(;|$)/i.test(req.headers['content-type'] ?? ''))
      return reply(415, { error: 'expected_json' });
    const size = Number(req.headers['content-length']);
    if (!(size > 0 && size <= 8192)) return reply(413, { error: 'invalid_size' });
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    const name = chatText(body?.name);
    const text = chatText(body?.text);
    if (!name || name.length > 64 || !text) return reply(400, { error: 'invalid_chat' });
    let recipients;
    if (native) {
      recipients = game.discordMessage(name, text);
    } else {
      const line = '[Discord] ' + name + ': ' + text;
      const clipped = line.length > 240 ? line.slice(0, 239).replace(/[\uD800-\uDBFF]$/, '') + '…' : line;
      recipients = game.announce(clipped, null);
    }
    return reply(200, { recipients });
  } catch {
    return reply(400, { error: 'invalid_request' });
  }
});
api.listen(7013, '127.0.0.1');
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.once(signal, async () => {
    api.close();
    api.closeAllConnections();
    await host.close();
  });
}
