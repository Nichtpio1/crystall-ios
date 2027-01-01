// Crystall's relay: "Let others watch" between two networks. Mobile networks and most routers let nobody in from outside, so
// the player's device and the friend's both call here, and this passes on what they say. It is encrypted from one device to
// the other with a key made from the invite code (Natives/pclink/link.m): nothing here can read it, and nobody learns the
// other one's address. Natives/pclink/far.m is the other side of all this.
//   A room is the player's side. Its name is the SHA-256 of a secret that only their device has.
//   WS     /room/<name>/host         the player waits here (x-crystall-key: the secret). Hears {"open": n}: somebody is there
//   WS     /room/<name>/take?n=...   the player's end for that one
//   WS     /room/<name>/join         the friend's end. Hears "go" once the player has taken it
//   A code's place is a name made from the invite code, slowly (invite.m). The code itself never comes here.
//   PUT    /code/<place>             with the secret: this code leads to that secret's room
//   GET    /code/<place>             which room      DELETE: with the secret
import { DurableObject } from 'cloudflare:workers';

const NAME = /^[0-9a-f]{64}$/, MOST = 12, LARGEST = 300000, HOURS = 12;
const say = (text, status) => new Response(text, { status, headers: { 'cache-control': 'no-store', 'x-content-type-options': 'nosniff' } });
const hex = data => [...new Uint8Array(data)].map(b => b.toString(16).padStart(2, '0')).join('');

// Someone who tries again and again waits. Counted by each of Cloudflare's computers for itself: a brake, not a wall.
// What keeps strangers out is the number of codes (600 billion) and the encryption
const calls = new Map();
let minute = 0;
function tooMany(request) {
  const now = Math.floor(Date.now() / 60000), who = request.headers.get('cf-connecting-ip') || '';
  if (now !== minute || calls.size > 20000) { calls.clear(); minute = now; }
  const n = (calls.get(who) || 0) + 1;
  calls.set(who, n);
  return n > 90;
}

export class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
  }

  // ---- a code's place
  async lead(room) {
    const now = Date.now(), at = await this.ctx.storage.get('at');
    // Whoever knows a code must not send the next friend somewhere else
    if (at && at.until > now && at.room !== room) return false;
    await this.ctx.storage.put('at', { room, until: now + HOURS * 3600000 });
    await this.ctx.storage.setAlarm(now + HOURS * 3600000);
    return true;
  }
  async where() {
    const at = await this.ctx.storage.get('at');
    return at && at.until > Date.now() ? at.room : null;
  }
  async leave(room) { if (await this.where() === room) await this.ctx.storage.deleteAll(); }
  async alarm() { await this.ctx.storage.deleteAll(); }

  // ---- a room
  async fetch(request) {
    const url = new URL(request.url), what = url.pathname.split('/')[3], all = tag => this.ctx.getWebSockets(tag);
    const open = (data, tags) => {
      const [theirs, ours] = Object.values(new WebSocketPair());
      this.ctx.acceptWebSocket(ours, tags);
      ours.serializeAttachment(data);
      return [new Response(null, { status: 101, webSocket: theirs }), ours];
    };
    if (what === 'host') {
      for (const old of all('host')) old.close(4000, 'again'); // the same device after its network changed
      return open({ kind: 'host' }, ['host'])[0];
    }
    if (what === 'join') {
      const host = all('host')[0];
      if (!host) return say('nobody', 404);
      if (all('join').length >= MOST) return say('full', 429);
      const n = crypto.randomUUID(), [answer] = open({ kind: 'join', n }, ['join', 'join' + n]);
      host.send(JSON.stringify({ open: n }));
      return answer;
    }
    const n = url.searchParams.get('n') || '', friend = all('join' + n)[0];
    if (!friend || all('take' + n).length) return say('gone', 404);
    const [answer] = open({ kind: 'take', n }, ['take', 'take' + n]);
    friend.send('go');
    return answer;
  }
  other(ws) {
    const { kind, n } = ws.deserializeAttachment() || {};
    return kind === 'join' || kind === 'take' ? this.ctx.getWebSockets((kind === 'join' ? 'take' : 'join') + n)[0] : undefined;
  }
  async webSocketMessage(ws, message) {
    if ((typeof message === 'string' ? message.length * 5000 : message.byteLength) > LARGEST) return ws.close(1009, 'too large');
    try { this.other(ws)?.send(message); } catch { ws.close(1000, 'gone'); }
  }
  async webSocketClose(ws) { this.end(ws); }
  async webSocketError(ws) { this.end(ws); }
  end(ws) {
    const other = this.other(ws);
    for (const one of [other, ws]) try { one?.close(1000, 'over'); } catch { /* closed already */ }
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url), [, kind, name, what, more] = url.pathname.split('/'), method = request.method;
    try {
      if (url.pathname === '/') return say('Crystall relay', 200);
      if (more !== undefined || !NAME.test(name || '') || !['room', 'code'].includes(kind)) return say('nothing here', 404);
      if (tooMany(request)) return say('slowly', 429);
      const key = request.headers.get('x-crystall-key') || '';
      const mine = NAME.test(key) ? hex(await crypto.subtle.digest('SHA-256', Uint8Array.from(key.match(/../g), b => parseInt(b, 16)))) : null;
      const at = (kind, name) => env.ROOMS.get(env.ROOMS.idFromName(kind + ' ' + name));
      if (kind === 'room') {
        if (!['host', 'take', 'join'].includes(what)) return say('nothing here', 404);
        if (what !== 'join' && mine !== name) return say('not yours', 403);
        if (request.headers.get('upgrade')?.toLowerCase() !== 'websocket') return say('a WebSocket is needed', 426);
        return await at('room', name).fetch(request);
      }
      if (what !== undefined) return say('nothing here', 404);
      const place = at('code', name);
      if (method === 'GET') { const room = await place.where(); return room ? say(room, 200) : say('nobody', 404); }
      if (!mine) return say('not yours', 403);
      if (method === 'PUT') return await place.lead(mine) ? say('ok', 200) : say('taken', 409);
      if (method === 'DELETE') { await place.leave(mine); return say('ok', 200); }
      return say('nothing here', 405);
    } catch (e) {
      console.error(e);
      return say('not now', 503); // also when today's share of the free plan is used up
    }
  }
};
