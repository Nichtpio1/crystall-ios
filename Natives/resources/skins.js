// The skin of the account in 3D: turn it, try saved ones on, wear one. Everything online goes through the app (CrystallSkins.m).
(function () {
"use strict";
var $ = function (id) { return document.getElementById(id); };
var TEXT = {
  en: { skins: "My skins", capes: "Capes", wide: "Classic", slim: "Slim", wear: "Wear", worn: "You wear this", wearing: "Changing…", remove: "Delete", sure: "Really delete?", now: "Now", picture: "From a picture", player: "From a player", find: "Get", name: "Player's name",
    turn: "Drag to turn", none: "No cape", loading: "Asking Mojang for your skin", bad: "That is not a skin. A skin is a PNG with 64 × 64 pixels.", noPlayer: "There is no player with that name.",
    done: "Done. Others see it when you join the next time.", capeDone: "Cape changed.", signIn: "Sign in with your Microsoft account to wear skins.", failed: "That did not work: {e}", often: "Mojang wants you to wait a moment before the next change.", saved: "Saved" },
  ar: { skins: "مظاهري", capes: "العباءات", wide: "كلاسيكي", slim: "نحيف", wear: "ارتداء", worn: "ترتدي هذا", wearing: "جارٍ التغيير…", remove: "حذف", sure: "حذف فعلًا؟", now: "الآن", picture: "من صورة", player: "من لاعب", find: "جلب", name: "اسم اللاعب",
    turn: "اسحب للتدوير", none: "بدون عباءة", loading: "جارٍ سؤال Mojang عن مظهرك", bad: "هذا ليس مظهرًا. المظهر صورة PNG بحجم 64 × 64 بكسل.", noPlayer: "لا يوجد لاعب بهذا الاسم.",
    done: "تم. يراه الآخرون عندما تنضم في المرة القادمة.", capeDone: "تم تغيير العباءة.", signIn: "سجّل الدخول بحساب Microsoft لارتداء المظاهر.", failed: "لم ينجح ذلك: {e}", often: "تطلب Mojang الانتظار لحظة قبل التغيير التالي.", saved: "محفوظ" },
  de: { skins: "Meine Skins", capes: "Umhänge", wide: "Klassisch", slim: "Schmal", wear: "Anziehen", worn: "Den trägst du", wearing: "Wird geändert…", remove: "Löschen", sure: "Wirklich löschen?", now: "Jetzt", picture: "Aus einem Bild", player: "Von einem Spieler", find: "Holen", name: "Name des Spielers",
    turn: "Ziehen zum Drehen", none: "Kein Umhang", loading: "Frage Mojang nach deinem Skin", bad: "Das ist kein Skin. Ein Skin ist ein PNG mit 64 × 64 Pixeln.", noPlayer: "Einen Spieler mit diesem Namen gibt es nicht.",
    done: "Fertig. Andere sehen ihn, wenn du das nächste Mal beitrittst.", capeDone: "Umhang geändert.", signIn: "Melde dich mit deinem Microsoft-Konto an, um Skins zu tragen.", failed: "Das hat nicht geklappt: {e}", often: "Mojang möchte, dass du kurz wartest, bevor du wieder wechselst.", saved: "Gesichert" }
};
var T = TEXT.en, state = { saved: [], capes: [], canWear: false }, worn = null, chosen = null, busy = false, cape = null;

function app(action, more) {
  var m = { action: action };
  for (var k in more || {}) m[k] = more[k];
  try { return window.webkit.messageHandlers.crystall.postMessage(m); } catch (e) { return Promise.reject(e); }
}
function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }
function say(text, bad) { $("say").textContent = text || ""; $("say").className = bad ? "bad" : ""; }
function why(e) { e = String(e && e.message || e); return e === "429" ? T.often : e === "account" ? T.signIn : T.failed.replace("{e}", e); }

/* ---------- pictures ---------- */
function load(src) { return new Promise(function (ok, no) { var i = new Image(); i.onload = function () { ok(i); }; i.onerror = function () { no(new Error("picture")); }; i.src = src; }); }
function sheet(w, h) { var c = document.createElement("canvas"); c.width = w; c.height = h; var g = c.getContext("2d", { willReadFrequently: true }); g.imageSmoothingEnabled = false; return { c: c, g: g }; }
// Any skin as 64 x 64. The old half-height ones have one arm and one leg, the other side is their mirror picture.
function normal(img) {
  var w = img.width, h = img.height, s = sheet(64, 64), g = s.g;
  if (w < 64 || w % 64 || (h !== w && h !== w / 2)) return null;
  g.drawImage(img, 0, 0, w, h, 0, 0, 64, h === w ? 64 : 32);
  if (h !== w) {
    var flip = function (x, y, w, h, tx, ty) { g.save(); g.translate(tx + w, ty); g.scale(-1, 1); g.drawImage(s.c, x, y, w, h, 0, 0, w, h); g.restore(); };
    [[0, 16, 16, 48], [40, 16, 32, 48]].forEach(function (p) {
      var x = p[0], y = p[1], a = p[2], b = p[3];
      flip(x + 4, y, 4, 4, a + 4, b); flip(x + 8, y, 4, 4, a + 8, b);
      flip(x + 8, y + 4, 4, 12, a, b + 4); flip(x + 4, y + 4, 4, 12, a + 4, b + 4); flip(x, y + 4, 4, 12, a + 8, b + 4); flip(x + 12, y + 4, 4, 12, a + 12, b + 4);
    });
    // A hat without a single see-through pixel was not meant to be one
    var hat = g.getImageData(32, 0, 32, 16).data, solid = true;
    for (var i = 3; i < hat.length; i += 4) if (hat[i] < 255) { solid = false; break; }
    if (solid) g.clearRect(32, 0, 32, 16);
  }
  // The game draws the body itself without holes
  [[0, 0, 32, 16], [0, 16, 64, 16], [16, 48, 32, 16]].forEach(function (r) {
    var d = g.getImageData(r[0], r[1], r[2], r[3]), any = false;
    for (var i = 3; i < d.data.length; i += 4) if (d.data[i] > 0 && d.data[i] < 255) { d.data[i] = 255; any = true; }
    if (any) g.putImageData(d, r[0], r[1]);
  });
  return s.c;
}
// Slim arms leave the last two columns of the arm empty
function looksSlim(c) { var d = c.getContext("2d").getImageData(54, 20, 2, 12).data; for (var i = 3; i < d.length; i += 4) if (d[i]) return false; return true; }
function make(data, slim, more) {
  return load(data).then(function (img) {
    var c = normal(img);
    if (!c) throw new Error("size");
    var s = { data: c.toDataURL("image/png"), sheet: c, slim: slim == null ? looksSlim(c) : !!slim };
    for (var k in more || {}) s[k] = more[k];
    return s;
  });
}
function front(s) {
  var o = sheet(18, 34), g = o.g, a = s.slim ? 3 : 4, put = function (x, y, w, h, tx, ty) { g.drawImage(s.sheet, x, y, w, h, tx, ty, w, h); };
  put(8, 8, 8, 8, 5, 1); put(20, 20, 8, 12, 5, 9); put(44, 20, a, 12, 5 - a, 9); put(36, 52, a, 12, 13, 9); put(4, 20, 4, 12, 5, 21); put(20, 52, 4, 12, 9, 21);
  put(40, 8, 8, 8, 5, 1); put(20, 36, 8, 12, 5, 9); put(44, 36, a, 12, 5 - a, 9); put(52, 52, a, 12, 13, 9); put(4, 36, 4, 12, 5, 21); put(4, 52, 4, 12, 9, 21);
  return o.c;
}

/* ---------- the figure ---------- */
var gl = null, prog, places = {}, skinTex, capeTex, parts = {}, yaw = 0.5, pitch = 0.08, spin = 0, held = null;
function shader(kind, src) { var s = gl.createShader(kind); gl.shaderSource(s, src); gl.compileShader(s); return s; }
function setup() {
  prog = gl.createProgram();
  gl.attachShader(prog, shader(gl.VERTEX_SHADER, "attribute vec3 p;attribute vec2 t;attribute vec3 n;uniform mat4 m;uniform mat4 r;varying vec2 u;varying float l;void main(){gl_Position=m*r*vec4(p,1.);vec3 k=normalize((r*vec4(n,0.)).xyz);l=.74+.24*max(k.y,0.)+.2*max(k.z,0.)+.1*max(-k.x,0.)-.1*max(-k.y,0.);u=t;}"));
  gl.attachShader(prog, shader(gl.FRAGMENT_SHADER, "precision mediump float;varying vec2 u;varying float l;uniform sampler2D s;void main(){vec4 c=texture2D(s,u);if(c.a<.1)discard;gl_FragColor=vec4(c.rgb*min(l,1.08),1.);}"));
  gl.linkProgram(prog); gl.useProgram(prog);
  ["p", "t", "n"].forEach(function (a) { places[a] = gl.getAttribLocation(prog, a); gl.enableVertexAttribArray(places[a]); });
  ["m", "r"].forEach(function (a) { places["_" + a] = gl.getUniformLocation(prog, a); });
  gl.enable(gl.DEPTH_TEST);
}
function texture(old, c) {
  if (old) gl.deleteTexture(old);
  var t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, c);
  [[gl.TEXTURE_MIN_FILTER, gl.NEAREST], [gl.TEXTURE_MAG_FILTER, gl.NEAREST], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]].forEach(function (p) { gl.texParameteri(gl.TEXTURE_2D, p[0], p[1]); });
  return t;
}
// A box around the origin with Minecraft's way of folding its six sides out of the picture
function box(x, y, z, w, h, d, u, v, grow, tw, th) {
  var a = x - grow, b = y - grow, c = z - grow, A = x + w + grow, B = y + h + grow, C = z + d + grow, out = [];
  var side = function (p, uv, n) {
    var u0 = uv[0] / tw, v0 = uv[1] / th, u1 = (uv[0] + uv[2]) / tw, v1 = (uv[1] + uv[3]) / th, t = [[u0, v0], [u1, v0], [u1, v1], [u0, v1]];
    [0, 1, 2, 0, 2, 3].forEach(function (i) { out.push(p[i][0], p[i][1], p[i][2], t[i][0], t[i][1], n[0], n[1], n[2]); });
  };
  side([[a, B, C], [A, B, C], [A, b, C], [a, b, C]], [u + d, v + d, w, h], [0, 0, 1]);
  side([[A, B, c], [a, B, c], [a, b, c], [A, b, c]], [u + 2 * d + w, v + d, w, h], [0, 0, -1]);
  side([[a, B, c], [a, B, C], [a, b, C], [a, b, c]], [u, v + d, d, h], [-1, 0, 0]);
  side([[A, B, C], [A, B, c], [A, b, c], [A, b, C]], [u + d + w, v + d, d, h], [1, 0, 0]);
  side([[a, B, c], [A, B, c], [A, B, C], [a, B, C]], [u + d, v, w, d], [0, 1, 0]);
  side([[a, b, c], [A, b, c], [A, b, C], [a, b, C]], [u + d + w, v, w, d], [0, -1, 0]);
  return out;
}
function mesh(data) { var b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(data), gl.STATIC_DRAW); return { b: b, n: data.length / 8 }; }
function build(slim) {
  for (var k in parts) gl.deleteBuffer(parts[k].mesh.b);
  var a = slim ? 3 : 4, two = function (x, y, z, w, h, d, u, v, u2, v2, grow) { return mesh(box(x, y, z, w, h, d, u, v, 0, 64, 64).concat(box(x, y, z, w, h, d, u2, v2, grow, 64, 64))); };
  parts = {
    head: { at: [0, 8, 0], mesh: two(-4, 0, -4, 8, 8, 8, 0, 0, 32, 0, 0.5) },
    body: { at: [0, 8, 0], mesh: two(-4, -12, -2, 8, 12, 4, 16, 16, 16, 32, 0.25) },
    right: { at: [-4, 6, 0], mesh: two(-a, -10, -2, a, 12, 4, 40, 16, 40, 32, 0.25) },
    left: { at: [4, 6, 0], mesh: two(0, -10, -2, a, 12, 4, 32, 48, 48, 48, 0.25) },
    rightLeg: { at: [-2, -4, 0], mesh: two(-2, -12, -2, 4, 12, 4, 0, 16, 0, 32, 0.25) },
    leftLeg: { at: [2, -4, 0], mesh: two(-2, -12, -2, 4, 12, 4, 16, 48, 0, 48, 0.25) },
    cape: { at: [0, 8, -2.2], turn: Math.PI, mesh: mesh(box(-5, -16, 0, 10, 16, 1, 0, 0, 0, 64, 32)) }
  };
}
function mul(a, b) { var o = new Float32Array(16); for (var c = 0; c < 4; c++) for (var r = 0; r < 4; r++) for (var i = 0; i < 4; i++) o[c * 4 + r] += a[i * 4 + r] * b[c * 4 + i]; return o; }
function move(x, y, z) { return new Float32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, x, y, z, 1]); }
function rx(a) { var c = Math.cos(a), s = Math.sin(a); return new Float32Array([1, 0, 0, 0, 0, c, s, 0, 0, -s, c, 0, 0, 0, 0, 1]); }
function ry(a) { var c = Math.cos(a), s = Math.sin(a); return new Float32Array([c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1]); }
function rz(a) { var c = Math.cos(a), s = Math.sin(a); return new Float32Array([c, s, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]); }
var still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
function draw(ms) {
  if (!gl || gl.isContextLost()) return;
  var c = $("view"), dpr = Math.min(window.devicePixelRatio || 1, 2.5), w = Math.round(c.clientWidth * dpr), h = Math.round(c.clientHeight * dpr);
  if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
  gl.viewport(0, 0, w, h); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
  if (!held) { yaw += spin; spin *= 0.94; }
  if (skinTex && w && h) {
    var t = still ? 0 : ms / 1000, tall = 42, far = tall / 2 / Math.tan(0.3) * Math.max(1, 24 / tall * h / w * 1.05), f = 1 / Math.tan(0.3), n = 5, z = 400;
    var view = new Float32Array([f * h / w, 0, 0, 0, 0, f, 0, 0, 0, 0, (z + n) / (n - z), -1, 0, 0, 2 * z * n / (n - z), 0]);
    view = mul(view, move(0, 0.5, -far));
    var all = mul(rx(pitch), ry(yaw)), breathe = Math.sin(t * 1.7) * 0.035;
    var turns = { head: [Math.sin(t * 0.7) * 0.03, 0], right: [Math.sin(t * 1.1) * 0.06, -0.05 - breathe * 0.6], left: [-Math.sin(t * 1.1) * 0.06, 0.05 + breathe * 0.6], cape: [0.12 + breathe, 0] };
    gl.uniformMatrix4fv(places._m, false, view);
    for (var k in parts) {
      if (k === "cape" && !capeTex) continue;
      var p = parts[k], a = turns[k] || [0, 0], m = mul(all, move(p.at[0], p.at[1], p.at[2]));
      if (k === "cape") m = mul(mul(m, rx(a[0])), ry(p.turn)); else m = mul(mul(m, rz(a[1])), rx(a[0]));
      gl.bindTexture(gl.TEXTURE_2D, k === "cape" ? capeTex : skinTex);
      gl.uniformMatrix4fv(places._r, false, m);
      gl.bindBuffer(gl.ARRAY_BUFFER, p.mesh.b);
      gl.vertexAttribPointer(places.p, 3, gl.FLOAT, false, 32, 0); gl.vertexAttribPointer(places.t, 2, gl.FLOAT, false, 32, 12); gl.vertexAttribPointer(places.n, 3, gl.FLOAT, false, 32, 20);
      gl.drawArrays(gl.TRIANGLES, 0, p.mesh.n);
    }
  }
  requestAnimationFrame(draw);
}
var stage = $("stage");
stage.addEventListener("pointerdown", function (e) { held = { x: e.clientX, y: e.clientY }; spin = 0; stage.setPointerCapture(e.pointerId); });
stage.addEventListener("pointermove", function (e) { if (!held) return; spin = (e.clientX - held.x) * 0.012; yaw += spin; pitch = Math.max(-0.7, Math.min(0.7, pitch + (e.clientY - held.y) * 0.008)); held = { x: e.clientX, y: e.clientY }; });
["pointerup", "pointercancel"].forEach(function (n) { stage.addEventListener(n, function () { held = null; }); });

