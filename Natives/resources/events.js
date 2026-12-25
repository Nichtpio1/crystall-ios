// The pixel-art scenes for the events of the year, for wallpaper.html: newyear, valentine, easter, halloween.
// (Christmas is the winter night in wallpaper.html itself.)  eventScene(canvas, name, forIcon) gives a function that draws the moment t.
function eventScene(canvas, name, forIcon) {
  "use strict";
  var g = canvas.getContext("2d"), back = document.createElement("canvas"), W = 0, H = 0, u = 0, base = 0, b, r, last = -1, move = null;
  canvas.className = "pixel";
  function rng(seed) { return function () { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed / 0x7fffffff; }; }
  function box(c, col, x, y, w, h) { c.fillStyle = col; c.fillRect(Math.round(x), Math.round(y), Math.max(1, Math.round(w)), Math.max(1, Math.round(h))); }
  function disc(c, col, x, y, rad) { c.fillStyle = col; x = Math.round(x); y = Math.round(y); for (var i = -rad; i <= rad; i++) { var w = Math.floor(Math.sqrt(rad * rad + 1 - i * i)); c.fillRect(x - w, y + i, w * 2 + 1, 1); } }
  // Even bands of colour, broken up in a checkerboard where they meet
  function sky(colours, to) {
    for (var i = 0; i < H; i++) {
      var p = i / to * colours.length, n = Math.min(colours.length - 1, Math.floor(p)), f = p - n;
      b.fillStyle = colours[n]; b.fillRect(0, i, W, 1);
      if (f > .72 && n < colours.length - 1) { b.fillStyle = colours[n + 1]; for (var x = i % 2; x < W; x += 2) b.fillRect(x, i, 1, 1); }
    }
  }
  function hill(y, amp, wave, off, light, shade, edge) {
    var top = [];
    for (var c = 0; c < W; c++) {
      var h = Math.round(y - amp * (Math.sin(c / wave + off) * .6 + Math.sin(c / wave * 2.3 + off * 2) * .25));
      top.push(h); b.fillStyle = light; b.fillRect(c, h, 1, H - h);
      if (edge) { b.fillStyle = edge; b.fillRect(c, h, 1, 1 + (c * 7 % 5 === 0 ? 1 : 0)); }
      b.fillStyle = shade; for (var d = h + 3; d < H; d++) if ((c * 7 + d * 13 + ((c >> 3) * d)) % 29 === 0) b.fillRect(c, d, 2, 1);
    }
    return function (x) { return top[Math.max(0, Math.min(W - 1, Math.round(x)))]; };
  }
  function stars(n, to) { var s = []; for (var i = 0; i < n; i++) s.push([Math.floor(r() * W), Math.floor(r() * to), r() * 7, r()]); return s; }
  function twinkle(s, t) { s.forEach(function (q) { g.globalAlpha = .3 + .5 * q[3] * (.6 + .4 * Math.sin(t * 1.3 + q[2])); g.fillStyle = "#fff"; g.fillRect(q[0], q[1], 1, 1); }); g.globalAlpha = 1; }
  function heartAt(x, y) { var a = x * x + y * y - 1; return a * a * a - x * x * y * y * y <= 0; } // y up, about -1.2 to 1.2
  // Rows of letters: every letter is a colour, a space is nothing
  function sprite(c, rows, colours, x, y, flip) {
    x = Math.round(x); y = Math.round(y);
    for (var j = 0; j < rows.length; j++) for (var i = 0; i < rows[j].length; i++) {
      var k = rows[j][flip ? rows[j].length - 1 - i : i];
      if (k !== " ") { c.fillStyle = colours[k]; c.fillRect(x + i, y + j, 1, 1); }
    }
  }

  var SCENES = {
    // ---------- Carnival: a street with garlands, confetti in the air ----------
    carnival: function () {
      base = Math.round(H * .74);
      sky(["#1b1040", "#2a1658", "#43207a", "#6a2b86", "#94407f", "#c25f72"], base);
      for (var x = -4, w; x < W; x += w + 1) { w = Math.round(u * (.1 + r() * .08)); var h = Math.round(u * (.14 + r() * .16)), c = ["#3b2a63", "#4a2e5e", "#2f2a5c"][Math.floor(r() * 3)];
        box(b, c, x, base - h, w, h); box(b, "#1d1238", x, base - h - 2, w, 2);
        for (var yy = base - h + 4; yy < base - 5; yy += 7) for (var xx = x + 3; xx < x + w - 3; xx += 6) if (r() < .6) box(b, r() < .7 ? "#ffd27a" : "#8fd6ff", xx, yy, 2, 3); }
      hill(base - 3, u * .008, u * .5, 1, "#2b1b3f", "#241636"); var cols = ["#ffd23f", "#ff5d8f", "#3ec1d3", "#8ac926", "#a66cff"];
      for (x = 0; x < W; x += 5) { var yy2 = Math.round(H * .16 + Math.abs(Math.sin(x / u * 7)) * u * .06); box(b, "#1d1238", x, yy2, 5, 1); box(b, cols[(x / 5) % 5], x + 1, yy2 + 1, 3, 1); box(b, cols[(x / 5) % 5], x + 2, yy2 + 2, 1, 2); }
      var bits = []; for (var i = 0; i < W * H / 700; i++) bits.push([r() * W, r() * H, r(), cols[i % 5]]);
      return function (t) { bits.forEach(function (q) { var y = (q[1] + t * (6 + 9 * q[2])) % H; box(g, q[3], q[0] + Math.sin(t * 1.4 + q[2] * 9) * 3, y, 1 + (Math.sin(t * 5 + q[2] * 20) > 0), 2); }); };
    },

    // ---------- Minecraft's birthday: blocks of land and a cake ----------
    birthday: function () {
      base = Math.round(H * .72);
      sky(["#4f8fe0", "#66a4ea", "#82baf0", "#a5d0f5", "#cbe5f9"], base);
      var bl = Math.max(4, Math.round(u * .045)), x, i, w = bl * 6, l = Math.round(W * .72) - (w >> 1);
      for (i = 0; i < 5; i++) { var cx = Math.round(r() * W), cy = Math.round(H * (.08 + r() * .25)); box(b, "#ffffff", cx, cy, bl * 5, bl); box(b, "#eef6ff", cx + bl, cy - bl, bl * 2, bl); }
      for (x = 0; x < W; x += bl) { var top = x + bl > l && x < l + w ? base - bl * 2 : base - bl * Math.round(1.6 + Math.sin(x / u * 4) + Math.sin(x / u * 9) * .5);
        box(b, "#8a5a38", x, top, bl, H - top); box(b, "#5fa83f", x, top, bl, Math.max(2, bl >> 1)); box(b, "#4c8a32", x, top + (bl >> 1), bl >> 1, 1);
        for (i = top + bl; i < H; i += 3) if (r() < .3) box(b, "#6f472b", x + Math.floor(r() * bl), i, 2, 2); }
      var y = base - bl * 2;
      box(b, "#c98a55", l, y - bl * 2, w, bl * 2); box(b, "#fdf4ea", l, y - bl * 3, w, bl); for (x = 0; x < w; x += bl) box(b, "#fdf4ea", l + x, y - bl * 2, bl >> 1, bl >> 1);
      for (x = bl; x < w; x += bl * 2) box(b, "#d0342c", l + x, y - bl * 3 - (bl >> 1), bl >> 1, bl >> 1);
      var candles = [1, 3, 5].map(function (k) { var cx = l + bl * k - 1; box(b, "#3f6fd0", cx, y - bl * 4, 2, bl); return cx; });
      return function (t) { candles.forEach(function (cx, i) { var f = Math.sin(t * 9 + i * 2) > 0; box(g, "#ffb02e", cx, y - bl * 4 - 3, 2, 3); box(g, "#fff2a8", cx + (f ? 1 : 0), y - bl * 4 - 4, 1, 2); }); };
    },

    // ---------- Summer: sun over the sea, a palm on the beach ----------
    summer: function () {
      base = Math.round(H * .6);
      sky(["#2f8fd0", "#57aede", "#86cbe8", "#bde4ea", "#ffe9b8"], base);
      var sx = Math.round(W * .7), sy = Math.round(base * .42), sr = Math.round(u * .08), x, i;
      b.globalAlpha = .25; disc(b, "#fff2a8", sx, sy, Math.round(sr * 1.5)); b.globalAlpha = 1; disc(b, "#ffe066", sx, sy, sr);
      box(b, "#1f86b3", 0, base, W, H - base); box(b, "#176f9a", 0, base + u * .09, W, H);
      var sand = hill(base + u * .2, u * .025, u * .7, 3, "#f0d08a", "#dcb869", "#fbe6b0");
      var px = Math.round(W * .18), py = Math.round(sand(px) + 3);
      for (i = 0; i < u * .28; i++) box(b, i % 4 ? "#8a5a32" : "#6d4526", px + Math.sin(i / (u * .28) * 1.6) * u * .05, py - i, 4, 1);
      var tx = px + Math.sin(1.6) * u * .05 + 2, ty = py - Math.round(u * .28);
      [[-1, .1], [-.8, -.5], [-.1, -.8], [.7, -.55], [1, .05]].forEach(function (d) { for (var k = 0; k < u * .13; k++) { var q = k / (u * .13); box(b, "#2f8a4a", tx + d[0] * k, ty + d[1] * k + q * q * u * .06, 3, 2 + (1 - q) * 2); } });
      var waves = []; for (i = 0; i < 40; i++) waves.push([r() * W, base + 3 + r() * u * .16, r() * 7]);
      return function (t) { waves.forEach(function (q) { if (q[1] < sand(q[0]) - 2) box(g, "#8fd4ec", q[0] + Math.sin(t * .8 + q[2]) * 5, q[1], 4, 1); }); };
    },
    // ---------- New Year: a city by the river at midnight, and fireworks over it ----------
    newyear: function () {
      base = Math.round(H * .72);
      sky(["#060919", "#0a0f27", "#101638", "#191d49", "#28275a", "#3d3269", "#5a3f73"], base);
      var st = stars(W * base / 520, base * .6), far = [], x, i, w, h;
      function windows(x, y, w, h, some) {
        for (var yy = y + 3; yy < y + h - 2; yy += 4) for (var xx = x + 2; xx < x + w - 2; xx += 3) if (r() < some) box(b, r() < .8 ? (r() < .5 ? "#ffd27a" : "#f0a955") : "#a9cfff", xx, yy, 1, 2);
      }
      for (x = -4; x < W; x += w) { w = Math.round(u * (.05 + r() * .06)); h = Math.round(u * (.1 + r() * .22)); box(b, "#1c1f4a", x, base - h, w, h); windows(x, base - h, w, h, .16); }
      var cx = Math.round(W * .2);
      for (x = -6; x < W; x += w + Math.round(r() * 3)) {
        w = Math.round(u * (.06 + r() * .08)); h = Math.round(u * (.07 + r() * .2));
        if (Math.abs(x + w / 2 - cx) < u * .13) h = Math.round(u * .06);
        box(b, "#0e1233", x, base - h, w, h); box(b, "#181d48", x, base - h, w, 1);
        if (r() < .4) box(b, "#0e1233", x + w / 2, base - h - u * .04, 1, u * .04);
        windows(x, base - h, w, h, .34);
      }
      // the clock tower, a moment after midnight
      var tw = Math.max(9, Math.round(u * .075)) | 1, th = Math.round(u * .36), l = cx - (tw >> 1), ty = base - th;
      box(b, "#2a2550", l, ty, tw, th); box(b, "#3a3264", l, ty, 2, th); box(b, "#1a1840", l + tw - 2, ty, 2, th);
      for (i = ty + tw + 5; i < base - 4; i += 6) box(b, "#ffd27a", cx, i, 1, 3);
      box(b, "#4a3f77", l - 1, ty - 1, tw + 2, 2); box(b, "#4a3f77", l - 1, ty + tw + 1, tw + 2, 1);
      var roof = Math.round(tw * 1.5);
      for (i = 0; i < roof; i++) { var half = Math.round((tw / 2) * (i + 1) / roof); box(b, "#23204a", cx - half, ty - 1 - roof + i, half * 2 + 1, 1); }
      box(b, "#ffd76a", cx, ty - roof - 5, 1, 5);
      var cr = (tw >> 1) - 1, cy = ty + 1 + cr + 1;
      disc(b, "#ffeebc", cx, cy, cr); box(b, "#2a2550", cx, cy - cr + 1, 1, cr); box(b, "#7a5c3a", cx + 1, cy - cr + 2, 1, cr - 1);
      // the river: the city upside down, darker, in stripes
      var deep = H - base, copy = document.createElement("canvas"); copy.width = W; copy.height = base; copy.getContext("2d").drawImage(back, 0, 0, W, base, 0, 0, W, base);
      for (i = 0; i < deep; i++) { b.globalAlpha = 1; box(b, "#080b20", 0, base + i, W, 1); b.globalAlpha = .5 * (1 - i / deep) + .1; b.drawImage(copy, 0, Math.max(0, base - 1 - Math.round(i * 1.4)), W, 1, (i * 5 % 7) % 3 - 1, base + i, W, 1); }
      b.globalAlpha = 1;
      // the bank with its railing, lamps, and people who look up
      var bank = H - Math.max(9, Math.round(u * .075)), lamps = [];
      box(b, "#0a0c1f", 0, bank, W, H - bank); box(b, "#1b1e3d", 0, bank, W, 1);
      box(b, "#141735", 0, bank - 6, W, 1); for (x = 2; x < W; x += 5) box(b, "#141735", x, bank - 6, 1, 6);
      for (x = Math.round(W * .06); x < W; x += Math.round(u * .42)) { box(b, "#3a3d66", x, bank - 21, 1, 21); box(b, "#4a4e7d", x - 2, bank - 24, 5, 1); box(b, "#3a3d66", x - 1, bank - 2, 3, 2); lamps.push([x, bank - 22]); }
      for (i = 0; i < W / 22; i++) {
        x = Math.round(W * .1 + r() * W * .85); var up = r() < .5, col = ["#1f2350", "#3a2347", "#23304f"][i % 3], py = bank + 2;
        box(b, "#05060f", x, py - 3, 4, 4); box(b, col, x, py - 8, 4, 6); box(b, "#c79a78", x + .4, py - 11, 3, 3); box(b, "#2a1b1d", x + .4, py - 12, 3, 2);
        if (up) { box(b, col, x - 1, py - 12, 1, 5); box(b, col, x + 4, py - 12, 1, 5); }
      }
      var colours = [["#ff5c6c", "#ffc2c7"], ["#ffd23f", "#fff3c0"], ["#4fd1ff", "#d6f5ff"], ["#b57bff", "#eadbff"], ["#6df08a", "#dcffe3"], ["#ff9d42", "#ffe2bf"]], rockets = [];
      for (i = 0; i < 9; i++) rockets.push({ wait: i * .57 + (i % 4) * .9, long: 3.3 + (i % 3) * .45 });
      return function (t) {
        twinkle(st, t);
        rockets.forEach(function (k, i) {
          var c = (t + k.wait) / k.long, n = Math.floor(c), p = (c - n) * k.long, q = rng(n * 97 + i * 31 + 5); q(); q();
          var x = W * (.32 + .64 * q()), y = base * (.14 + .36 * q()), co = colours[Math.floor(q() * 6)], size = u * (.12 + .11 * q()), ring = q() < .3;
          if (p < .8) { // the way up
            var e = 1 - Math.pow(1 - p / .8, 2);
            for (var a = 0; a < 6; a++) { g.globalAlpha = .9 - a * .15; box(g, a ? "#ffb35c" : "#fff", x + Math.sin(p * 20 + a) * .6, base - (base - y) * e + a * 2, 1, 1); }
          } else if (p < 3) {
            var s = p - .8, out = 1 - Math.exp(-s * 2.6), fade = Math.max(0, 1 - s / 2.1), many = 40;
            if (s < .12) { g.globalAlpha = .9; disc(g, "#fff", x, y, 3); }
            for (a = 0; a < many; a++) {
              var w = a / many * 6.283 + i, d = size * out * (ring ? 1 : a % 3 === 0 ? .55 : a % 3 === 1 ? .82 : 1);
              for (var tail = 0; tail < 3; tail++) {
                var dd = d * (1 - tail * .09), fx = x + Math.cos(w) * dd, fy = y + Math.sin(w) * dd + s * s * u * .028 * (1 - tail * .1);
                g.globalAlpha = fade * (1 - tail * .3) * (s > 1.1 && (a * 7 + Math.floor(t * 12)) % 4 === 0 ? .25 : 1);
                box(g, tail ? co[0] : co[1], fx, fy, 1, 1);
                if (!tail && fy < base) { g.globalAlpha *= .3; box(g, co[0], fx + Math.sin(t * 5 + a) * 2, Math.min(bank - 1, base + (base - fy) * .55), 2, 1); }
              }
            }
          }
          g.globalAlpha = 1;
        });
        lamps.forEach(function (q) { g.globalAlpha = .16; disc(g, "#ffd48a", q[0], q[1], 5); g.globalAlpha = 1; box(g, "#ffe6ad", q[0] - 1, q[1] - 1, 3, 2); });
      };
    },

    // ---------- Valentine's Day: sunset, a tree in the shape of a heart, balloons ----------
    valentine: function () {
      base = Math.round(H * .74);
      sky(["#251338", "#3a1b49", "#572557", "#7b3361", "#a34a68", "#c96a70", "#e6917d", "#f4b896"], base);
      var st = stars(W * base / 900, base * .4), x, i;
      disc(b, "#ffd9a8", W * .46, base - u * .05, Math.round(u * .1)); disc(b, "#ffecc9", W * .46, base - u * .05, Math.round(u * .08));
      for (i = 0; i < 7; i++) { x = r() * W; var y = base * (.35 + r() * .5), w = u * (.14 + r() * .2); box(b, "#d9807f", x, y, w, 2); box(b, "#eba08c", x + w * .15, y - 1, w * .55, 1); }
      hill(base + u * .01, u * .06, u * .5, 1.2, "#8a4168", "#7d395f"); hill(base + u * .05, u * .05, u * .36, 4, "#6d3159", "#612a50");
      var mid = hill(base + u * .1, u * .035, u * .5, 2.2, "#552848", "#4a213f", "#6b345a");
      for (x = 4; x < W; x += 9 + Math.floor(r() * 16)) { var s = Math.round(u * (.018 + r() * .018)); box(b, "#33182f", x, mid(x) - s * 2, 1, s * 2 + 2); disc(b, r() < .5 ? "#7a3158" : "#8c3a63", x, mid(x) - s * 2, s); disc(b, "#a24a70", x - 1, mid(x) - s * 2 - 1, Math.max(1, s - 2)); }
      var near = hill(base + u * .19, u * .03, u * .62, 5.4, "#3b1c38", "#311630", "#57294b");
      // the tree
      var tx = Math.round(W * .8), ty = near(tx) + 3, hr = Math.round(u * .15), hy = ty - Math.round(u * .3);
      for (i = 0; i < ty - hy; i++) { var half = Math.max(1, Math.round(u * .011 * (1 + Math.pow(i / (ty - hy), 5) * 1.6))); box(b, "#3a1c26", tx - half, hy + i, half * 2 + 1, 1); box(b, "#59303a", tx - half, hy + i, 1, 1); }
      for (var yy = -Math.round(hr * 1.3); yy <= hr * 1.3; yy++) for (var xx = -Math.round(hr * 1.3); xx <= hr * 1.3; xx++) if (heartAt(xx / hr, -yy / hr)) {
        var k = r() * .5 + (-xx * .5 - yy) / hr * .5 + .25; b.fillStyle = k > .75 ? "#ffc0d0" : k > .45 ? "#f68cab" : k > .1 ? "#df5c86" : "#b83c6b"; b.fillRect(tx + xx, hy + yy, 1, 1);
      }
      for (i = 0; i < 50; i++) box(b, r() < .5 ? "#df5c86" : "#f68cab", tx + (r() - .5) * hr * 3.2, ty + r() * r() * u * .07, 2, 1);
      // two on a bench under it
      var bx = Math.round(tx - u * .24), by = near(bx) + 4;
      box(b, "#26121f", bx - 9, by - 5, 1, 6); box(b, "#26121f", bx + 9, by - 5, 1, 6);
      box(b, "#3f7f9a", bx - 6, by - 12, 5, 8); box(b, "#4a2d22", bx - 6, by - 17, 5, 5); box(b, "#c14d6b", bx + 1, by - 12, 5, 8); box(b, "#d99a4e", bx + 1, by - 17, 5, 7);
      box(b, "#6d3f34", bx - 10, by - 9, 21, 2); box(b, "#59322b", bx - 10, by - 6, 21, 2);
      for (i = 0; i < W / 7; i++) { x = Math.floor(r() * W); var fy = near(x) + 4 + Math.floor(r() * u * .1); box(b, "#2a4a35", x, fy, 1, 3); box(b, ["#e23f5f", "#f4708f", "#ffd3dc"][i % 3], x - .4, fy - 2, 2, 2); }
      var petals = []; for (i = 0; i < 46; i++) petals.push([r(), r(), r(), r() * 7]);
      function balloon(x, y, s, main, stripe) {
        for (var i = -s; i <= s * 1.35; i++) { var w = i <= 0 ? Math.sqrt(s * s - i * i) : s * (1 - Math.pow(i / (s * 1.5), 1.7)); w = Math.max(1, Math.round(w)); box(g, main, x - w, y + i, w * 2 + 1, 1); box(g, stripe, x - w * .38, y + i, Math.max(1, w * .76), 1); g.globalAlpha = .25; box(g, "#1a0a20", x + w * .55, y + i, Math.max(1, w * .45), 1); g.globalAlpha = 1; }
        var c = Math.max(2, Math.round(s * .3)); box(g, "#3a1c26", x - c, y + s * 1.35, 1, c + 1); box(g, "#3a1c26", x + c, y + s * 1.35, 1, c + 1); box(g, "#7a4a35", x - c, y + s * 1.35 + c, c * 2 + 1, c + 1);
      }
      return function (t) {
        twinkle(st, t);
        balloon((W * .2 + t * 1.1) % (W + 60) - 30 + 0, base * .3 + Math.sin(t * .4) * 3, Math.round(u * .055), "#d9476b", "#ffe1d6");
        balloon((W * .62 + t * .7) % (W + 60) - 30, base * .47 + Math.sin(t * .5 + 2) * 2, Math.round(u * .034), "#6f4fa8", "#f2c14e");
        for (var i = 0; i < 9; i++) { // little hearts on their way up
          var p = (t * .05 + i / 9) % 1, x = W * ((i * .37 + .08) % 1) + Math.sin(t * .7 + i) * 4;
          g.globalAlpha = .75 * Math.sin(p * 3.14); sprite(g, i % 3 ? ["a a", "aaa", " a "] : ["aa aa", "aabaa", "aaaaa", " aaa ", "  a  "], { a: "#ff9db6", b: "#ffd9e2" }, x, base * 1.1 * (1 - p));
        }
        petals.forEach(function (q) {
          var p = (t * (.05 + .05 * q[2]) + q[1]) % 1; g.globalAlpha = p > .85 ? (1 - p) / .15 : 1;
          box(g, q[2] < .5 ? "#f68cab" : "#ffc0d0", tx + (q[0] - .5) * hr * 2 - p * u * .3 + Math.sin(t * 1.6 + q[3]) * 3, hy + p * (ty - hy + u * .06), Math.sin(t * 3 + q[3]) > 0 ? 2 : 1, 1);
        });
        g.globalAlpha = 1;
      };
    },

    // ---------- Easter: a spring morning, a windmill, painted eggs in the grass and a rabbit ----------
    easter: function () {
      base = Math.round(H * .68);
      sky(["#2f5f95", "#3f73a6", "#5589b5", "#71a1c1", "#94b9c8", "#bccfc7", "#e2dcbd", "#f3d9a4"], base);
      var x, i, k; disc(b, "#ffe9b4", W * .7, base * .6, Math.round(u * .06)); disc(b, "#fff6d8", W * .7, base * .6, Math.round(u * .046));
      hill(base, u * .07, u * .5, .6, "#6f9f8a", "#66957f"); var far = hill(base + u * .045, u * .05, u * .42, 3.1, "#5d9364", "#548959", "#76aa74");
      for (x = 2; x < W; x += 5 + Math.floor(r() * 12)) { k = Math.round(u * (.012 + r() * .014)); disc(b, "#3f7450", x, far(x) - k, k); disc(b, "#4d855b", x - 1, far(x) - k - 1, Math.max(1, k - 1)); }
      // the windmill stands here; its sails turn
      var mx = Math.round(W * .2), my = far(mx) + 2, mh = Math.round(u * .17), hub = [mx, my - mh];
      for (i = 0; i < mh; i++) { var half = Math.round(u * .02 + u * .017 * i / mh); box(b, "#efe6d2", mx - half, my - mh + i, half * 2 + 1, 1); box(b, "#cbbd9f", mx + half - 2, my - mh + i, 3, 1); }
      var cap = Math.round(u * .03); for (i = 0; i < cap; i++) box(b, "#a5503f", mx - Math.round((cap - 2) * (i + 2) / cap), my - mh - cap + i, Math.round((cap - 2) * (i + 2) / cap) * 2 + 1, 1);
      box(b, "#6b4a34", mx - 2, my - 7, 4, 7); box(b, "#4a6d8c", mx - 1, my - mh * .55, 3, 3);
      var mid = hill(base + u * .12, u * .035, u * .5, 1.9, "#5a9a4a", "#508e42", "#7ab85d");
      function tree(x, y, s) {
        box(b, "#5c4033", x - s * .09, y - s, s * .18, s + 1); box(b, "#7a5846", x - s * .09, y - s, 1, s + 1);
        [[-.42, -1.1, .42], [.42, -1.12, .4], [0, -1.5, .5], [0, -1.05, .45]].forEach(function (q) { disc(b, "#d987a5", x + q[0] * s, y + q[1] * s, Math.round(q[2] * s)); });
        for (var i = 0; i < s * s * .9; i++) { var a = r() * 6.3, d = Math.sqrt(r()) * s * .78, px = Math.cos(a) * d, py = Math.sin(a) * d * .75; box(b, r() < .5 - py / s * .5 ? "#ffd6e2" : "#f2aac1", x + px, y - s * 1.28 + py, 1, 1); }
      }
      for (x = W * .36; x < W; x += u * (.3 + r() * .25)) tree(Math.round(x), mid(x) + 2, Math.round(u * (.05 + r() * .02)));
      var near = hill(base + u * .21, u * .03, u * .66, 5, "#478a3a", "#3c7a31", "#69ad4c");
      tree(Math.round(W * .9), near(W * .9) + 3, Math.round(u * .11));
      // the fence
      for (x = 0; x < W * .3; x += 7) { var ft = near(x) - 7; box(b, "#e4d6ba", x, ft, 3, 11); box(b, "#c3b290", x + 2, ft, 1, 11); box(b, "#e4d6ba", x, ft + 3, 7, 2); }
      for (i = 0; i < W * .9; i++) { x = Math.floor(r() * W); var gy = near(x) + 3 + Math.floor(r() * (H - near(x))); box(b, r() < .5 ? "#69ad4c" : "#2f6a2b", x, gy, 1, 2); }
      for (i = 0; i < W / 6; i++) { x = Math.floor(r() * W); var fy = near(x) + 5 + Math.floor(r() * u * .13), fc = ["#f2c230", "#e5566d", "#f3f0e6", "#a56cc9"][i % 4]; box(b, "#2f6a2b", x, fy, 1, 4); box(b, fc, x - 1, fy - 2, 3, 2); box(b, fc, x - 1, fy - 3, 1, 1); box(b, fc, x + 1, fy - 3, 1, 1); }
      var eggs = [["#5bb0d8", "#f7f2df"], ["#ec7a94", "#fbe3a2"], ["#f2c230", "#d9604f"], ["#8f6cc4", "#d9f0c4"], ["#69bd8b", "#fbf3dc"]];
      function egg(x, y, s, c) {
        for (var i = 0; i < s * 1.35; i++) { var q = i / (s * 1.35), w = Math.max(1, Math.round(s * .56 * Math.sqrt(1 - Math.pow(2 * Math.min(.97, q + .02) - 1, 2)) * (.82 + .24 * q))); box(b, Math.floor(q * 5) % 2 ? c[1] : c[0], x - w, y - s * 1.35 + i, w * 2, 1); if (Math.floor(q * 5) === 2) for (var d = -w; d < w; d += 3) box(b, c[1], x + d, y - s * 1.35 + i, 1, 1); b.globalAlpha = .18; box(b, "#1c2a18", x + w * .45, y - s * 1.35 + i, Math.max(1, w * .55), 1); b.globalAlpha = 1; }
        for (i = -s * .6; i < s * .7; i += 2) box(b, "#69ad4c", x + i, y - 1 - (i & 1), 1, 3);
      }
      for (i = 0; i < Math.max(5, W / 38); i++) { x = Math.round(W * .04 + (i + r() * .6) * W / Math.max(5, W / 38)); egg(x, near(x) + Math.round(u * (.05 + r() * .09)), Math.round(u * (.04 + r() * .018)), eggs[i % 5]); }
      var clouds = []; for (i = 0; i < 6; i++) { var c = document.createElement("canvas"), cw = Math.round(u * (.16 + r() * .16)), ch = Math.round(cw * .34); c.width = cw; c.height = ch; var cc = c.getContext("2d");
        for (k = 0; k < 7; k++) disc(cc, "#dfe9ee", cw * (.2 + .6 * k / 6), ch * .68, Math.round(ch * (.18 + .26 * Math.sin(k / 6 * 3.14) * (.7 + .5 * r())))); cc.globalCompositeOperation = "source-atop"; box(cc, "#f8f7f0", 0, 0, cw, ch * .55); cc.globalCompositeOperation = "source-over"; clouds.push([c, r(), .06 + r() * .4, .8 + r()]); }
      var sit = ["  p p    ", " pwpw    ", " pwpw    ", " wwww    ", "wwkwww   ", "nwwwwwww ", " wwwwwwww", "  wwwwwwt", "  wwwwwww", " ww  www "], jump = ["   ppp    ", " ppwww    ", "  wwwww   ", "nwkwwwwww ", " wwwwwwwwt", "  wwwwwwww", " ww    ww ", "ww      ww"], fur = { w: "#f6efe4", p: "#e9b4b8", k: "#3a2a2a", n: "#e08a94", t: "#ffffff" };
      return function (t) {
        clouds.forEach(function (q) { g.globalAlpha = .9; g.drawImage(q[0], Math.round((q[1] * (W + 90) + t * q[3]) % (W + 90) - 80), Math.round(base * q[2])); });
        g.globalAlpha = 1;
        for (var s = 0; s < 4; s++) { // the sails
          var a = t * .5 + s * 1.5708, len = u * .085;
          for (var i = 2; i < len; i++) { box(g, "#5a4332", hub[0] + Math.cos(a) * i, hub[1] + Math.sin(a) * i, 1, 1); if (i > 5) for (var d = 1; d < 4; d++) box(g, "#f4ead6", hub[0] + Math.cos(a) * i - Math.sin(a) * d, hub[1] + Math.sin(a) * i + Math.cos(a) * d, 1, 1); }
        }
        // three hops, then it sits a while
        var lap = 26, p = (t % lap) / lap, hop = p * lap, hops = Math.floor(hop / 4) * 3 + Math.min(3, (hop % 4) / .5), part = hops % 1, x = W + 12 - hops * (W + 30) / 19, up = part > 0 && part < 1 ? Math.sin(part * 3.14) * u * .035 : 0;
        sprite(g, up ? jump : sit, fur, x, near(x) + 8 - up);
        for (i = 0; i < 4; i++) { // butterflies
          var bx = W * (.15 + i * .22) + Math.sin(t * .5 + i * 2) * u * .1, by = base + u * .1 + Math.sin(t * 1.1 + i) * u * .05, open = Math.floor(t * 8 + i) % 2, co = ["#f2c230", "#ffffff", "#ef8fb0", "#7cc4ea"][i];
          box(g, "#3a2a2a", bx, by, 1, 2); box(g, co, bx - (open ? 2 : 1), by - 1, open ? 2 : 1, 2); box(g, co, bx + 1, by - 1, open ? 2 : 1, 2);
        }
      };
    },

    // ---------- Halloween: a crooked house on the hill, pumpkins, bats before the moon ----------
    halloween: function () {
      base = Math.round(H * .74);
      sky(["#0f0819", "#180c26", "#271334", "#3f1a3e", "#632640", "#8f3a36", "#bd5a2d", "#dd8436"], base);
      var x, i, mr = Math.round(u * .115), mx = Math.round(W * .7), my = Math.round(base * .36), st = stars(W * base / 700, base * .5).filter(function (q) { return Math.hypot(q[0] - mx, q[1] - my) > mr + 2; });
      b.globalAlpha = .12; disc(b, "#ffd98a", mx, my, Math.round(mr * 1.35)); b.globalAlpha = 1;
      disc(b, "#f7e2a4", mx, my, mr); [[-.4, -.3, .2], [.3, .1, .26], [-.15, .5, .16], [.45, -.5, .12], [-.6, .2, .1]].forEach(function (q) { disc(b, "#e3c67c", mx + q[0] * mr, my + q[1] * mr, Math.max(1, Math.round(q[2] * mr))); });
      hill(base, u * .07, u * .4, 2, "#4c2038", "#421b32"); hill(base + u * .05, u * .045, u * .3, 4.4, "#341730", "#2c1229");
      function bare(x, y, len, a, wide) {
        if (len < 3) return;
        for (var i = 0; i < len; i++) box(b, "#150a18", x + Math.cos(a) * i, y + Math.sin(a) * i, Math.max(1, wide * (1 - i / len * .4)), 1);
        var ex = x + Math.cos(a) * len, ey = y + Math.sin(a) * len; bare(ex, ey, len * (.6 + r() * .15), a - .35 - r() * .35, wide * .6); bare(ex, ey, len * (.55 + r() * .2), a + .3 + r() * .4, wide * .6);
      }
      var mid = hill(base + u * .1, u * .06, u * .55, 1.1, "#241024", "#1d0c1e", "#3a1a36");
      // the house
      var hx = Math.round(W * .2), hw = Math.round(u * .19), hh = Math.round(u * .13), hy = mid(hx) + 4, l = hx - (hw >> 1), wall = "#1a0d20", lit = [];
      function roof(x, y, w, h, bend) { for (var i = 0; i < h; i++) { var q = (i + 1) / h, half = Math.max(1, Math.round(w / 2 * (q * .55 + q * q * .45))); box(b, "#0e0613", x - half + (1 - q) * bend, y - h + i, half * 2 + 1, 1); if (i % 4 === 3) box(b, "#22112a", x - half + 1 + (1 - q) * bend, y - h + i, half * 2 - 1, 1); } }
      box(b, wall, l, hy - hh, hw, hh); for (i = 3; i < hh; i += 4) box(b, "#24132c", l, hy - hh + i, hw, 1);
      roof(hx, hy - hh, hw * 1.16, u * .075, 3);
      var tw = Math.round(hw * .32), th = Math.round(hh * 1.65), t2 = Math.round(hw * .26);
      box(b, wall, l - tw * .3, hy - th, tw, th); roof(l - tw * .3 + tw / 2, hy - th, tw * 1.5, u * .11, -5);
      box(b, wall, l + hw - t2 * .8, hy - hh * 1.3, t2, hh * 1.3); roof(l + hw - t2 * .3, hy - hh * 1.3, t2 * 1.5, u * .08, 4);
      box(b, "#0e0613", l + hw * .62, hy - hh - u * .085, 4, u * .06);
      var pw = Math.max(3, Math.round(u * .018)); [[.3, .36], [.62, .36], [.3, .74], [.78, .74]].forEach(function (q) { lit.push([Math.round(l + hw * q[0]), Math.round(hy - hh * (1.12 - q[1])), pw, pw + 1]); });
      lit.push([Math.round(l - tw * .3 + tw / 2 - pw / 2), Math.round(hy - th * .82), pw, pw + 2]); lit.push([Math.round(l + hw - t2 * .3 - pw / 2), Math.round(hy - hh * 1.12), pw, pw + 1]);
      box(b, "#0b0510", hx - 2, hy - hh * .36, 6, hh * .36 + 1); box(b, "#d98a2b", hx + 2, hy - hh * .16, 1, 1);
      bare(W * .44, mid(W * .44) + 3, u * .075, -1.7, 3); bare(W * .035, mid(W * .035) + 3, u * .06, -1.35, 2);
      var near = hill(base + u * .19, u * .03, u * .6, 5.2, "#160a19", "#100713", "#2e1530");
      bare(W * .93, near(W * .93) + 4, u * .15, -1.75, 5);
      for (x = W * .34; x < W * .8; x += u * (.09 + r() * .07)) { // graves
        var gw = Math.round(u * .035), gh = Math.round(u * (.045 + r() * .02)), gy = near(x) + 5; box(b, "#4a3d55", x, gy - gh, gw, gh); box(b, "#4a3d55", x + 1, gy - gh - 1, gw - 2, 1); box(b, "#5f5069", x, gy - gh, 1, gh); box(b, "#33283d", x + gw * .3, gy - gh * .72, gw * .45, 1); box(b, "#33283d", x + gw * .3, gy - gh * .5, gw * .45, 1); box(b, "#160a19", x - 1, gy - 1, gw + 2, 3);
      }
      for (x = 0; x < W; x += 6) if (x < W * .3 || x > W * .84) { var ft = near(x) - 9 + (x * 7 % 3); box(b, "#0b0510", x, ft, 1, 13); box(b, "#0b0510", x - 1, ft + 1, 3, 1); box(b, "#0b0510", x, near(x) - 4, 6, 1); }
      var pumpkins = [];
      function pumpkin(x, y, s) {
        for (var i = -s; i <= s * .8; i++) { var w = Math.round(Math.sqrt(Math.max(0, 1 - Math.pow(i / (s * 1.04), 2))) * s * 1.25); for (var c = -w; c <= w; c++) { var q = Math.abs(c / (s * 1.25)), rib = Math.abs(Math.sin((c / (s * 1.25)) * 6.2)); b.fillStyle = q > .82 ? "#a3421a" : rib < .3 ? "#b8511b" : i < -s * .4 && c < 0 ? "#f59a3c" : "#e5752a"; b.fillRect(x + c, y - Math.round(s * .8) + i, 1, 1); } }
        box(b, "#4f6b2c", x - 1, y - s * 1.8 - Math.max(2, s * .35), Math.max(2, s * .3), Math.max(3, s * .5)); pumpkins.push([x, y - Math.round(s * .8), s]);
      }
      [[.09, .1, .034], [.155, .13, .05], [.29, .09, .03], [.52, .11, .042], [.585, .13, .03], [.83, .12, .052], [.905, .1, .034]].forEach(function (q) { x = Math.round(W * q[0]); pumpkin(x, near(x) + Math.round(u * q[1] * .32) + 3, Math.max(4, Math.round(u * q[2]))); });
      var bats = []; for (i = 0; i < 9; i++) bats.push([r(), r(), .6 + r() * .8, r() * 7, i < 4]);
      var wide = [["k       k", "kk k k kk", "kkkkkkkkk", " kkkkkkk ", "   kkk   "], ["   k k   ", "   kkk   ", " kkkkkkk ", "kkkkkkkkk", "k   k   k"]], small = [["k   k", " kkk ", "  k  "], [" k k ", "kkkkk", "k   k"]];
      return function (t) {
        twinkle(st, t);
        bats.forEach(function (q, i) {
          var x = (q[0] * (W + 40) + t * 9 * q[2]) % (W + 40) - 20, y = base * (.1 + .5 * q[1]) + Math.sin(t * 1.3 * q[2] + q[3]) * u * .04;
          sprite(g, (q[4] ? wide : small)[Math.floor(t * 7 * q[2] + i) % 2], { k: "#0b0510" }, x, y);
        });
        lit.forEach(function (p, i) {
          var f = Math.sin(t * 2.3 + i * 1.7) + Math.sin(t * 6.1 + i * 3); if (i === 4 && Math.sin(t * .4) > .8) return; // someone walks past
          box(g, f > 1.2 ? "#ffcf6b" : f < -1.3 ? "#d9832b" : "#f6ab3e", p[0], p[1], p[2], p[3]); box(g, "#1a0d20", p[0] + (p[2] >> 1), p[1], 1, p[3]); box(g, "#1a0d20", p[0], p[1] + (p[3] >> 1), p[2], 1);
        });
        pumpkins.forEach(function (p, i) {
          var x = p[0], y = p[1], s = p[2], f = Math.sin(t * 3 + i * 2) + Math.sin(t * 7.7 + i), c = f > .8 ? "#fff0a0" : f < -.9 ? "#ffb73a" : "#ffd95a", e = Math.max(1, Math.round(s * .3));
          for (var k = 0; k <= e; k++) { box(g, c, x - s * .55 - k / 2, y - s * .35 + k, 1 + k, 1); box(g, c, x + s * .45 - k / 2, y - s * .35 + k, 1 + k, 1); }
          var m = Math.round(s * .62), h = Math.max(1, Math.round(s * .22)); for (k = -m; k <= m; k++) if ((k + 40) % 4 !== 0 || h < 2) box(g, c, x + k, y + s * .28 - Math.round(Math.pow(k / m, 2) * h), 1, h + (Math.abs(k) % 4 === 2 ? 1 : 0));
          g.globalAlpha = .1 + .03 * f; disc(g, "#ffb347", x, y, Math.round(s * 1.7)); g.globalAlpha = 1;
        });
        // a ghost that comes and goes
        var a = Math.max(0, Math.sin(t * .35)) * .8, gx = W * .4 + Math.sin(t * .23) * u * .16, gy = base + u * .02 + Math.sin(t * 1.4) * 3;
        g.globalAlpha = a; sprite(g, ["  wwww  ", " wwwwww ", "wwkwwkww", "wwkwwkww", "wwwwwwww", "wwwkkwww", "wwwwwwww", "wwwwwwww", "wwwwwwww", Math.floor(t * 3) % 2 ? "ww ww ww" : "w ww ww "], { w: "#e8e2f4", k: "#2a1a36" }, gx, gy);
        // fog over the ground
        for (var i = 0; i < 9; i++) { g.globalAlpha = .06; var w = u * (.5 + .1 * (i % 4)); box(g, "#c7a9d8", (i * 71 + t * (3 + i % 3)) % (W + w) - w, base + u * (.07 + .018 * i), w, 2 + i % 3); }
        g.globalAlpha = 1;
      };
    }
  };

  return function (t) {
    // twenty steps a second are enough for pixels this large, and cost less battery
    var step = Math.floor(t * 20), side = Math.min(innerWidth, innerHeight), px = forIcon ? side / 150 : Math.max(2, Math.round(side / 210));
    var w = Math.ceil(innerWidth / px), h = Math.ceil(innerHeight / px);
    if (w !== W || h !== H) { canvas.width = W = w; canvas.height = H = h; u = Math.min(H, W * 1.1); back.width = W; back.height = H; b = back.getContext("2d"); r = rng(77); r(); move = SCENES[name](); last = -1; }
    if (step === last) return;
    last = step;
    g.drawImage(back, 0, 0);
    move(step / 20);
  };
}
