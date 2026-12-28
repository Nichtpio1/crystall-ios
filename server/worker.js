// Crystall's reports and reviews: a Cloudflare Worker with a D1 database.
//   GET  /api/list      what works, by Minecraft version        GET  /api/version?game=1.21.11   the reports of one version
//   GET  /api/reviews   the shown reviews                       POST /api/report, /api/review
//   POST /api/mine      what became of the reports this device sent (each has a ticket that only its device knows)
//   POST /api/again     after a fix: it works now, or it still does not
//   GET  /api/ideas     how many want each idea of website/ideas.json        POST /api/vote   { idea, on }
//   /admin/...          for website/admin.html, where the developer reads and shows them (with the key that page made for itself)
// To put it online: paste this file into the editor of the Worker 'crystall' in the Cloudflare page. The database is bound as DB.
// What a report says with fixed words is counted at once. Anything a person typed is only shown after the developer looked at it.

export const RESULTS = ['works', 'problems', 'broken'];
export const PROBLEMS = ['crash', 'freeze', 'picture', 'controls', 'sound', 'slow', 'other'];
export const PLATFORMS = ['iphone', 'ipad', 'android', 'windows', 'mac', 'linux'];
export const LOADERS = ['vanilla', 'fabric', 'quilt', 'forge', 'neoforge', 'cleanroom', 'other'];
export const RENDERERS = ['auto', 'metal', 'vulkan', 'mobileglues', 'gl4es', 'angle', 'zink', 'ltw', 'kopper', 'other'];
// Besides the Minecraft: Java Edition versions: the other games, and Crystall itself (the app closes)
export const GAMES = ['Minecraft Legends', 'Minecraft Dungeons', 'Minecraft Dungeons II', 'Crystall'];
const DAY = 86400000, LOG_DAYS = 90, MOST_LOG = 1500000;