/* ---------- the page ---------- */
function show(s) {
  chosen = s;
  if (gl && s) { skinTex = texture(skinTex, s.sheet); build(s.slim); }
  render();
}
function same(a, b) { return a && b && a.data === b.data && a.slim === b.slim; }
function render() {
  $("wide").classList.toggle("on", !!chosen && !chosen.slim); $("slim").classList.toggle("on", !!chosen && chosen.slim);
  $("wide").disabled = $("slim").disabled = !chosen;
  var on = same(chosen, worn);
  $("wear").textContent = busy ? T.wearing : on ? T.worn : T.wear;
  $("wear").disabled = busy || !chosen || on || !state.canWear;
  $("remove").hidden = !(chosen && chosen.id); $("remove").textContent = T.remove; $("remove").dataset.sure = "";
  var grid = $("skins"); grid.textContent = "";
  var add = function (icon, text, act) { var b = el("button", "tile add"); b.innerHTML = icon; b.appendChild(el("span", "", text)); b.onclick = act; grid.appendChild(b); };
  var list = state.saved.slice();
  if (worn && !list.some(function (s) { return same(s, worn); })) list.unshift(worn);
  list.forEach(function (s) {
    var b = el("button", "tile" + (s === chosen || same(s, chosen) ? " on" : "")); b.appendChild(front(s)); b.appendChild(el("span", "", same(s, worn) ? T.now : s.name || "\u00a0"));
    b.onclick = function () { say(""); show(s); }; grid.appendChild(b);
  });
  add('<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="5" width="20" height="18" rx="4"/><path d="M4.500 19l6-6 5 5 3-3 5 5"/><circle cx="18.500" cy="10.500" r="1.500"/></svg>', T.picture, function () { $("file").click(); });
  add('<svg viewBox="0 0 28 28" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="14" cy="10" r="5"/><path d="M5 24c1.200-5 5-7 9-7s7.800 2 9 7"/></svg>', T.player, function () { $("ask").hidden = !$("ask").hidden; if (!$("ask").hidden) $("name").focus(); });
  var capes = $("capes"); capes.textContent = ""; $("capeSec").hidden = !state.capes.length;
  if (state.capes.length) [{ id: "", name: T.none }].concat(state.capes).forEach(function (c) {
    var b = el("button", "tile" + ((cape ? cape.id : "") === c.id ? " on" : ""));
    if (c.sheet) { var o = sheet(10, 16), k = c.sheet.width / 64; o.g.drawImage(c.sheet, k, k, 10 * k, 16 * k, 0, 0, 10, 16); o.c.className = "cape"; b.appendChild(o.c); }
    b.appendChild(el("span", "", c.name)); b.disabled = busy; b.onclick = function () { wearCape(c); }; capes.appendChild(b);
  });
}
function setCape(c) { cape = c && c.id ? c : null; if (gl) { if (cape) capeTex = texture(capeTex, cape.sheet); else if (capeTex) { gl.deleteTexture(capeTex); capeTex = null; } } }
function keep(s) {
  // One that is there already is not saved twice
  var old = state.saved.filter(function (o) { return same(o, s); })[0];
  if (old) return Promise.resolve(old);
  return app("save", { data: s.data, slim: s.slim, name: s.name || "" }).then(function (r) { s.id = r.id; state.saved.unshift(s); return s; });
}
function wear() {
  busy = true; say(""); render();
  var s = chosen;
  app("wear", { data: s.data, slim: s.slim }).then(function () {
    // The one taken off stays at hand
    var before = worn; worn = s; say(T.done);
    return before && !same(before, s) ? keep(before) : null;
  }).catch(function (e) { say(why(e), true); }).then(function () { busy = false; render(); });
}
function wearCape(c) {
  if (busy || (cape ? cape.id : "") === c.id) return;
  busy = true; say(""); render();
  app("cape", { id: c.id }).then(function () { setCape(c); if (c.id) yaw = Math.PI + 0.5; say(T.capeDone); }).catch(function (e) { say(why(e), true); }).then(function () { busy = false; render(); });
}
$("wear").onclick = wear;
$("wide").onclick = $("slim").onclick = function () {
  if (!chosen) return;
  var slim = this === $("slim");
  if (chosen.slim !== slim) show({ data: chosen.data, sheet: chosen.sheet, slim: slim, name: chosen.name });
};
$("remove").onclick = function () {
  var b = $("remove"), s = chosen;
  if (!b.dataset.sure) { b.dataset.sure = "1"; b.textContent = T.sure; return; }
  app("remove", { id: s.id }).then(function () { state.saved = state.saved.filter(function (o) { return o !== s; }); show(worn || state.saved[0] || null); }).catch(function (e) { say(why(e), true); });
};
function take(data, slim, name) {
  return make(data, slim, { name: name }).then(keep).then(function (s) { say(T.saved); show(s); }, function (e) { say(/size|picture/.test(e.message) ? T.bad : why(e), true); });
}
$("file").onchange = function () {
  var f = this.files[0], r = new FileReader(); this.value = "";
  if (!f) return;
  r.onload = function () { take(r.result, null, f.name.replace(/\.[^.]*$/, "").slice(0, 40)); };
  r.readAsDataURL(f);
};
function find() {
  var name = $("name").value.trim();
  if (!/^\w{2,16}$/.test(name)) { say(T.noPlayer, true); return; }
  $("find").disabled = true; say("");
  app("player", { name: name }).then(function (p) { $("ask").hidden = true; $("name").value = ""; $("name").blur(); return take(p.data, p.slim, p.name); })
    .catch(function (e) { say(/nobody/.test(e && e.message || e) ? T.noPlayer : why(e), true); }).then(function () { $("find").disabled = false; });
}
$("find").onclick = find;
$("name").onkeydown = function (e) { if (e.key === "Enter") find(); };

