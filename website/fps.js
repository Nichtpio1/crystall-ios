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
    // What is left of the speed when the device is warm
    d.warm = !d.phone || /1[78] Pro/.test(d.name) ? .8 : .65;
    devices.push(d); groups[groups.length - 1].devices.push(d);
  }

  // Milliseconds on GitHub's Macs with an M1. A picture of n million pixels: base + n * pixel
  const M1 = { cpu: 2165, gpu: 27330 };
  const PROCESSOR = { base: 1.5, chunk: .02 };
  const PLAIN = { base: .44, pixel: .88 };
  const PACKS = [
    { name: 'Crystall shader', base: 2.4, pixel: 1.1, processor: .8 },
    { name: 'MakeUp Ultra Fast', base: 2, pixel: 2.1, processor: .8 },
    { name: 'BSL', base: 2.9, pixel: 3.1, processor: .9 },
    { name: 'Complementary', base: 3.5, pixel: 3.9, processor: .9 },
    { name: 'Bliss', base: 6.3, pixel: 7, processor: 1 }];

  const chunks = far => (2 * far + 1) ** 2 / 100;
  const frame = (d, pack, set) => {
    const pixels = d.w * d.h / 1e6 * set.size * set.size, speed = set.warm ? d.warm : 1;
    const cpu = (PROCESSOR.base + PROCESSOR.chunk * chunks(set.far) * 10 + (pack ? pack.processor : 0)) * M1.cpu / d.cpu / speed;
    const gpu = (PLAIN.base + PLAIN.pixel * pixels + (pack ? pack.base + pack.pixel * pixels : 0)) * M1.gpu / d.gpu / speed;
    // The two work at the same time, but wait for each other a little
    const ms = Math.max(cpu, gpu) + .3 * Math.min(cpu, gpu), can = 1000 / ms;
    return { fps: Math.max(1, Math.round(set.free ? can : Math.min(can, d.hz))), can: Math.round(can), limit: !set.free && can >= d.hz ? 'screen' : cpu > gpu ? 'cpu' : 'gpu' };
  };

  const settings = () => ({ far: +$('far').value, size: $('size').value / 100, warm: $('warm').checked, free: $('free').checked });
  const why = (d, r) => r.limit === 'screen' ? t('The most this screen can show. The chip could do about {n}.', { n: Lang.number(r.can) }) : r.limit === 'cpu' ? t('The processor sets the limit. A shorter render distance helps.') : t('The graphics chip sets the limit. A lower resolution helps.');
  const make = (tag, text) => { const e = document.createElement(tag); if (text !== undefined) e.textContent = text; return e; };
  const memory = d => Lang.number(d.ram) + ' GB';

  const draw = () => {
    const d = devices[$('device').value], set = settings();
    $('farSays').textContent = t('{n} chunks', { n: set.far });
    $('sizeSays').textContent = `${Math.round(set.size * 100)} %`;
    $('facts').textContent = [d.chip, `${d.w} × ${d.h}`, `${d.hz} Hz`, t('{n} of memory', { n: memory(d) }), t('up to iOS {n}', { n: d.ios })].join(' · ');
    $('result').hidden = $('set').hidden = d.old;
    $('tooOld').hidden = !d.old;
    if (d.old) $('tooOld').textContent = t('This device is too old. Crystall needs iOS 14, and it stops at iOS {n}.', { n: d.ios });
    else {
      const plain = frame(d, null, set), own = frame(d, PACKS[0], set);
      $('plain').textContent = plain.fps; $('own').textContent = own.fps;
      $('plainWhy').textContent = why(d, plain); $('ownWhy').textContent = why(d, own);
      $('warn').hidden = d.ram > 4;
      $('warn').textContent = d.ram > 4 ? '' : d.ram > 3 ? t('4 GB of memory is little for Minecraft. Keep the render distance short and use few mods.') : t('{n} of memory is very little. New Minecraft versions may close by themselves on this device, even if the chip is fast enough. Older versions need less.', { n: memory(d) });
    }
    const packs = $('packs');
    packs.textContent = '';
    packs.previousElementSibling.hidden = packs.hidden = d.old;
    if (!d.old) {
      const rows = [{ name: t('Without shader') }, ...PACKS].map((p, i) => ({ name: t(p.name), ...frame(d, i ? p : null, set) })), most = Math.max(...rows.map(r => r.fps));
      for (const r of rows) {
        const li = make('li'), bar = make('i');
        bar.style.width = r.fps / most * 100 + '%';
        li.append(make('span', r.name), bar, make('b', r.fps));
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
      else row.append(make('td', frame(one, null, set).fps), make('td', frame(one, PACKS[0], set).fps));
      all.append(row);
    });
  };
  const keep = () => history.replaceState(null, '', '#' + encodeURIComponent(devices[$('device').value].name));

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
    for (const id of ['far', 'size', 'warm', 'free']) $(id).oninput = draw;
    draw();
  });
  window.FPS = { devices, frame, PACKS };
}