const headers = { 'access-control-allow-origin': '*', 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer' };
const json = (data, status = 200, more = {}) => new Response(JSON.stringify(data), { status, headers: { ...headers, 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...more } });
class Wrong extends Error { constructor(text, status = 400) { super(text); this.status = status; } }

const one = (value, list, name, fallback) => {
  if (list.includes(value)) return value;
  if (fallback !== undefined && (value === undefined || value === '')) return fallback;
  throw new Wrong('Please choose: ' + name);
};
// Plain text of one person: no control characters, not too long
const words = (value, most, lines = false) => {
  if (typeof value !== 'string') return '';
  value = value.replace(lines ? /[\u0000-\u0009\u000b-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g : /[\u0000-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g, ' ').trim();
  return [...value].slice(0, most).join('');
};
const hex = data => [...new Uint8Array(data)].map(b => b.toString(16).padStart(2, '0')).join('');
// A random word of this server, made once: visitors' addresses and the developer's key are only kept as signatures made with it
let salt;
async function sign(env, text) {
  if (!salt) {
    await env.DB.prepare("INSERT OR IGNORE INTO setup (name, value) VALUES ('salt', ?)").bind(hex(crypto.getRandomValues(new Uint8Array(32)))).run();
    salt = (await env.DB.prepare("SELECT value FROM setup WHERE name = 'salt'").first()).value;
  }
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(salt), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(text)));
}

/** Counts one more for this address today; too many are refused. */
async function limit(env, request, what, most) {
  const day = Math.floor(Date.now() / DAY), who = (await sign(env, `${what}|${day}|${request.headers.get('cf-connecting-ip') || ''}`)).slice(0, 32);
  const row = await env.DB.prepare('INSERT INTO hits (who, day, count) VALUES (?, ?, 1) ON CONFLICT (who) DO UPDATE SET count = count + 1 RETURNING count').bind(who, day).first();
  if (row.count > most) throw new Wrong('That was a lot for one day. Please try again tomorrow.', 429);
}

async function body(request, most) {
  if (Number(request.headers.get('content-length') || 0) > most) throw new Wrong('That is too big.', 413);
  const text = await request.text();
  if (text.length > most) throw new Wrong('That is too big.', 413);
  try { const data = JSON.parse(text); if (data && typeof data === 'object' && !Array.isArray(data)) return data; } catch { /* below */ }
  throw new Wrong('This could not be read.');
}

// Fixed in which version; what the player said about it: 1 works, 2 still not, 3 still not and read; how it was reported at first; when that was said
const LATER = ["fixed TEXT NOT NULL DEFAULT ''", 'answer INTEGER NOT NULL DEFAULT 0', "was TEXT NOT NULL DEFAULT ''", 'again INTEGER NOT NULL DEFAULT 0'];
let grown;
// A database from before these columns gets them by itself
const grow = env => grown ||= (async () => {
  try { await env.DB.prepare('SELECT fixed, answer, was, again FROM reports LIMIT 1').first(); }
  catch { for (const column of LATER) try { await env.DB.prepare(`ALTER TABLE reports ADD COLUMN ${column}`).run(); } catch { /* it is there already */ } }
  await env.DB.prepare('CREATE TABLE IF NOT EXISTS votes (idea TEXT NOT NULL, who TEXT NOT NULL, made INTEGER NOT NULL, PRIMARY KEY (idea, who))').run();
})();
const isApp = text => /^[0-9]{1,3}(?:\.[0-9]{1,4}){1,3}(?:b[0-9]{1,4})?$/.test(text);
const ticket = async (env, id) => (await sign(env, 'ticket|' + id)).slice(0, 32);

async function report(request, env) {
  const m = await body(request, MOST_LOG * 2);
  const result = one(m.result, RESULTS, 'how it runs'), problem = result === 'works' ? '' : one(m.problem, PROBLEMS, 'what is wrong');
  const platform = one(m.platform, PLATFORMS, 'your device'), loader = one(m.loader, LOADERS, 'the mod loader', ''), renderer = one(m.renderer, RENDERERS, 'the renderer', '');
  const game = words(m.game, 24), app = words(m.app, 24);
  // 1.21.11, 26.3, 1.21-pre1, 25w14a, b1.7.3
  if (!GAMES.includes(game) && !/^(?:[abc]?\d{1,2}(?:\.\d{1,3}){1,3}(?:[_-](?:pre|rc|snapshot)-?\d{1,2}|_\d{1,2})?|\d{2}w\d{2}[a-z])$/.test(game)) throw new Wrong('Please write the Minecraft version like 1.21.11');
  if (app && !isApp(app)) throw new Wrong('Please write the Crystall version like 1.0b117');
  const text = words(m.text, 2000, true), log = typeof m.log === 'string' ? m.log.slice(-MOST_LOG) : '';
  // A log says enough by itself
  if (result !== 'works' && text.length < 5 && !log) throw new Wrong('Please say in a few words what happened, or add the log.');
  await limit(env, request, 'report', 12);
  const made = Date.now();
  const row = await env.DB.prepare('INSERT INTO reports (made, result, problem, platform, app, game, loader, renderer, device, extra, text, has_log) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id')
    .bind(made, result, problem, platform, app, game, loader, renderer, words(m.device, 60), words(m.extra, 200), text, log ? 1 : 0).first();
  if (log) {
    const packed = await new Response(new Blob([log]).stream().pipeThrough(new CompressionStream('gzip'))).arrayBuffer();
    if (packed.byteLength < 900000) await env.DB.prepare('INSERT INTO logs (report, made, data) VALUES (?, ?, ?)').bind(row.id, made, packed).run();
    else await env.DB.prepare('UPDATE reports SET has_log = 0 WHERE id = ?').bind(row.id).run();
  }
  kept.clear();
  return json({ ok: true, id: row.id, ticket: await ticket(env, row.id) });
}

/** The reports a device asks about: [[id, ticket], ...] */
async function mine(request, env) {
  const { reports } = await body(request, 4000);
  if (!Array.isArray(reports)) throw new Wrong('Which ones?');
  await limit(env, request, 'mine', 300);
  const out = [];
  for (const one of reports.slice(0, 20)) {
    const [id, given] = Array.isArray(one) ? one : [];
    if (!Number.isSafeInteger(id)) continue;
    const r = given === await ticket(env, id) && await env.DB.prepare('SELECT result, problem, platform, game, fixed, answer FROM reports WHERE id = ?').bind(id).first();
    out.push(!r ? { id, state: 'gone' } : r.answer === 1 ? { id, state: 'done' } : r.fixed && !r.answer ? { id, state: 'fixed', result: r.result, problem: r.problem, platform: r.platform, game: r.game, fixed: r.fixed } : { id, state: 'open' });
  }
  return json({ reports: out });
}

/** After a fix the player says whether it works. Then the report itself says so, too. */
async function again(request, env) {
  const m = await body(request, 1000), app = words(m.app, 24);
  if (!Number.isSafeInteger(m.id) || typeof m.works !== 'boolean') throw new Wrong('This could not be read.');
  await limit(env, request, 'again', 40);
  if (m.ticket !== await ticket(env, m.id)) throw new Wrong('This report is not from this device.', 403);
  const now = Date.now(), done = m.works
    ? await env.DB.prepare("UPDATE reports SET was = result || '/' || problem, result = 'works', problem = '', answer = 1, again = ?, app = CASE WHEN ? = '' THEN fixed ELSE ? END WHERE id = ? AND fixed <> '' AND answer = 0 RETURNING id").bind(now, isApp(app) ? app : '', app, m.id).first()
    : await env.DB.prepare("UPDATE reports SET answer = 2, again = ? WHERE id = ? AND fixed <> '' AND answer = 0 RETURNING id").bind(now, m.id).first();
  if (!done) throw new Wrong('This was answered already.', 409);
  kept.clear();
  return json({ ok: true });
}

async function review(request, env) {
  const m = await body(request, 20000);
  if (![1, 2, 3, 4, 5].includes(m.stars)) throw new Wrong('Please choose 1 to 5 stars.');
  const platform = one(m.platform, PLATFORMS, 'your device'), text = words(m.text, 800, true);
  if (text.length < 5) throw new Wrong('Please write a few words.');
  await limit(env, request, 'review', 3);
  await env.DB.prepare('INSERT INTO reviews (made, stars, name, platform, text) VALUES (?, ?, ?, ?, ?)').bind(Date.now(), m.stars, words(m.name, 30), platform, text).run();
  return json({ ok: true });
}

// Lists are kept for a minute, so that many visitors at once do not use up the database
const kept = new Map();
async function keep(key, make) {
  const now = Date.now(), have = kept.get(key);
  if (have && have.until > now) return have.data;
  const data = await make();
  if (kept.size > 200) kept.clear();
  kept.set(key, { until: now + 60000, data });
  return data;
}
const cached = async (key, make) => json(await keep(key, make), 200, { 'cache-control': 'public, max-age=60' });

const list = env => cached('list', async () => {
  const { results } = await env.DB.prepare(`SELECT game, platform, renderer, result, COUNT(*) AS n, SUM(fixed <> '' AND answer = 0 AND result <> 'works') AS fixed, MAX(made) AS last FROM reports WHERE state < 2 GROUP BY game, platform, renderer, result`).all();
  return { rows: results };
});
const version = (env, game) => cached('v ' + game, async () => {
  // Typed words only when the developer has let them through
  const { results } = await env.DB.prepare(`SELECT id, made, result, problem, platform, app, loader, renderer, fixed, answer, was,
    CASE state WHEN 1 THEN device ELSE '' END AS device, CASE state WHEN 1 THEN extra ELSE '' END AS extra, CASE state WHEN 1 THEN text ELSE '' END AS text
    FROM reports WHERE game = ? AND state < 2 ORDER BY id DESC LIMIT 60`).bind(game).all();
  return { game, reports: results };
});
const reviews = env => cached('reviews', async () => {
  const [all, last] = await env.DB.batch([
    env.DB.prepare('SELECT stars, COUNT(*) AS n FROM reviews WHERE state = 1 GROUP BY stars'),
    env.DB.prepare('SELECT made, stars, name, platform, text FROM reviews WHERE state = 1 ORDER BY id DESC LIMIT 60')]);
  const count = all.results.reduce((a, r) => a + r.n, 0);
  return { count, average: count ? all.results.reduce((a, r) => a + r.n * r.stars, 0) / count : 0, stars: Object.fromEntries(all.results.map(r => [r.stars, r.n])), reviews: last.results };
});

// Only the ideas of the website can be voted for. One vote for each idea and internet address, which is kept only as a signature
let ideas, ideasUntil = 0;
async function known(env) {
  if (Date.now() > ideasUntil) {
    try { ideas = (await (await fetch(env.IDEAS || 'https://nichtpio1.github.io/crystall-ios/ideas.json')).json()).map(i => i.id); ideasUntil = Date.now() + 600000; }
    catch (e) { if (!ideas) throw e; }
  }
  return ideas;
}
const votes = env => cached('ideas', async () => {
  const { results } = await env.DB.prepare('SELECT idea, COUNT(*) AS n FROM votes GROUP BY idea').all();
  return { votes: Object.fromEntries(results.map(r => [r.idea, r.n])) };
});
async function vote(request, env) {
  const m = await body(request, 1000);
  if (typeof m.on !== 'boolean' || !(await known(env)).includes(m.idea)) throw new Wrong('This idea is not on the list.');
  await limit(env, request, 'vote', 80);
  const ip = request.headers.get('cf-connecting-ip') || '', who = (await sign(env, 'voter|' + (ip.includes(':') ? ip.split(':').slice(0, 4).join(':') : ip))).slice(0, 32);
  if (m.on) await env.DB.prepare('INSERT OR IGNORE INTO votes (idea, who, made) VALUES (?, ?, ?)').bind(m.idea, who, Date.now()).run();
  else await env.DB.prepare('DELETE FROM votes WHERE idea = ? AND who = ?').bind(m.idea, who).run();
  kept.delete('ideas');
  return json({ ok: true, n: (await env.DB.prepare('SELECT COUNT(*) AS n FROM votes WHERE idea = ?').bind(m.idea).first()).n });
}

async function admin(request, env, url) {
  // The first browser gets the key, but only after the owner put the row 'open' into the database
  if (url.pathname === '/admin/claim' && request.method === 'POST') {
    await limit(env, request, 'claim', 20);
    const { key } = await body(request, 1000);
    if (typeof key !== 'string' || !/^[0-9a-f]{64}$/.test(key)) throw new Wrong('This is not a key.');
    const signed = await sign(env, 'key|' + key);
    if (!await env.DB.prepare("DELETE FROM setup WHERE name = 'open' RETURNING name").first()) throw new Wrong('This page already belongs to someone. Open it with your private link.', 403);
    await env.DB.prepare("INSERT OR REPLACE INTO setup (name, value) VALUES ('key', ?)").bind(signed).run();
    return json({ ok: true });
  }
  const given = (request.headers.get('authorization') || '').replace(/^Bearer /, '');
  const right = given && await env.DB.prepare("SELECT 1 FROM setup WHERE name = 'key' AND value = ?").bind(await sign(env, 'key|' + given)).first();
  if (!right) {
    await limit(env, request, 'admin', 20);
    throw new Wrong('This is not the right key.', 401);
  }
  const table = url.searchParams.get('of') === 'reviews' ? 'reviews' : 'reports';
  if (url.pathname === '/admin/items') {
    const state = Number(url.searchParams.get('state')) || 0, before = Number(url.searchParams.get('before')) || Number.MAX_SAFE_INTEGER;
    const [items, counts] = await env.DB.batch([
      // What still does not work after a fix is new again
      env.DB.prepare(`SELECT * FROM ${table} WHERE (state = ?${table === 'reports' && state === 0 ? ' OR answer = 2' : ''}) AND id < ? ORDER BY id DESC LIMIT 50`).bind(state, before),
      env.DB.prepare("SELECT 'reports' AS of, COUNT(*) AS n FROM reports WHERE state = 0 OR answer = 2 UNION ALL SELECT 'reviews', COUNT(*) FROM reviews WHERE state = 0")]);
    return json({ items: items.results, waiting: Object.fromEntries(counts.results.map(r => [r.of, r.n])) });
  }
  if (url.pathname === '/admin/log') {
    const row = await env.DB.prepare('SELECT data FROM logs WHERE report = ?').bind(Number(url.searchParams.get('id')) || 0).first();
    if (!row) throw new Wrong('This log is gone. Logs are kept for 90 days.', 404);
    const text = new Response(new Blob([new Uint8Array(row.data)]).stream().pipeThrough(new DecompressionStream('gzip')));
    return new Response(await text.text(), { headers: { ...headers, 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' } });
  }
  if (url.pathname === '/admin/set' && request.method === 'POST') {
    const m = await body(request, 1000);
    if (!Number.isSafeInteger(m.id)) throw new Wrong('Which one?');
    if (m.state === 'delete') {
      await env.DB.prepare(`DELETE FROM ${table} WHERE id = ?`).bind(m.id).run();
      if (table === 'reports') await env.DB.prepare('DELETE FROM logs WHERE report = ?').bind(m.id).run();
    } else if ([0, 1, 2].includes(m.state)) await env.DB.prepare(`UPDATE ${table} SET state = ?${table === 'reports' ? ', answer = CASE answer WHEN 2 THEN 3 ELSE answer END' : ''} WHERE id = ?`).bind(m.state, m.id).run();
    else throw new Wrong('What should happen with it?');
    kept.clear();
    return json({ ok: true });
  }
  // Fixed in this version: the app of the player says so and asks whether it works. Nothing takes it back
  if (url.pathname === '/admin/fixed' && request.method === 'POST') {
    const m = await body(request, 1000), version = words(m.version, 24);
    if (!Number.isSafeInteger(m.id)) throw new Wrong('Which one?');
    if (version && !isApp(version)) throw new Wrong('Please write the version like 1.0b122');
    if (!await env.DB.prepare("UPDATE reports SET fixed = ?, answer = 0 WHERE id = ? AND result <> 'works' RETURNING id").bind(version, m.id).first()) throw new Wrong('This report says that it works.');
    kept.clear();
    return json({ ok: true });
  }
  throw new Wrong('There is nothing here.', 404);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url), get = request.method === 'GET';
    try {
      if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: { ...headers, 'access-control-allow-methods': 'GET, POST', 'access-control-allow-headers': 'content-type, authorization', 'access-control-max-age': '86400' } });
      if (get && url.pathname === '/admin') return Response.redirect('https://nichtpio1.github.io/crystall-ios/admin.html', 302);
      if (/^\/(?:api|admin)\//.test(url.pathname)) await grow(env);
      if (url.pathname.startsWith('/admin/')) return await admin(request, env, url);
      if (get && url.pathname === '/api/list') return await list(env);
      if (get && url.pathname === '/api/version') return await version(env, words(url.searchParams.get('game'), 24));
      if (get && url.pathname === '/api/reviews') return await reviews(env);
      if (get && url.pathname === '/api/ideas') return await votes(env);
      if (request.method === 'POST' && url.pathname === '/api/vote') return await vote(request, env);
      if (request.method === 'POST' && url.pathname === '/api/report') return await report(request, env);
      if (request.method === 'POST' && url.pathname === '/api/mine') return await mine(request, env);
      if (request.method === 'POST' && url.pathname === '/api/again') return await again(request, env);
      if (request.method === 'POST' && url.pathname === '/api/review') return await review(request, env);
      if (get && url.pathname === '/') return Response.redirect('https://nichtpio1.github.io/crystall-ios/', 302);
      throw new Wrong('There is nothing here.', 404);
    } catch (e) {
      if (e instanceof Wrong) return json({ error: e.message }, e.status);
      console.error(e);
      return json({ error: 'The server has a problem right now. Please try again later.' }, 500);
    }
  },
  // Once a day: old logs and yesterday's counts go
  async scheduled(event, env) {
    const old = Date.now() - LOG_DAYS * DAY;
    await env.DB.batch([
      env.DB.prepare('UPDATE reports SET has_log = 0 WHERE id IN (SELECT report FROM logs WHERE made < ?)').bind(old),
      env.DB.prepare('DELETE FROM logs WHERE made < ?').bind(old),
      env.DB.prepare('DELETE FROM hits WHERE day < ?').bind(Math.floor(Date.now() / DAY))]);
  }
};
