// node server/test.mjs <address of a running server whose setup table has the row 'open'>
const [at] = process.argv.slice(2), key = 'ab'.repeat(32); let bad = 0;
const ok = (yes, what) => { console.log(yes ? 'ok     ' : 'FAILED ', what); if (!yes) bad++; };
const get = async (p, more) => { const r = await fetch(at + p, more), t = await r.text(); let d; try { d = JSON.parse(t); } catch { d = t; } return { s: r.status, d, h: r.headers }; };
const post = (p, d, more = {}) => get(p, { method: 'POST', body: typeof d === 'string' ? d : JSON.stringify(d), ...more });
const admin = { headers: { authorization: 'Bearer ' + key } }, wait = () => new Promise(r => setTimeout(r, 50));
const good = { result: 'broken', problem: 'crash', platform: 'ipad', app: '1.0b117', game: '1.21.11', loader: 'fabric', renderer: 'metal', device: 'iPad13,16', text: 'It closes <b>at</b> 80 %', log: 'line\n'.repeat(50000) + 'end' };
ok((await get('/admin/items', admin)).s === 401, 'no key yet'); ok((await post('/admin/claim', { key: 'short' })).s === 400, 'refused: a short key');
ok((await post('/admin/claim', { key })).s === 200, 'the first browser gets the key'); ok((await post('/admin/claim', { key: 'cd'.repeat(32) })).s === 403, 'the second does not');
let r = await post('/api/report', good); ok(r.s === 200 && r.d.id > 0, 'a report is taken'); const id = r.d.id;
ok(r.h.get('access-control-allow-origin') === '*', 'pages elsewhere may send one');
ok((await post('/api/report', { ...good, result: 'works', problem: undefined, text: '', log: '' })).s === 200, 'it works, without words');
for (const [what, change] of [['a made-up result', { result: 'x' }], ['no reason', { problem: '' }], ['a rude version', { game: 'rude words' }], ['a rude app version', { app: 'x' }], ['a made-up renderer', { renderer: "'; DROP" }], ['neither words nor a log', { text: '', log: '' }], ['a made-up device', { platform: 'fridge' }]])
  ok((await post('/api/report', { ...good, ...change })).s === 400, 'refused: ' + what);
