// The FPS calculator: every iPhone and iPad, and how long a picture takes on it.
{
  const t = Lang.t, $ = id => document.getElementById(id);
  // name | chip | width x height | Hz | GB of memory | newest iOS | Geekbench 7: single core, Metal (~: a guess, the device is not in the list)
  const LIST = `iPhone
iPhone Duo|A20 Pro|2670x1878|120|12|27|3920|60465
iPhone 18 Pro Max|A20 Pro|2868x1320|120|12|27|3995|61342
iPhone 18 Pro|A20 Pro|2622x1206|120|12|27|3988|61360
iPhone 17e|A19|2532x1170|60|8|27|2907|32044
iPhone 17 Pro Max|A19 Pro|2868x1320|120|12|27|3169|42701
iPhone 17 Pro|A19 Pro|2622x1206|120|12|27|3166|42629
iPhone Air|A19 Pro|2736x1260|120|12|27|3024|37233
iPhone 17|A19|2622x1206|120|8|27|3023|35491
iPhone 16e|A18|2532x1170|60|8|27|2721|22288
iPhone 16 Pro Max|A18 Pro|2868x1320|120|8|27|2878|27072
iPhone 16 Pro|A18 Pro|2622x1206|120|8|27|2895|27513
iPhone 16 Plus|A18|2796x1290|60|8|27|2804|25944
iPhone 16|A18|2556x1179|60|8|27|2802|26041
iPhone 15 Pro Max|A17 Pro|2796x1290|120|8|27|2505|22664
iPhone 15 Pro|A17 Pro|2556x1179|120|8|27|2493|22308
iPhone 15 Plus|A16|2796x1290|60|6|27|2273|18457
iPhone 15|A16|2556x1179|60|6|27|2259|18332
iPhone 14 Pro Max|A16|2796x1290|120|6|27|2352|19724
iPhone 14 Pro|A16|2556x1179|120|6|27|2364|19928
iPhone 14 Plus|A15|2778x1284|60|6|27|2100|16290
iPhone 14|A15|2532x1170|60|6|27|2073|16123
iPhone SE (3rd generation)|A15|1334x750|60|4|27|2026|14708
iPhone 13 Pro Max|A15|2778x1284|120|6|27|2114|16777
iPhone 13 Pro|A15|2532x1170|120|6|27|2115|16990
iPhone 13|A15|2532x1170|60|4|27|1955|14547
iPhone 13 mini|A15|2340x1080|60|4|27|1978|14359
iPhone 12 Pro Max|A14|2778x1284|60|6|27|1945|12411
iPhone 12 Pro|A14|2532x1170|60|6|27|1893|12427
iPhone 12|A14|2532x1170|60|4|27|1820|12464
iPhone 12 mini|A14|2340x1080|60|4|27|1832|12546
iPhone SE (2nd generation)|A13|1334x750|60|3|27|1400|8264
iPhone 11 Pro Max|A13|2688x1242|60|4|27|1503|9898
iPhone 11 Pro|A13|2436x1125|60|4|27|1449|10140
iPhone 11|A13|1792x828|60|4|27|1518|9559
iPhone XR|A12|1792x828|60|3|18|1046|2895
iPhone XS Max|A12|2688x1242|60|4|18|1270|6295
iPhone XS|A12|2436x1125|60|4|18|1283|6456
iPhone X|A11|2436x1125|60|3|16|~1000|5081
iPhone 8 Plus|A11|1920x1080|60|3|16|~1000|5081
iPhone 8|A11|1334x750|60|2|16|~1000|5081
iPhone 7 Plus|A10|1920x1080|60|3|15|~780|3851
iPhone 7|A10|1334x750|60|2|15|~780|3851
iPhone SE (1st generation)|A9|1136x640|60|2|15|~560|2820
iPhone 6s Plus|A9|1920x1080|60|2|15|~560|2820
iPhone 6s|A9|1334x750|60|2|15|~560|2820
iPhone 6 Plus|A8|1920x1080|60|1|12
iPhone 6|A8|1334x750|60|1|12
iPhone 5s|A7|1136x640|60|1|12
iPhone 5c|A6|1136x640|60|1|10
iPhone 5|A6|1136x640|60|1|10
iPhone 4s|A5|960x640|60|0.5|9
iPhone 4|A4|960x640|60|0.5|7
iPhone 3GS|S5PC100|480x320|60|0.25|6
iPhone 3G|S5L8900|480x320|60|0.125|4
iPhone (2007)|S5L8900|480x320|60|0.125|3
iPad Pro
iPad Pro 13-inch (M5)|M5|2752x2064|120|12|27|3532|69179
iPad Pro 11-inch (M5)|M5|2420x1668|120|12|27|3551|70952
iPad Pro 13-inch (M4)|M4|2752x2064|120|8|27|3214|52858
iPad Pro 11-inch (M4)|M4|2420x1668|120|8|27|3213|52714
iPad Pro 12.9-inch (6th generation)|M2|2732x2048|120|8|27|2355|42647
iPad Pro 11-inch (4th generation)|M2|2388x1668|120|8|27|2355|43124
iPad Pro 12.9-inch (5th generation)|M1|2732x2048|120|8|27|2165|27408
iPad Pro 11-inch (3rd generation)|M1|2388x1668|120|8|27|2172|28303
iPad Pro 12.9-inch (4th generation)|A12Z|2732x2048|120|6|27|1375|14540
iPad Pro 11-inch (2nd generation)|A12Z|2388x1668|120|6|27|1388|13452
iPad Pro 12.9-inch (3rd generation)|A12X|2732x2048|120|4|26|1344|14964
iPad Pro 11-inch (1st generation)|A12X|2388x1668|120|4|26|1337|14145
iPad Pro 12.9-inch (2nd generation)|A10X|2732x2048|120|4|17|~850|8289
iPad Pro 10.5-inch|A10X|2224x1668|120|4|17|~850|8289
iPad Pro 12.9-inch (1st generation)|A9X|2732x2048|60|4|16|~620|5725
iPad Pro 9.7-inch|A9X|2048x1536|60|2|16|~620|5725
iPad Air
iPad Air 13-inch (M4)|M4|2732x2048|60|12|27|3210|51720
iPad Air 11-inch (M4)|M4|2360x1640|60|12|27|3210|51720
iPad Air 13-inch (M3)|M3|2732x2048|60|8|27|2751|44400
iPad Air 11-inch (M3)|M3|2360x1640|60|8|27|2752|44727
iPad Air 13-inch (M2)|M2|2732x2048|60|8|27|2361|38756
iPad Air 11-inch (M2)|M2|2360x1640|60|8|27|2358|37505
iPad Air (5th generation)|M1|2360x1640|60|8|27|2149|26757
iPad Air (4th generation)|A14|2360x1640|60|4|27|1901|13736
iPad Air (3rd generation)|A12|2224x1668|60|3|26|1232|7582
iPad Air 2|A8X|2048x1536|60|2|15|~400|762
iPad Air (1st generation)|A7|2048x1536|60|1|12
iPad
iPad (A16)|A16|2360x1640|60|6|27|2355|16152
iPad (10th generation)|A14|2360x1640|60|4|27|1856|13701
iPad (9th generation)|A13|2160x1620|60|3|27|1492|9190
iPad (8th generation)|A12|2160x1620|60|3|26|1198|6578
iPad (7th generation)|A10|2160x1620|60|3|18|~780|3851
iPad (6th generation)|A10|2048x1536|60|2|17|~780|3851
iPad (5th generation)|A9|2048x1536|60|2|16|~560|2820
iPad (4th generation)|A6X|2048x1536|60|1|10
iPad (3rd generation)|A5X|2048x1536|60|1|9
iPad 2|A5|1024x768|60|0.5|9
iPad (1st generation)|A4|1024x768|60|0.25|5
iPad mini
iPad mini (A20 Pro)|A20 Pro|2316x1512|60|12|27|3962|60113
iPad mini (A17 Pro)|A17 Pro|2266x1488|60|8|27|2483|20378
iPad mini (6th generation)|A15|2266x1488|60|4|27|1904|15384
iPad mini (5th generation)|A12|2048x1536|60|3|26|1218|6885
iPad mini 4|A8|2048x1536|60|2|15|~370|551
iPad mini 3|A7|2048x1536|60|1|12
iPad mini 2|A7|2048x1536|60|1|12
iPad mini (1st generation)|A5|1024x768|60|0.5|9`;

  const groups = [], devices = [];
  for (const line of LIST.split('\n')) {
    const p = line.split('|');
    if (p.length === 1) { groups.push({ name: line, devices: [] }); continue; }
    const [w, h] = p[2].split('x').map(Number);
    const d = { name: p[0], chip: p[1], w, h, hz: +p[3], ram: +p[4], ios: +p[5], old: +p[5] < 14, guess: (p[6] || '')[0] === '~', cpu: +(p[6] || '0').replace('~', ''), gpu: +(p[7] || 0), phone: p[0].startsWith('iPhone') };
    // What is left of the speed when the device is hot
    d.hot = !d.phone || /1[78] Pro/.test(d.name) ? .8 : .75;
    devices.push(d); groups[groups.length - 1].devices.push(d);
  }

  // Milliseconds at the speed of an M1, for n million pixels: base + n * pixel (+ area: the land in view). One formula for the
  // benchmark in Crystall ("bench", about 6 minutes) of two real devices at their full size:
  //   iPad Air (M1)    6, 9, 14 chunks: 597, 515, 207    MakeUp 38, BSL 22, Complementary 17, Bliss 11, Crystall at its maximum 38
  //   iPhone 15 (A16)  5, 8, 12 chunks: 506, 256, 138    MakeUp 39, BSL 19, Complementary 13-16, Bliss 9, Photon 14, Solas 12, Crystall 57
  // How a pack's work splits into base and pixel, and how far the levels are apart, comes from GitHub's Macs with an M1
  const M1 = { cpu: 2165, gpu: 27330 };
  const CPU = { base: .056, chunk: .53 }, PLAIN = { base: .24, pixel: .056, area: 2.21 };
  const LEVELS = ['Fast', 'Normal', 'Beautiful', 'Everything at maximum'];
  const PACKS = [
    { name: 'Crystall shader', levels: [{ base: 4.2, pixel: .81 }, { base: 4.8, pixel: .93 }, { base: 5.1, pixel: .98 }, { base: 5.8, pixel: 3.15 }], cpu: .8 },
    { name: 'MakeUp Ultra Fast', base: 4.45, pixel: 2.86, cpu: .8 },
    { name: 'BSL', base: 8.76, pixel: 5.26, cpu: .9 },
    { name: 'Complementary', base: 8.55, pixel: 7.87, cpu: .9 },
    { name: 'Photon', base: 6, pixel: 8.4, cpu: 1 },
    { name: 'Solas', base: 9.7, pixel: 9, cpu: 1 },
    { name: 'Bliss', base: 9.65, pixel: 13.53, cpu: 1 }];
  // An iPhone or iPad next to the Mac with the same chip: the game shares it with iOS, and the case has no fan
  const DEVICE = { cpu: .8, gpu: .8 };
  // What happens in the game: the processor's work, and the graphics chip's
  const DOING = { calm: [1, 1], bench: [1, 1], explore: [1.5, 1.15], busy: [2.2, 1.3] };
  // Looking at the sky is faster than looking over a forest
  const FROM = 1.2, TO = .82;

  const area = far => ((2 * far + 1) / 25) ** 2;
  const calculate = (d, pack, set) => {
    const pixels = d.w * d.h / 1e6 * set.size * set.size, doing = DOING[set.doing];
    const speed = (d.hot + (1 - d.hot) * Math.exp(-set.minutes / 8)) * (d.phone ? .95 : 1) * (set.saver ? .6 : 1) * ((pack ? set.shader : set.plain) || 1);
    const p = pack ? pack.levels ? pack.levels[set.level] : pack : PLAIN;
    const cpu = (CPU.base + CPU.chunk * area(set.far) + (pack ? pack.cpu * (.6 + .4 * area(set.far)) : 0)) * doing[0] * M1.cpu / d.cpu / DEVICE.cpu / speed;
    const gpu = (p.base + p.pixel * pixels + (p.area || 0) * area(set.far)) * doing[1] * M1.gpu / d.gpu / DEVICE.gpu / speed;
    // The two work at the same time, but wait for each other a little
    const ms = Math.max(cpu, gpu) + .3 * Math.min(cpu, gpu), most = set.saver ? Math.min(d.hz, 60) : d.hz, cap = set.free ? Infinity : most;
    const at = f => Math.max(1, Math.min(1000 / (ms * f), cap));
    return { ms, can: 1000 / ms, fps: at(1), low: at(FROM), high: at(TO), most, limit: !set.free && 1000 / (ms * FROM) >= most ? 'screen' : cpu > gpu || !pack && p.area * area(set.far) > p.pixel * pixels ? 'land' : 'gpu' };
  };
  // 32 to 46 would sound as if we knew it exactly
  const round = n => n < 20 ? Math.round(n) : Math.round(n / 5) * 5;
  const says = r => { const a = round(r.low), b = round(r.high); return a === b ? Lang.number(a) : `\u2066${Lang.number(a)}–${Lang.number(b)}\u2069`; };

  // What the player really gets, kept in this browser only: how much faster or slower than calculated, without and with shaders.
  // It counts for every device: what a chip can do compared to another one does not change by it
  let real = {};
  try { localStorage.removeItem('fps.real'); real = JSON.parse(localStorage.getItem('fps.mine')) || {}; } catch {}
  const mine = kind => Math.min(4, Math.max(.2, +real[kind] || 1));
  const settings = () => ({ far: +$('far').value, size: $('size').value / 100, level: +$('level').value, minutes: +$('minutes').value, doing: $('doing').value, saver: $('saver').checked, free: $('free').checked, plain: mine('plain'), shader: mine('shader') });

  // The best that still reaches the goal: first the size goes down a little, then the level, then the distance
  const best = (d, pack, set, goal) => {
    let found = null;
    for (let level = pack && pack.levels ? 2 : 0; level >= 0; level--) for (let size = 100; size >= 50; size -= 5) for (const far of [16, 12, 10, 8, 6, 5, 4]) {
      const r = calculate(d, pack, { ...set, level, size: size / 100, far, free: true });
      if (r.can < goal) continue;
      const worth = level * 9 - (100 - size) * .6 + Math.min(far, 12) * 1.6 + far * .3 - (size < 70 ? (70 - size) * .8 : 0);
      if (!found || worth > found.worth) found = { worth, level, size, far };
    }
    return found;
  };

  const why = r => r.limit === 'screen' ? t('The most this screen can show. The chip could do about {n}.', { n: Lang.number(round(r.can)) }) : r.limit === 'land' ? t('The land in view sets the limit. A shorter render distance helps.') : t('The graphics chip sets the limit. A lower resolution helps.');
  const make = (tag, text) => { const e = document.createElement(tag); if (text !== undefined) e.textContent = text; return e; };
  const memory = d => Lang.number(d.ram) + ' GB';
  let goal = 60;

  const draw = () => {
    const d = devices[$('device').value], set = settings();
    $('farSays').textContent = t('{n} chunks', { n: set.far });
    $('sizeSays').textContent = `${Math.round(set.size * 100)} %`;
    $('minutesSays').textContent = t(set.minutes ? '{n} minutes' : 'just started', { n: set.minutes });
    $('facts').textContent = [d.chip, `${d.w} × ${d.h}`, `${d.hz} Hz`, t('{n} of memory', { n: memory(d) }), t('up to iOS {n}', { n: d.ios })].join(' · ');
    for (const id of ['result', 'set', 'goals', 'measured', 'packsTitle', 'packs']) $(id).hidden = d.old;
    $('tooOld').hidden = !d.old;
    if (d.old) $('tooOld').textContent = t('This device is too old. Crystall needs iOS 14, and it stops at iOS {n}.', { n: d.ios });
    else {
      const plain = calculate(d, null, set), own = calculate(d, PACKS[0], set);
      $('plain').textContent = says(plain); $('own').textContent = says(own);
      $('plainWhy').textContent = why(plain); $('ownWhy').textContent = why(own);
      $('warn').hidden = d.ram > 4;
      $('warn').textContent = d.ram > 4 ? '' : d.ram > 3 ? t('4 GB of memory is little for Minecraft. Keep the render distance short and use few mods.') : t('{n} of memory is very little. New Minecraft versions may close by themselves on this device, even if the chip is fast enough. Older versions need less.', { n: memory(d) });
      // The way back: from the FPS to the settings
      $('goalList').textContent = '';
      for (const b of $('goalPick').children) { b.hidden = +b.value > d.hz; b.setAttribute('aria-pressed', +b.value === Math.min(goal, d.hz)); }
      for (const [pack, name] of [[null, t('Without shader')], [PACKS[0], t('Crystall shader')], [PACKS[1], PACKS[1].name]]) {
        const f = best(d, pack, set, Math.min(goal, d.hz)), li = make('li'), b = make('button', t('Use'));
        li.append(make('b', name), make('span', f ? [pack && pack.levels && t(LEVELS[f.level]), t('{n} chunks', { n: f.far }), `${f.size} %`].filter(Boolean).join(' · ') : t('Not possible on this device')));
        if (f) { b.type = 'button'; b.className = 'use'; b.onclick = () => { $('far').value = f.far; $('size').value = f.size; if (pack && pack.levels) $('level').value = f.level; draw(); }; li.append(b); }
        $('goalList').append(li);
      }
      const by = ['plain', 'shader'].filter(kind => real[kind]).map(kind => { const n = Math.round((mine(kind) - 1) * 100); return `${t(kind === 'plain' ? 'Without shader' : 'With shaders')} \u2066${n < 0 ? '−' : '+'}${Lang.number(Math.abs(n))} %\u2069`; });
      $('realSays').textContent = by.length ? t('Corrected by your FPS, on every device: {n}', { n: by.join(', ') }) : '';
      $('forget').hidden = !by.length;
      const packs = $('packs');
      packs.textContent = '';
      const rows = [{ name: t('Without shader') }, ...PACKS].map((p, i) => ({ name: t(p.name), ...calculate(d, i ? p : null, set) })), most = Math.max(...rows.map(r => r.high));
      for (const r of rows) {
        const li = make('li'), bar = make('i');
        bar.style.width = r.fps / most * 100 + '%';
        li.append(make('span', r.name), bar, make('b', says(r)));
        packs.append(li);
      }
    }
    const all = $('all');
    all.textContent = '';
    devices.forEach((one, i) => {
      const row = make('tr'), name = make('td'), choose = make('button', one.name);
      choose.type = 'button';
      choose.onclick = () => { $('device').value = i; keep(); draw(); $('device').scrollIntoView({ block: 'center' }); $('device').focus({ preventScroll: true }); };
      name.append(choose);
      row.append(name, make('td', one.chip));
      if (one.old) { const no = make('td', t('too old')); no.colSpan = 2; row.className = 'old'; row.append(no); }
      else row.append(make('td', says(calculate(one, null, set))), make('td', says(calculate(one, PACKS[0], set))));
      all.append(row);
    });
  };
  const keep = () => history.replaceState(null, '', '#' + encodeURIComponent(devices[$('device').value].name));

  // The player's own number: the middle of what they see, with the settings above
  const learn = e => {
    e.preventDefault();
    const d = devices[$('device').value], n = +$('realFps').value, pack = $('realPack').value, kind = pack === '' ? 'plain' : 'shader';
    if (!(n > 0)) return;
    const r = calculate(d, pack === '' ? null : PACKS[pack], { ...settings(), plain: 1, shader: 1 });
    // More than the screen can show comes from a benchmark. Just at its limit the number only says: at least this fast
    if (n > r.most + 2) $('free').checked = true;
    const k = !$('free').checked && n >= r.most - 2 ? Math.max(1, r.most / r.can) : n / r.can;
    if (k === 1) delete real[kind]; else real[kind] = +k.toFixed(3);
    save(); draw();
  };
  const save = () => { try { localStorage.setItem('fps.mine', JSON.stringify(real)); } catch {} };

  Lang.ready.then(() => {
    for (const g of groups) {
      const box = make('optgroup');
      box.label = g.name;
      for (const d of g.devices) { const o = make('option', d.name); o.value = devices.indexOf(d); box.append(o); }
      $('device').append(box);
    }
    // The address can name a device. On an iPhone or iPad the size of the screen leaves only a few: the newest of them is a start
    let named = '';
    try { named = decodeURIComponent(location.hash.slice(1)); } catch {}
    const big = Math.max(screen.width, screen.height) * devicePixelRatio, small = Math.min(screen.width, screen.height) * devicePixelRatio;
    let first = devices.findIndex(d => d.name === named);
    if (first < 0 && navigator.maxTouchPoints > 1) first = devices.findIndex(d => Math.abs(d.w - big) < 3 && Math.abs(d.h - small) < 3);
    $('device').value = first < 0 ? devices.findIndex(d => d.name === 'iPhone 16') : first;
    $('device').onchange = () => { keep(); draw(); };
    for (const id of ['far', 'size', 'level', 'minutes', 'doing', 'saver', 'free']) $(id).oninput = draw;
    LEVELS.forEach((name, i) => { const o = make('option', t(name)); o.value = i; $('level').append(o); });
    $('level').value = 1;
    PACKS.forEach((p, i) => { const o = make('option', t(p.name)); o.value = i; $('realPack').append(o); });
    for (const n of [30, 60, 120]) { const b = make('button', n + ' FPS'); b.type = 'button'; b.value = n; b.onclick = () => { goal = n; draw(); }; $('goalPick').append(b); }
    $('measured').onsubmit = learn;
    $('forget').onclick = () => { real = {}; $('realFps').value = ''; save(); draw(); };
    draw();
  });
  window.FPS = { devices, calculate, best, PACKS };
}