app("state").then(function (r) {
  T = TEXT[(r.lang || "en").slice(0, 2)] || TEXT.en; document.documentElement.lang = r.lang || "en"; document.documentElement.dir = T === TEXT.ar ? "rtl" : "ltr";
  document.querySelectorAll("[data-t]").forEach(function (e) { e.textContent = T[e.dataset.t]; });
  $("wide").textContent = T.wide; $("slim").textContent = T.slim; $("find").textContent = T.find; $("name").placeholder = T.name;
  $("who").textContent = r.name || ""; $("who").appendChild(el("small", "", T.turn));
  state.canWear = r.canWear;
  if (!r.canWear) say(T.signIn); else say(T.loading);
  // Starting the 3D part may take a moment: the page is there first
  return new Promise(function (ok) { requestAnimationFrame(function () { setTimeout(function () { ok(r); }, 0); }); });
}).then(function (r) {
  gl = $("view").getContext("webgl", { antialias: true, alpha: true, premultipliedAlpha: true });
  if (gl) { setup(); requestAnimationFrame(draw); }
  return Promise.all(r.saved.map(function (s) { return make(s.data, s.slim, { id: s.id, name: s.name }).catch(function () { return null; }); }));
}).then(function (saved) {
  state.saved = saved.filter(Boolean);
  show(state.saved[0] || null);
  return state.canWear ? app("account") : null;
}).then(function (a) {
  if (!a) return;
  say("");
  return Promise.all([a.skin ? make(a.skin.data, a.skin.slim, {}) : null, Promise.all((a.capes || []).map(function (c) {
    return load(c.data).then(function (i) { var s = sheet(i.width, i.height); s.g.drawImage(i, 0, 0); return { id: c.id, name: c.name, active: c.active, sheet: s.c }; }).catch(function () { return null; });
  }))]).then(function (r) {
    worn = r[0]; state.capes = r[1].filter(Boolean);
    setCape(state.capes.filter(function (c) { return c.active; })[0]);
    if (worn) show(worn); else render();
  });
}).catch(function (e) { say(why(e), true); render(); });
})();