for (const game of ['Minecraft Legends', 'Minecraft Dungeons II', 'Crystall', '26.3', '1.7.10', '25w14a', 'b1.7.3', '1.21.11-rc1', '1.21-pre2', '26.4-snapshot-3']) { r = await post('/api/report', { ...good, game, log: '' }, { headers: { 'cf-connecting-ip': '192.0.2.' + game.length } }); ok(r.s === 200 || r.s === 429, 'version ' + game + ' ' + r.s); }
ok((await post('/api/report', 'nonsense')).s === 400, 'refused: nonsense');
r = await get('/api/list'); ok(r.d.rows.some(x => x.game === '1.21.11' && x.result === 'broken' && x.renderer === 'metal'), 'it is counted');
r = await get('/api/version?game=1.21.11'); ok(r.d.reports.length === 2 && r.d.reports.every(x => x.text === '' && x.device === ''), 'typed words are not shown yet');
ok((await get('/admin/items')).s === 401 && (await get('/admin/items', { headers: { authorization: 'Bearer wrong' } })).s === 401 && (await get('/admin/log?id=' + id)).s === 401, 'only the key opens the rest');
r = await get('/admin/items?of=reports&state=0', admin); ok(r.s === 200 && r.d.items.some(x => x.id === id && x.has_log) && r.d.waiting.reports > 1, 'the developer sees it');
r = await get('/admin/log?id=' + id, admin); ok(r.d === good.log, 'with the whole log');
ok((await post('/admin/set?of=reports', { id, state: 1 }, admin)).s === 200, 'show it'); await wait();
r = await get('/api/version?game=1.21.11'); ok(r.d.reports.some(x => x.text === good.text && x.device === good.device), 'now its words are there');
// Fixed, tried again, works
const t = (await post('/api/report', { ...good, game: '26.3', log: '' }, { headers: { 'cf-connecting-ip': '192.0.2.77' } })).d, ask = (id, ticket) => post('/api/mine', { reports: [[id, ticket]] }).then(r => r.d.reports[0]);
const again = (works, ticket = t.ticket) => post('/api/again', { id: t.id, ticket, works, app: '1.0b123' });
ok(/^[0-9a-f]{32}$/.test(t.ticket) && (await ask(t.id, t.ticket)).state === 'open', 'its device may ask about it'); ok((await ask(t.id, 'x')).state === 'gone' && (await ask(t.id, null)).state === 'gone' && !(await ask(t.id, 'x')).game, 'nobody else');
ok((await again(true)).s === 409, 'nothing to say before a fix'); ok((await post('/admin/fixed', { id: t.id, version: 'soon' }, admin)).s === 400, 'refused: a made-up version'); ok((await post('/admin/fixed', { id: t.id, version: '1.0b122' })).s === 401, 'only the developer says fixed');
ok((await post('/admin/fixed', { id: t.id, version: '1.0b122' }, admin)).s === 200, 'fixed'); r = await ask(t.id, t.ticket); ok(r.state === 'fixed' && r.fixed === '1.0b122' && r.game === '26.3' && r.problem === 'crash', 'its device hears of it');
r = (await get('/api/list')).d.rows.filter(x => x.game === '26.3' && x.result === 'broken'); ok(r.reduce((a, x) => a + x.fixed, 0) === 1 && r.reduce((a, x) => a + x.n, 0) > 1, 'the list knows that one of them is fixed');
ok((await again(true, 'f'.repeat(32))).s === 403, 'nobody else may answer'); await post('/admin/set?of=reports', { id: t.id, state: 1 }, admin); ok((await again(false)).s === 200 && (await ask(t.id, t.ticket)).state === 'open', 'still not');
r = await get('/admin/items?of=reports&state=0', admin); ok(r.d.items.some(x => x.id === t.id && x.answer === 2), 'the developer sees that'); await post('/admin/fixed', { id: t.id, version: '1.0b123' }, admin);
ok((await again(true)).s === 200 && (await ask(t.id, t.ticket)).state === 'done' && (await again(false)).s === 409, 'now it works, said once'); ok((await post('/admin/fixed', { id: t.id, version: '1.0b124' }, admin)).s === 400, 'then nothing is left to fix');
r = await get('/api/version?game=26.3'); r = r.d.reports.find(x => x.id === t.id); ok(r.result === 'works' && r.problem === '' && r.was === 'broken/crash' && r.fixed === '1.0b123' && r.app === '1.0b123', 'the list says that it works');
r = await get('/api/list'); ok(r.d.rows.some(x => x.game === '26.3' && x.result === 'works'), 'and counts it as that');
await post('/admin/set?of=reports', { id, state: 2 }, admin); r = await get('/api/version?game=1.21.11'); ok(r.d.reports.length === 1, 'hidden is gone');
await post('/admin/set?of=reports', { id, state: 'delete' }, admin); ok((await get('/admin/log?id=' + id, admin)).s === 404, 'deleted with its log');
ok((await post('/api/review', { stars: 5, name: 'Alex', platform: 'ipad', text: 'Very good' })).s === 200, 'a review'); ok((await post('/api/review', { stars: 2, platform: 'android', text: 'Crashes for me' })).s === 200, 'a bad one too');
ok((await post('/api/review', { stars: 9, platform: 'ipad', text: 'Very good' })).s === 400, 'not nine stars');
r = await get('/api/reviews'); ok(r.d.count === 0, 'not shown yet'); r = await get('/admin/items?of=reviews', admin); for (const i of r.d.items) await post('/admin/set?of=reviews', { id: i.id, state: 1 }, admin);
r = await get('/api/reviews'); ok(r.d.count === 2 && r.d.average === 3.5 && r.d.reviews[1].name === 'Alex', 'average 3.5');
await post('/api/review', { stars: 5, platform: 'ipad', text: 'Very good' }); ok((await post('/api/review', { stars: 5, platform: 'ipad', text: 'Very good' })).s === 429, 'not more than three a day');
// Votes: one for each idea and address
const idea = (await import('node:fs')).readFileSync(new URL('../website/ideas.json', import.meta.url), 'utf8').match(/"id": *"([^"]+)"/)[1], vote = (on, ip, what = idea) => post('/api/vote', { idea: what, on }, { headers: { 'cf-connecting-ip': ip } });
r = await vote(true, '192.0.2.1'); ok(r.s === 200 && r.d.n === 1, 'a vote ' + JSON.stringify(r.d)); await vote(true, '192.0.2.1'); r = await vote(true, '192.0.2.2'); ok(r.d.n === 2, 'one for each address');
r = await vote(true, '2001:db8:1:2:3::4'); r = await vote(true, '2001:db8:1:2:9::9'); ok(r.d.n === 3, 'one for each home'); r = await vote(false, '192.0.2.2'); ok(r.d.n === 2 && (await get('/api/ideas')).d.votes[idea] === 2, 'taken back');
ok((await vote(true, '192.0.2.1', 'x')).s === 400 && (await post('/api/vote', { idea })).s === 400, 'refused: a made-up idea');
r = await get('/admin', { redirect: 'manual' }); ok(r.s === 302 && r.h.get('location').endsWith('/admin.html'), 'the page for the developer'); ok((await get('/admin/items', { method: 'OPTIONS' })).h.get('access-control-allow-headers').includes('authorization'), 'which may send its key'); ok((await get('/nothing')).s === 404, 'nothing else');
process.exit(bad ? 1 : 0);
