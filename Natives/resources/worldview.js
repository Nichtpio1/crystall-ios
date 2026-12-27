/* Crystall World Viewer: fly through a world without starting the game.
   Draws with WebGL 2; worldview-worker.js reads the chunks. The app (or the preview server) answers api/... */
"use strict";
(function () {
var $ = function (id) { return document.getElementById(id); };
var TEXT = {
  en: { title: "World Viewer", choose: "Fly through your worlds without starting Minecraft.", none: "No worlds yet", noneHint: "Create a world in Minecraft and it shows up here.",
    loading: "Reading the game's blocks", opening: "Opening the world", failed: "This world can't be shown", noJar: "The blocks and textures of Minecraft are missing. Connect to the internet and sign in with your Microsoft account in Crystall, or start any Minecraft version from 1.13 on once.",
    fetching: "Loading Minecraft's textures, only this once (about 30 MB)", back: "Back", time: "Time of day", morning: "Morning", evening: "Evening", night: "Night", runs: "Let time run", bright: "Full bright",
    slice: "Slice the world", sliceHint: "Take everything above a height away.", height: "Up to height", caves: "Show caves", whole: "Whole world", places: "Fly to", player: "Where you left off", spawn: "World spawn",
    view: "View", detail: "Full detail", distance: "Distance", speed: "Flying speed", chunks: "chunks", building: "building", saved: "Photo saved", notSaved: "Photo not saved. Allow Photos for Crystall in Settings", overworld: "Overworld", nether: "Nether", end: "End", all: "All",
    hint: "Left: fly · Right: look around · Tap a block to see what it is", hintKeys: "WASD to fly, drag to look, Space and Shift for up and down, click a block", xray: "X-ray: only ores, chests and spawners", map: "Map", mapHint: "Tap a place to fly there", mapNone: "Nothing is saved there", playHere: "Play here", playWhat: "Makes a world of your own out of everything that was kept here, with you standing where you are now. Chests are empty and there are no creatures.", playMake: "Make the world", playBusy: "Making the world", playDone: "“{w}” is in {p}. Start it on Home and open Singleplayer.", playFail: "That did not work: {e}",
    servers: "Servers you visited", serversHint: "Play on a server, leave, and look at everything you saw there from above. Only what you were close enough to see is kept.", keep: "Keep the servers I visit", keeping: "Installing", kept: "On for {p}", keepFor: "Adds the free mod Bobby to {p}.", keepNo: "This works with Fabric from Minecraft 1.16 on. Choose such a profile on Home first; {p} has no Fabric.", keepFail: "That did not work: {e}", forget: "Delete", forgetSure: "Tap again to delete", yours: "Your worlds" },
  ar: { title: "عارض العوالم", choose: "حلّق في عوالمك دون بدء Minecraft.", none: "لا توجد عوالم بعد", noneHint: "أنشئ عالمًا في Minecraft وسيظهر هنا.",
    loading: "جارٍ قراءة مكعبات اللعبة", opening: "جارٍ فتح العالم", failed: "لا يمكن عرض هذا العالم", noJar: "مكعبات Minecraft ورسوماتها غير موجودة. اتصل بالإنترنت وسجّل الدخول بحساب Microsoft في Crystall، أو ابدأ أي إصدار من Minecraft ابتداءً من 1.13 مرة واحدة.",
    fetching: "جارٍ تحميل رسومات Minecraft، هذه المرة فقط (نحو 30 MB)", back: "رجوع", time: "وقت اليوم", morning: "الصباح", evening: "المساء", night: "الليل", runs: "ترك الوقت يمر", bright: "إضاءة كاملة",
    slice: "قص العالم", sliceHint: "إخفاء كل ما فوق ارتفاع معيّن.", height: "حتى الارتفاع", caves: "إظهار الكهوف", whole: "العالم كله", places: "الانتقال إلى", player: "حيث توقفت", spawn: "نقطة بداية العالم",
    view: "العرض", detail: "كل التفاصيل", distance: "المسافة", speed: "سرعة الطيران", chunks: "قطعة", building: "قيد البناء", saved: "تم حفظ الصورة", notSaved: "لم تُحفظ الصورة. اسمح لـ Crystall بالوصول إلى الصور في الإعدادات", overworld: "العالم العلوي", nether: "Nether", end: "النهاية", all: "الكل",
    hint: "اليسار: طيران · اليمين: النظر حولك · اضغط مكعبًا لمعرفة ما هو", hintKeys: "WASD للطيران، واسحب للنظر، وSpace وShift للأعلى والأسفل، وانقر مكعبًا", xray: "أشعة سينية: الخامات والصناديق والمولّدات فقط", map: "الخريطة", mapHint: "اضغط على مكان لتطير إليه", mapNone: "لا يوجد شيء محفوظ هناك", playHere: "العب هنا", playWhat: "ينشئ عالمًا خاصًا بك من كل ما حُفظ هنا، وتقف فيه حيث أنت الآن. الصناديق فارغة ولا توجد مخلوقات.", playMake: "أنشئ العالم", playBusy: "جارٍ إنشاء العالم", playDone: "«{w}» موجود في {p}. شغّله من الرئيسية وافتح اللعب الفردي.", playFail: "لم ينجح ذلك: {e}",
    servers: "الخوادم التي زرتها", serversHint: "العب على خادم ثم اخرج، وشاهد من الأعلى كل ما رأيته هناك. يُحفظ فقط ما كنت قريبًا بما يكفي لرؤيته.", keep: "الاحتفاظ بالخوادم التي أزورها", keeping: "جارٍ التثبيت", kept: "مفعّل لـ {p}", keepFor: "يضيف المود المجاني Bobby إلى {p}.", keepNo: "يعمل هذا مع Fabric ابتداءً من Minecraft 1.16. اختر ملفًا شخصيًا كهذا في الرئيسية أولًا؛ لا يوجد Fabric في {p}.", keepFail: "لم ينجح ذلك: {e}", forget: "حذف", forgetSure: "اضغط مرة أخرى للحذف", yours: "عوالمك" },
  de: { title: "Welt-Ansicht", choose: "Flieg durch deine Welten, ohne Minecraft zu starten.", none: "Noch keine Welten", noneHint: "Erstelle in Minecraft eine Welt, dann erscheint sie hier.",
    loading: "Lese die Blöcke des Spiels", opening: "Öffne die Welt", failed: "Diese Welt lässt sich nicht anzeigen", noJar: "Die Blöcke und Texturen von Minecraft fehlen. Verbinde dich mit dem Internet und melde dich in Crystall mit deinem Microsoft-Konto an, oder starte einmal eine Minecraft-Version ab 1.13.",
    fetching: "Lade die Texturen von Minecraft, nur dieses eine Mal (etwa 30 MB)", back: "Zurück", time: "Tageszeit", morning: "Morgen", evening: "Abend", night: "Nacht", runs: "Zeit laufen", bright: "Ganz hell",
    slice: "Welt aufschneiden", sliceHint: "Nimmt alles über einer Höhe weg.", height: "Bis Höhe", caves: "Höhlen zeigen", whole: "Ganze Welt", places: "Flieg zu", player: "Wo du aufgehört hast", spawn: "Weltspawn",
    view: "Ansicht", detail: "Volle Details", distance: "Sichtweite", speed: "Fluggeschwindigkeit", chunks: "Chunks", building: "baue", saved: "Foto gesichert", notSaved: "Foto nicht gesichert. Erlaube Crystall in den Einstellungen Fotos", overworld: "Oberwelt", nether: "Nether", end: "Ende", all: "Alles",
    hint: "Links: fliegen · Rechts: umsehen · Tippe auf einen Block, um zu sehen, was es ist", hintKeys: "WASD zum Fliegen, ziehen zum Umsehen, Leertaste und Shift für hoch und runter, Block anklicken", xray: "Röntgen: nur Erze, Truhen und Spawner", map: "Karte", mapHint: "Tippe auf eine Stelle, um hinzufliegen", mapNone: "Dort ist nichts gespeichert", playHere: "Hier spielen", playWhat: "Macht aus allem, was hier behalten wurde, eine eigene Welt, in der du genau hier stehst. Truhen sind leer und es gibt keine Kreaturen.", playMake: "Welt erstellen", playBusy: "Welt wird erstellt", playDone: "„{w}“ liegt in {p}. Starte es auf der Startseite und öffne Einzelspieler.", playFail: "Das hat nicht geklappt: {e}",
    servers: "Besuchte Server", serversHint: "Spiel auf einem Server, geh wieder runter und sieh dir alles, was du dort gesehen hast, von oben an. Behalten wird nur, was nah genug war.", keep: "Besuchte Server behalten", keeping: "Wird installiert", kept: "An für {p}", keepFor: "Fügt {p} den kostenlosen Mod Bobby hinzu.", keepNo: "Das geht mit Fabric ab Minecraft 1.16. Wähle zuerst auf der Startseite so ein Profil; {p} hat kein Fabric.", keepFail: "Das hat nicht geklappt: {e}", forget: "Löschen", forgetSure: "Zum Löschen nochmal tippen", yours: "Deine Welten" }
};
var T = TEXT.en;
function native(action, extra) {
  var m = { action: action };
  for (var k in extra || {}) m[k] = extra[k];
  try { window.webkit.messageHandlers.crystall.postMessage(m); return true; } catch (e) { return false; }
}
function api(path, q) {
  var s = [];
  for (var k in q || {}) s.push(k + "=" + encodeURIComponent(q[k]));
  return "api/" + path + (s.length ? "?" + s.join("&") : "");
}
function bytes(url) { return fetch(url).then(function (r) { if (!r.ok) throw new Error(url.split("?")[0] + " " + r.status); return r.arrayBuffer(); }); }
function json(url) { return fetch(url).then(function (r) { if (!r.ok) throw new Error(url.split("?")[0] + " " + r.status); return r.json(); }); }
function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }

/* ---------- maths ---------- */
function mulMat(a, b) {
  var o = new Float32Array(16);
  for (var c = 0; c < 4; c++) for (var r = 0; r < 4; r++) o[c * 4 + r] = a[r] * b[c * 4] + a[4 + r] * b[c * 4 + 1] + a[8 + r] * b[c * 4 + 2] + a[12 + r] * b[c * 4 + 3];
  return o;
}

/* ---------- shaders ---------- */
var LIGHTING = `
uniform vec3 uSkyLight, uBlockLight, uAmbient, uFog, uFogUp; uniform vec2 uFogRange; uniform vec3 uSun; uniform float uDay;
float curve(float l) { return l / (3.4 - 2.4 * l); }
vec3 lit(vec2 l) { return max(uAmbient, uSkyLight * curve(l.x)) + uBlockLight * curve(l.y) * (1.0 - 0.55 * uDay * curve(l.x)); }
vec3 fogged(vec3 c, vec3 rel) {
  float d = length(rel.xz), k = smoothstep(uFogRange.x, uFogRange.y, d);
  vec3 dir = normalize(rel);
  float glow = pow(max(dot(dir, uSun), 0.0), 6.0) * uFogUp.z;
  return mix(c, uFog + vec3(0.5, 0.22, 0.05) * glow, k);
}`;
var NEAR_VS = `#version 300 es
precision highp float; precision highp int; precision highp sampler2D;
layout(location = 0) in uvec4 aQ;
uniform mat4 uVP; uniform vec3 uOrigin; uniform vec3 uWave; uniform sampler2D uTpl; uniform float uAppear;
out vec3 vUV; out vec2 vLight; out vec3 vTint; out float vShade; out vec3 vRel; flat out int vFlags;
const int S[4] = int[4](1, 2, 0, 3);
const float SHADE[6] = float[6](0.52, 1.0, 0.8, 0.8, 0.64, 0.64);
const float AO[4] = float[4](0.42, 0.62, 0.81, 1.0);
void main() {
  int c = (S[gl_VertexID] + int((aQ.y >> 24) & 1u)) & 3, t = int(aQ.y & 0xffffu);
  ivec2 at = ivec2((t & 511) * 5, t >> 9);
  vec4 q = texelFetch(uTpl, at + ivec2(c, 0), 0), m = texelFetch(uTpl, at + ivec2(4, 0), 0);
  int flags = int(m.y), dir = flags & 7, g = int(m.z);
  vec2 uv = vec2(floor(q.w / 4096.0), mod(q.w, 4096.0)) / 2048.0;
  vec3 p = q.xyz;
  vec2 grown = vec2(float((aQ.x >> 17) & 15u), float((aQ.x >> 21) & 15u));
  if (grown != vec2(0.0)) {
    vec2 far = step(0.5, dir < 2 ? p.xz : dir < 4 ? p.xy : p.zy) * grown;
    if (dir < 2) p.xz += far; else if (dir < 4) p.xy += far; else p.zy += far;
    uv += vec2(float(g % 3 - 1), float(g / 3 % 3 - 1)) * far.x + vec2(float(g / 9 % 3 - 1), float(g / 27 - 1)) * far.y;
  }
  vec3 block = vec3(float(aQ.x & 15u), float((aQ.x >> 8) & 511u), float((aQ.x >> 4) & 15u));
  p += block;
  vec3 rel = p + uOrigin;
  if ((flags & 16) != 0) {
    vec3 w = p + uWave;
    float up = (flags & 8) != 0 || dir < 6 ? q.y : 1.0;
    rel.x += (sin(w.z * 0.9 + uWave.y * 0.0 + uAppear * 1.7 + w.x * 0.5) * 0.045) * up;
    rel.z += (cos(w.x * 0.8 + uAppear * 1.3 + w.y * 0.7) * 0.045) * up;
  }
  uint l = (aQ.z >> (8 * c)) & 255u;
  vLight = vec2(float(l >> 4), float(l & 15u)) / 15.0;
  if ((flags & 32) != 0) vLight.y = 1.0;
  vShade = ((flags & 8) != 0 ? 0.95 : SHADE[dir]) * AO[(aQ.y >> uint(16 + 2 * c)) & 3u];
  vTint = vec3(float((aQ.w >> 16) & 255u), float((aQ.w >> 8) & 255u), float(aQ.w & 255u)) / 255.0;
  vUV = vec3(uv, m.x); vRel = rel; vFlags = flags;
  gl_Position = uVP * vec4(rel, 1.0);
}`;
var PICK = `
vec4 pack(float z, int dir) { float v = floor(clamp(z, 0.0, 1.0) * 16777215.0); return vec4(floor(v / 65536.0), mod(floor(v / 256.0), 256.0), mod(v, 256.0), float(dir + 1)) / 255.0; }`;
function nearFS(kind) { return `#version 300 es
precision highp float; precision highp int; precision highp sampler2DArray;
in vec3 vUV; in vec2 vLight; in vec3 vTint; in float vShade; in vec3 vRel; flat in int vFlags;
uniform sampler2DArray uTex; uniform float uWater; uniform vec3 uCamPos; uniform float uTime; uniform int uPick; uniform float uLamp;
out vec4 color;` + LIGHTING + PICK + `
void main() {
  vec4 t = texture(uTex, vUV);
  ${kind === 1 ? "if (t.a < 0.5) discard;" : ""}
  if (uPick == 1) { color = pack(gl_FragCoord.z, vFlags & 7); return; }
  vec3 light = lit(vLight);
  if (uLamp > 0.0) { float far = max(1.0 - length(vRel) / 80.0, 0.0); light += vec3(1.0, 0.87, 0.7) * (uLamp * far * far); }
  if ((vFlags & 32) != 0) light = max(light, vec3(1.12));
  vec3 c = t.rgb * vTint * vShade * light;
  ${kind === 2 ? `
  float a = t.a;
  if (vUV.z == uWater) {
    vec3 w = vRel + uCamPos, v = normalize(vRel);
    vec3 n = vec3(0.0, 1.0, 0.0);
    if ((vFlags & 7) == 1) n = normalize(vec3(sin(w.x * 0.7 + uTime * 1.1) * 0.03 + sin(w.z * 1.7 + w.x * 0.9 - uTime * 1.6) * 0.025, 1.0, cos(w.z * 0.8 + uTime) * 0.03 + sin(w.x * 1.9 - w.z * 0.6 + uTime * 1.9) * 0.025));
    float f = pow(1.0 - abs(dot(n, v)), 4.0);
    vec3 r = reflect(v, n);
    vec3 skyc = mix(uFog, uFog * vec3(0.45, 0.62, 1.0), clamp(r.y * 1.6, 0.0, 1.0)) * curve(vLight.x);
    c = mix(c * 0.95, skyc, f * 0.75 * vLight.x);
    c += vec3(1.0, 0.86, 0.6) * pow(max(dot(r, uSun), 0.0), 220.0) * 1.6 * uDay * vLight.x;
    a = mix(0.7, 0.95, f);
  }
  color = vec4(fogged(c, vRel), a);` : "color = vec4(fogged(c, vRel), 1.0);"}
}`; }
var FAR_VS = `#version 300 es
precision highp float; precision highp int;
layout(location = 0) in uvec4 aQ;
uniform mat4 uVP; uniform vec3 uOrigin; uniform ivec2 uTile; uniform sampler2D uCover;
out vec3 vColor; out vec3 vRel; flat out int vDir; out vec3 vPos;
const int S[4] = int[4](1, 2, 0, 3);
const float SHADE[6] = float[6](0.52, 1.0, 0.8, 0.8, 0.64, 0.64);
void main() {
  int c = S[gl_VertexID], dir = int(aQ.y & 7u); float cell = (aQ.y & 8u) != 0u ? 2.0 : 4.0;
  ivec2 chunk = ivec2(int(aQ.z & 15u), int((aQ.z >> 4) & 15u));
  vec2 s = vec2(float((aQ.x >> 17) & 15u), float((aQ.x >> 21) & 15u)) + 1.0;
  // the corners of each side in the same order as in the worker: which end of its two directions
  vec2 e = dir == 1 ? vec2(float(c > 1), float(c == 1 || c == 2)) : dir == 2 || dir == 5 ? vec2(float(c < 2), float(c == 0 || c == 3)) : vec2(float(c > 1), float(c == 0 || c == 3));
  vec3 p = vec3(float(aQ.x & 15u), float((aQ.x >> 8) & 511u) + float(aQ.z >> 8) - 2048.0, float((aQ.x >> 4) & 15u));
  if (dir == 1) { p.xz += e * s; p.y += 1.0; }
  else if (dir < 4) { p.xy += e * s; if (dir == 3) p.z += cell; }
  else { p.zy += e * s; if (dir == 5) p.x += cell; }
  p.xz += vec2(chunk * 16);
  vRel = p + uOrigin; vPos = p; vDir = dir;
  vColor = vec3(float((aQ.w >> 16) & 255u), float((aQ.w >> 8) & 255u), float(aQ.w & 255u)) / 255.0 * SHADE[dir] * (0.7 + 0.1 * float((aQ.y >> 16) & 3u));
  gl_Position = uVP * vec4(vRel, 1.0);
  // Drawn in full detail already: nothing here
  if (texelFetch(uCover, (uTile * 8 + chunk) & 255, 0).r > 0.5) gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
}`;
var FAR_FS = `#version 300 es
precision highp float; precision highp int;
in vec3 vColor; in vec3 vRel; flat in int vDir; in vec3 vPos;
uniform int uPick; out vec4 color;` + LIGHTING + PICK + `
void main() {
  if (uPick == 1) { color = pack(gl_FragCoord.z, vDir); return; }
  vec3 cell = floor(vPos + 0.001 - (vDir == 1 ? vec3(0, 0.5, 0) : vec3(0)));
  float n = fract(sin(dot(cell, vec3(12.99, 78.23, 37.72))) * 43758.5);
  float near = 1.0 - smoothstep(150.0, 420.0, length(vRel));
  color = vec4(fogged(vColor * (1.0 + (n - 0.5) * 0.16 * near) * lit(vec2(1.0, 0.0)), vRel), 1.0);
}`;
var SKY_VS = `#version 300 es
precision highp float; uniform mat4 uInv; out vec3 vDir;
void main() { vec2 p = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1)) * 4.0 - 1.0; vec4 a = uInv * vec4(p, 1.0, 1.0); vDir = a.xyz / a.w; gl_Position = vec4(p, 1.0, 1.0); }`;
var SKY_FS = `#version 300 es
precision highp float; in vec3 vDir; out vec4 color;
uniform vec3 uFog, uZenith, uFogUp, uSun; uniform float uStars, uKind, uTime;
float hash(vec3 p) { p = fract(p * vec3(443.897, 441.423, 437.195)); p += dot(p, p.yzx + 19.19); return fract((p.x + p.y) * p.z); }
void main() {
  vec3 d = normalize(vDir);
  float h = max(d.y, 0.0);
  vec3 c = mix(uFog, uZenith, 1.0 - pow(1.0 - h, 3.2));
  if (d.y < 0.0) c = mix(uFog, uFog * 0.62, smoothstep(0.0, -0.6, d.y));
  float s = dot(d, uSun);
  if (uKind < 0.5) {
    c += vec3(0.5, 0.22, 0.05) * pow(max(s, 0.0), 6.0) * uFogUp.z * (1.0 - h * 0.5);
    // Square sun and moon, turning with the sky as in the game
    vec3 side = vec3(0.0, 0.0, 1.0), up = cross(uSun, side);
    vec2 q = vec2(dot(d, side), dot(d, up)) / abs(s);
    float b = max(abs(q.x), abs(q.y)); if (d.y < -0.02) b = 9.0; // not up through the void
    if (s > 0.0) { c = mix(c, vec3(1.0, 0.97, 0.82), 1.0 - smoothstep(0.069, 0.071, b)); c += vec3(1.0, 0.75, 0.4) * 0.35 * exp(-max(b - 0.06, 0.0) * 14.0); }
    else {
      vec2 m = floor((q / 0.05 + 1.0) * 4.0);
      float crater = hash(vec3(m, 3.0)) * 0.22;
      c = mix(c, vec3(0.86, 0.89, 0.97) - crater, (1.0 - smoothstep(0.049, 0.051, b)) * max(uStars, 0.35));
      c += vec3(0.35, 0.42, 0.6) * 0.22 * exp(-max(b - 0.04, 0.0) * 16.0) * uStars;
    }
    if (uStars > 0.01 && d.y > -0.1) {
      float an = atan(uSun.y, uSun.x); mat2 r = mat2(cos(an), -sin(an), sin(an), cos(an)); vec3 sd = vec3(r * d.xy, d.z);
      // Little squares on the six sides of a cube around the sky
      vec3 as = abs(sd); float side = as.x > as.y && as.x > as.z ? 0.0 : as.y > as.z ? 1.0 : 2.0;
      vec2 st = (side < 0.5 ? sd.yz / as.x : side < 1.5 ? sd.xz / as.y : sd.xy / as.z) * 46.0;
      vec3 cell = vec3(floor(st), side * 7.0 + (side < 0.5 ? sign(sd.x) : side < 1.5 ? sign(sd.y) : sign(sd.z)) + 60.0);
      float n = hash(cell), size = 0.05 + 0.07 * hash(cell + 31.0); vec2 at = vec2(hash(cell + 11.0), hash(cell + 23.0)) * 0.7 + 0.15, q2 = abs(fract(st) - at);
      if (n > 0.86 && max(q2.x, q2.y) < size) c += vec3(0.85, 0.9, 1.0) * uStars * (0.4 + 0.6 * fract(n * 791.0)) * (0.75 + 0.25 * sin(uTime * 1.7 + n * 900.0));
    }
  } else if (uKind > 1.5) c += vec3(0.16, 0.1, 0.22) * (hash(floor(d * 70.0)) - 0.35) * 0.35;
  color = vec4(c, 1.0);
}`;
var CLOUD_VS = `#version 300 es
precision highp float; uniform mat4 uVP; uniform float uY, uSize; out vec3 vRel;
void main() { vec2 p = (vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1)) * 2.0 - 1.0) * uSize; vRel = vec3(p.x, uY, p.y); gl_Position = uVP * vec4(vRel, 1.0); }`;
var CLOUD_FS = `#version 300 es
precision highp float; in vec3 vRel; out vec4 color; uniform sampler2D uTex; uniform vec2 uOff; uniform vec3 uFog, uTint; uniform float uSize, uFade;
void main() {
  float a = texture(uTex, (vRel.xz + uOff) / (12.0 * 256.0)).a;
  if (a < 0.5) discard;
  float d = length(vRel.xz) / uSize;
  color = vec4(mix(uTint, uFog, d * 0.6), 0.72 * uFade * (1.0 - smoothstep(0.45, 1.0, d)));
}`;
var BEAM_VS = `#version 300 es
precision highp float; uniform mat4 uVP; uniform vec3 uAt; uniform float uW, uH; out vec2 vP;
void main() { int i = gl_VertexID; vec2 q = vec2(float(i & 1), float((i >> 1) & 1)); vP = q; vec2 s = normalize(vec2(uAt.z, -uAt.x)) * (q.x - 0.5) * uW; gl_Position = uVP * vec4(uAt + vec3(s.x, q.y * uH, s.y), 1.0); }`;
var BEAM_FS = `#version 300 es
precision highp float; in vec2 vP; out vec4 color; uniform vec3 uColor;
void main() { float x = abs(vP.x - 0.5) * 2.0; color = vec4(uColor, (exp(-x * x * 7.0) * 0.55 + step(x, 0.16) * 0.35) * (1.0 - vP.y)); }`;
var BOX_VS = `#version 300 es
precision highp float; uniform mat4 uVP; uniform vec3 uAt;
const int E[24] = int[24](0,1,1,3,3,2,2,0,4,5,5,7,7,6,6,4,0,4,1,5,2,6,3,7);
void main() { int i = E[gl_VertexID]; vec3 p = vec3(float(i & 1), float((i >> 1) & 1), float(i >> 2)); gl_Position = uVP * vec4(uAt + (p - 0.5) * 1.008 + 0.5, 1.0); gl_Position.z -= 0.0002 * gl_Position.w; }`;
var BOX_FS = `#version 300 es
precision mediump float; out vec4 color; void main() { color = vec4(1.0, 1.0, 1.0, 0.9); }`;

/* ---------- WebGL ---------- */
var canvas = $("view");
var gl = canvas.getContext("webgl2", { antialias: false, alpha: false, powerPreference: "high-performance", preserveDrawingBuffer: false });
var P = {}, tplTex, blockTex, coverTex, cloudTex, pickFB, emptyVAO;
var TPL_W = 2560, TPL_H = 128, cover = new Uint8Array(65536), coverDirty = true;
function program(vs, fs) {
  var p = gl.createProgram();
  [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]].forEach(function (s) {
    var o = gl.createShader(s[0]); gl.shaderSource(o, s[1]); gl.compileShader(o);
    if (!gl.getShaderParameter(o, gl.COMPILE_STATUS) && !gl.isContextLost()) throw new Error(gl.getShaderInfoLog(o));
    gl.attachShader(p, o);
  });
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS) && !gl.isContextLost()) throw new Error(gl.getProgramInfoLog(p));
  var u = { p: p }, n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS);
  for (var i = 0; i < n; i++) { var a = gl.getActiveUniform(p, i); u[a.name] = gl.getUniformLocation(p, a.name); }
  return u;
}
function setupGL() {
  P.solid = program(NEAR_VS, nearFS(0)); P.cutout = program(NEAR_VS, nearFS(1)); P.clear = program(NEAR_VS, nearFS(2));
  P.far = program(FAR_VS, FAR_FS); P.sky = program(SKY_VS, SKY_FS); P.cloud = program(CLOUD_VS, CLOUD_FS);
  P.beam = program(BEAM_VS, BEAM_FS); P.box = program(BOX_VS, BOX_FS);
  emptyVAO = gl.createVertexArray();
  quadVAO = gl.createVertexArray(); gl.bindVertexArray(quadVAO); gl.enableVertexAttribArray(0); gl.vertexAttribDivisor(0, 1); gl.bindVertexArray(null);
  function plain(target, tex) { gl.bindTexture(target, tex); gl.texParameteri(target, gl.TEXTURE_MIN_FILTER, gl.NEAREST); gl.texParameteri(target, gl.TEXTURE_MAG_FILTER, gl.NEAREST); }
  tplTex = gl.createTexture(); plain(gl.TEXTURE_2D, tplTex); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA32F, TPL_W, TPL_H);
  coverTex = gl.createTexture(); plain(gl.TEXTURE_2D, coverTex); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.R8, 256, 256);
  var t = gl.createTexture(); plain(gl.TEXTURE_2D, t); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, 1, 1);
  var d = gl.createRenderbuffer(); gl.bindRenderbuffer(gl.RENDERBUFFER, d); gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, 1, 1);
  pickFB = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, pickFB);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, d);
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
}
function takeTemplates(first, data) {
  var n = data.length / 20, at = 0;
  gl.bindTexture(gl.TEXTURE_2D, tplTex);
  while (at < n) {
    var t = first + at, x = t & 511, m = Math.min(512 - x, n - at);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, x * 5, t >> 9, m * 5, 1, gl.RGBA, gl.FLOAT, data.subarray(at * 20, (at + m) * 20));
    at += m;
  }
}

/* ---------- the game's own files, out of its jar ---------- */
var assets = null, jarKey = "", waterLayer = -1, anims = [];
function readJar(w) {
  return json(api("jar", { w: w.id })).then(function (r) {
    if (r.size || !r.fetch) return r;
    cover_(w.name, T.fetching, true); progress(0.03);
    return json(api("jar", { w: w.id, get: 1 })).then(function (r) { cover_(w.name, T.loading, true); return r; });
  }).then(function (r) {
    if (!r.size) throw new Error("noJar");
    jarKey = r.key;
    var tail = Math.min(66000, r.size);
    return bytes(api("jar", { w: w.id, at: r.size - tail, n: tail })).then(function (b) {
      var v = new DataView(b), i = b.byteLength - 22;
      while (i >= 0 && v.getUint32(i, true) !== 0x06054b50) i--;
      if (i < 0) throw new Error("noJar");
      return bytes(api("jar", { w: w.id, at: v.getUint32(i + 16, true), n: v.getUint32(i + 12, true) }));
    });
  }).then(function (cd) {
    var v = new DataView(cd), u = new Uint8Array(cd), p = 0, dec = new TextDecoder(), want = [];
    while (p + 46 <= cd.byteLength && v.getUint32(p, true) === 0x02014b50) {
      var n = v.getUint16(p + 28, true), name = dec.decode(u.subarray(p + 46, p + 46 + n));
      if (/^assets\/minecraft\/(blockstates\/.*\.json|models\/block\/.*\.json|textures\/block\/.*\.(png|mcmeta)|textures\/colormap\/.*\.png|textures\/entity\/chest\/[a-z_]*\.png|textures\/environment\/clouds\.png)$|^data\/minecraft\/worldgen\/biome\/.*\.json$/.test(name)) {
        want.push({ name: name, m: v.getUint16(p + 10, true), c: v.getUint32(p + 20, true), n: v.getUint32(p + 24, true), at: v.getUint32(p + 42, true) });
      }
      p += 46 + n + v.getUint16(p + 30, true) + v.getUint16(p + 32, true);
    }
    // Neighbours in the jar are read together
    want.sort(function (a, b) { return a.at - b.at; });
    var runs = [], run = null;
    want.forEach(function (e) {
      var end = e.at + 30 + e.name.length + 256 + e.c;
      if (!run || e.at > run.end + 60000 || end - run.at > 6e6) runs.push(run = { at: e.at, end: end, files: [] });
      run.end = Math.max(run.end, end); run.files.push(e);
    });
    var out = {}, done = 0;
    return Promise.all(runs.map(function (r) {
      return bytes(api("jar", { w: w.id, at: r.at, n: r.end - r.at })).then(function (b) {
        var v = new DataView(b);
        r.files.forEach(function (e) {
          var p = e.at - r.at, s = p + 30 + v.getUint16(p + 26, true) + v.getUint16(p + 28, true);
          out[e.name] = { m: e.m, n: e.n, d: new Uint8Array(b, s, e.c) };
        });
        progress(0.05 + 0.25 * ++done / runs.length);
      });
    })).then(function () { return out; });
  });
}
// The jar's files are deflated: the workers unpack them
function unpackAll(files) {
  var names = Object.keys(files), out = {}, left = 0;
  return new Promise(function (ok, bad) {
    var share = workers.map(function () { return []; });
    names.forEach(function (n, i) { var f = files[n]; if (f.m === 0) out[n] = f.d; else share[i % workers.length].push({ name: n, d: f.d.slice() }); });
    workers.forEach(function (w, i) {
      left++;
      w.unzipped = function (list) { list.forEach(function (f) { out[f.name] = f.d; }); if (--left === 0) ok(out); };
      w.unzipFailed = bad;
      w.postMessage({ type: "unzip", files: share[i] });
    });
  });
}
function pixels(png) {
  return createImageBitmap(new Blob([png], { type: "image/png" }), { premultiplyAlpha: "none", colorSpaceConversion: "none" }).then(function (b) {
    var c = document.createElement("canvas"); c.width = b.width; c.height = b.height;
    var x = c.getContext("2d", { willReadFrequently: true }); x.drawImage(b, 0, 0);
    var d = x.getImageData(0, 0, b.width, b.height); if (b.close) b.close();
    return d;
  });
}
function crop(img, sx, sy, w, h, flipY) { // any part of a picture, as 16x16
  var o = new Uint8Array(1024);
  for (var y = 0; y < 16; y++) for (var x = 0; x < 16; x++) {
    var px = sx + Math.floor((x + 0.5) * w / 16), py = sy + Math.floor((flipY ? 15.5 - y : y + 0.5) * h / 16), i = (py * img.width + px) * 4, j = (y * 16 + x) * 4;
    o[j] = img.data[i]; o[j + 1] = img.data[i + 1]; o[j + 2] = img.data[i + 2]; o[j + 3] = img.data[i + 3];
  }
  return o;
}
// 16, 8, 4, 2, 1: colours of see-through pixels don't bleed in, and leaves stay as dense as they are
function mips(px, cls) {
  var out = [px], size = 16, i, cover0 = 0;
  for (i = 3; i < 1024; i += 4) if (px[i] >= 128) cover0++;
  cover0 /= 256;
  while (size > 1) {
    var s = size >> 1, src = out[out.length - 1], dst = new Uint8Array(s * s * 4);
    for (var y = 0; y < s; y++) for (var x = 0; x < s; x++) {
      var r = 0, g = 0, b = 0, a = 0;
      for (var k = 0; k < 4; k++) {
        var p = ((y * 2 + (k >> 1)) * size + x * 2 + (k & 1)) * 4, w = src[p + 3] + 0.01;
        r += src[p] * w; g += src[p + 1] * w; b += src[p + 2] * w; a += w;
      }
      p = (y * s + x) * 4;
      dst[p] = r / a; dst[p + 1] = g / a; dst[p + 2] = b / a; dst[p + 3] = a / 4;
    }
    if (cls === 1) {
      var as = []; for (i = 3; i < dst.length; i += 4) as.push(dst[i]);
      as.sort(function (m, n) { return n - m; });
      var want = Math.max(1, Math.round(cover0 * as.length)), cut = as[want - 1] || 1;
      for (i = 3; i < dst.length; i += 4) dst[i] = dst[i] >= cut && dst[i] > 0 ? 255 : 0;
    }
    out.push(dst); size = s;
  }
  return out;
}
var CLEAR = /(stained_glass|^block\/ice$|frosted_ice|slime_block|honey_block|nether_portal|tinted_glass|water_still|water_flow)/;
var MOVES = /block\/(water_still|water_flow|lava_still|lava_flow|nether_portal|fire_0|fire_1|soul_fire_0|soul_fire_1|sea_lantern|magma|prismarine|campfire_fire|seagrass|kelp|kelp_plant|lantern|soul_lantern|crimson_stem|warped_stem|sculk|stonecutter_saw)$/;
function loadAssets(w) {
  return readJar(w).then(unpackAll).then(function (f) {
    progress(0.4);
    var dec = new TextDecoder(), A = { states: {}, models: {}, layers: {}, biomes: {}, cls: null, avg: null, grass: null, foliage: null, dry: null }, tex = [], meta = {}, chests = [], jobs = [];
    Object.keys(f).forEach(function (n) {
      var s = n.replace(/^(assets|data)\/minecraft\//, "");
      if (s.indexOf("blockstates/") === 0) A.states[s.slice(12, -5)] = dec.decode(f[n]);
      else if (s.indexOf("models/") === 0) A.models[s.slice(7, -5)] = dec.decode(f[n]);
      else if (s.indexOf("worldgen/biome/") === 0) A.biomes[s.slice(15, -5)] = dec.decode(f[n]);
      else if (/\.mcmeta$/.test(s)) meta[s.slice(9, -11)] = dec.decode(f[n]);
      else if (s.indexOf("textures/block/") === 0) tex.push(s.slice(9, -4));
      else if (s.indexOf("textures/entity/chest/") === 0) { if (!/_(left|right)$/.test(s.slice(0, -4))) chests.push(s.slice(22, -4)); }
      else if (s.indexOf("textures/colormap/") === 0) jobs.push(pixels(f[n]).then(function (d) { A[{ grass: "grass", foliage: "foliage", dry_foliage: "dry" }[s.slice(18, -4)]] = new Uint8Array(d.data.buffer); }));
      else if (/clouds/.test(s)) jobs.push(pixels(f[n]).then(function (d) {
        cloudTex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, cloudTex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, d.width, d.height, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(d.data.buffer));
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
      }));
    });
    var layers = [], miss = new Uint8Array(1024), i, count = 0;
    for (i = 0; i < 256; i++) { var on = ((i >> 3) ^ (i >> 7)) & 1; miss.set(on ? [248, 0, 248, 255] : [0, 0, 0, 255], i * 4); }
    layers.push({ name: "missing", px: miss });
    tex.sort().forEach(function (n) { var l = { name: n }; layers.push(l); jobs.push(pixels(f["assets/minecraft/textures/" + n + ".png"]).then(function (d) {
      var w = d.width, frames = Math.max(1, Math.floor(d.height / w));
      l.px = crop(d, 0, 0, w, Math.min(w, d.height));
      if (frames > 1 && MOVES.test(n)) {
        var m = {}; try { m = JSON.parse(meta[n] || "{}").animation || {}; } catch (e) { /* plain order */ }
        var order = (m.frames || Array.from({ length: frames }, function (_, k) { return k; })).map(function (x) { return typeof x === "object" ? x.index : x; });
        l.anim = { ms: Math.max(1, m.frametime || 1) * 50, order: order, img: d, w: w, n: frames };
      }
      if (++count % 100 === 0) progress(0.4 + 0.35 * count / tex.length);
    })); });
    chests.forEach(function (n) {
      var kind = n === "normal" ? "chest" : n === "trapped" ? "trapped_chest" : n === "ender" ? "ender_chest" : /^copper/.test(n) ? n.replace(/^copper_?(.*)$/, function (_, a) { return (a ? a + "_" : "") + "copper_chest"; }) : null;
      if (!kind) return;
      var made = [["front", 14], ["side", 28]].map(function (s) { var l = { name: "crystall/" + kind + "_" + s[0] }; layers.push(l); return l; }), top = { name: "crystall/" + kind + "_top" };
      layers.push(top);
      jobs.push(pixels(f["assets/minecraft/textures/entity/chest/" + n + ".png"]).then(function (d) {
        // The sheet has lid and box apart, upside down: put them together again
        [[made[0], 42], [made[1], 28]].forEach(function (m) {
          var o = new Uint8Array(1024);
          for (var y = 0; y < 16; y++) for (var x = 0; x < 16; x++) {
            var sx = m[1] + clamp(x - 1, 0, 13), v = clamp(y - 2, 0, 13), sy = v < 5 ? 18 - v : 42 - (v - 5) , p = (sy * d.width + sx) * 4, j = (y * 16 + x) * 4;
            o[j] = d.data[p]; o[j + 1] = d.data[p + 1]; o[j + 2] = d.data[p + 2]; o[j + 3] = 255;
          }
          m[0].px = o;
        });
        var t = new Uint8Array(1024);
        for (var y = 0; y < 16; y++) for (var x = 0; x < 16; x++) {
          var p = (clamp(y - 1, 0, 13) * d.width + 28 + clamp(x - 1, 0, 13)) * 4, j = (y * 16 + x) * 4;
          t[j] = d.data[p]; t[j + 1] = d.data[p + 1]; t[j + 2] = d.data[p + 2]; t[j + 3] = 255;
        }
        top.px = t;
      }));
    });
    return Promise.all(jobs).then(function () {
      var max = gl.getParameter(gl.MAX_ARRAY_TEXTURE_LAYERS);
      if (layers.length > max) layers.length = max;
      A.cls = new Uint8Array(layers.length); A.avg = new Uint32Array(layers.length);
      blockTex = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D_ARRAY, blockTex);
      gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 5, gl.RGBA8, 16, 16, layers.length);
      var all = [16, 8, 4, 2, 1].map(function (s) { return new Uint8Array(s * s * 4 * layers.length); });
      layers.forEach(function (l, i) {
        A.layers[l.name] = i;
        var r = 0, g = 0, b = 0, n = 0, holes = false, p;
        for (p = 0; p < 1024; p += 4) { if (l.px[p + 3] < 128) holes = true; if (l.px[p + 3] > 20) { r += l.px[p]; g += l.px[p + 1]; b += l.px[p + 2]; n++; } }
        n = n || 1;
        A.cls[i] = CLEAR.test(l.name) ? 2 : holes ? 1 : 0;
        A.avg[i] = Math.round(r / n) << 16 | Math.round(g / n) << 8 | Math.round(b / n);
        mips(l.px, A.cls[i]).forEach(function (m, k) { all[k].set(m, m.length * i); });
        if (l.anim) {
          l.anim.layer = i; l.anim.now = -1; l.anim.frames = [];
          for (var k = 0; k < l.anim.n; k++) l.anim.frames.push(mips(crop(l.anim.img, 0, k * l.anim.w, l.anim.w, l.anim.w), A.cls[i]));
          l.anim.img = null; anims.push(l.anim);
        }
      });
      all.forEach(function (d, k) { var s = 16 >> k; gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, k, 0, 0, 0, s, s, layers.length, gl.RGBA, gl.UNSIGNED_BYTE, d); });
      gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MIN_FILTER, gl.NEAREST_MIPMAP_LINEAR); gl.texParameteri(gl.TEXTURE_2D_ARRAY, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
      var an = gl.getExtension("EXT_texture_filter_anisotropic");
      if (an) gl.texParameterf(gl.TEXTURE_2D_ARRAY, an.TEXTURE_MAX_ANISOTROPY_EXT, 4);
      waterLayer = A.layers["block/water_still"];
      A.jar = jarKey; assets = A;
      progress(0.85);
      return Promise.all(workers.map(function (w, i) {
        return new Promise(function (ok) { w.onready = ok; w.postMessage({ type: "assets", assets: A, base: i * Math.floor(65536 / workers.length), room: Math.floor(65536 / workers.length) }); });
      }));
    });
  });
}
function animate(now) {
  if (!anims.length) return;
  var bound = false;
  anims.forEach(function (a) {
    var k = a.order[Math.floor(now / a.ms) % a.order.length];
    if (k === a.now || !a.frames[k]) return;
    a.now = k;
    if (!bound) { gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D_ARRAY, blockTex); bound = true; }
    a.frames[k].forEach(function (d, i) { gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, i, 0, 0, a.layer, 16 >> i, 16 >> i, 1, gl.RGBA, gl.UNSIGNED_BYTE, d); });
  });
}

/* ---------- workers ---------- */
var workers = [], asks = {}, askId = 0;
function startWorkers() {
  var n = clamp((navigator.hardwareConcurrency || 4) - 1, 2, 6);
  return fetch("worldview-worker.js").then(function (r) { return r.text(); }).then(function (code) {
    var url = URL.createObjectURL(new Blob([code], { type: "text/javascript" }));
    for (var i = 0; i < n; i++) {
      var w = new Worker(url); w.sent = new Set(); w.busy = 0; w.index = i;
      w.onmessage = onWorker; w.onerror = function (e) { fail(e.message || "worker"); };
      workers.push(w);
    }
  });
}
function onWorker(e) {
  var m = e.data, w = e.target;
  if (m.type === "ready") w.onready();
  else if (m.type === "unzipped") w.unzipped(m.files);
  else if (m.type === "mesh") { w.busy--; takeMesh(m); pump(); }
  else if (m.type === "far") { w.busy--; takeFar(m); if (w.busy < 2) pump(); }
  else if (m.type === "answer" || m.type === "nbt" || m.type === "map") { var f = asks[m.id]; delete asks[m.id]; if (f) f(m); }
  else if (m.type === "error") {
    console.error("worker", m.of, m.cx, m.cz, m.message);
    if (m.of === "mesh" || m.of === "far") { w.busy--; var c = (m.of === "mesh" ? near : farChunks).get(m.cx + "," + m.cz); if (c) { c.asked = 0; c.gen = m.gen; if (c.want === c.gen) built++; } }
    else if (m.of === "unzip") w.unzipFailed(new Error(m.message));
    else if (asks[m.id]) { asks[m.id](null); delete asks[m.id]; }
  }
}
function ask(w, msg, give) { return new Promise(function (ok) { msg.id = ++askId; asks[askId] = ok; w.postMessage(msg, give || []); }); }
// Neighbours go to the same worker, so chunks are read as rarely as possible
function ownerOf(cx, cz) { return workers[((((cx >> 2) * 7 + (cz >> 2) * 3) % workers.length) + workers.length) % workers.length]; }

/* ---------- the world ---------- */
var world = null, dim = null, gen = 1, near = new Map(), farChunks = new Map(), tiles = new Map(), regions = new Map(), regionBytes = 0;
var opt = { bright: false, xray: false, caves: false, cut: 9999, near: 9, far: 48, speed: 45 };
var cam = { x: 0, y: 100, z: 0, yaw: 0, pitch: 0.3, vx: 0, vy: 0, vz: 0 };
var places = { player: null, spawn: null }, built = 0, wanted = 0, anyChunk = false, decodedAny = false;

function region(rx, rz) {
  var k = rx + "," + rz, r = regions.get(k);
  if (r) { r.used = performance.now(); return r; }
  r = { used: performance.now(), data: null, state: dim.set.has(k) ? 1 : 0, waiting: null };
  regions.set(k, r);
  if (r.state === 1) {
    var d = dim;
    r.waiting = bytes(api("file", { w: world.id, p: (d.path ? d.path + "/" : "") + "region/" + d.files[k] })).then(function (b) {
      if (d !== dim) return;
      r.data = new Uint8Array(b); r.view = new DataView(b); r.state = 2; regionBytes += b.byteLength; dirty = true;
    }).catch(function () { r.state = 0; dirty = true; });
  }
  return r;
}
// The packed bytes of a chunk: null = there is none, undefined = still loading
function packed(cx, cz) {
  if (dim.level) return levelChunk(dim.level, cx, cz);
  var r = region(cx >> 5, cz >> 5);
  if (r.state === 0) return null;
  if (r.state === 1) return undefined;
  var i = ((cz & 31) << 5 | (cx & 31)) * 4, loc = r.view.byteLength >= 8192 ? r.view.getUint32(i) : 0, at = (loc >>> 8) * 4096;
  if (!loc || at + 5 > r.data.length) return null;
  var n = r.view.getUint32(at), kind = r.data[at + 4];
  if (kind & 128) {
    // Too big for the region file: a file of its own
    if (!r.big) r.big = {};
    var k = cx + "," + cz, have = r.big[k];
    if (have === undefined) {
      r.big[k] = 0;
      bytes(api("file", { w: world.id, p: (dim.path ? dim.path + "/" : "") + "region/c." + cx + "." + cz + ".mcc" })).then(function (b) { r.big[k] = new Uint8Array(b); dirty = true; }).catch(function () { r.big[k] = null; dirty = true; });
      return undefined;
    }
    return have === 0 ? undefined : have && { kind: kind & 127, d: have.slice() };
  }
  if (n < 2 || at + 4 + n > r.data.length) return null;
  return { kind: kind, d: r.data.slice(at + 5, at + 4 + n) };
}
// Classic has no chunks: 16 x 16 columns cut out of the level
function levelChunk(l, cx, cz) {
  if (cx < 0 || cz < 0 || cx * 16 >= l.w || cz * 16 >= l.d) return null;
  var d = new Uint8Array(256 * l.h);
  for (var y = 0; y < l.h; y++) for (var z = 0; z < 16; z++) {
    var from = (y * l.d + cz * 16 + z) * l.w + cx * 16;
    d.set(l.blocks.subarray(from, from + 16), y << 8 | z << 4);
  }
  return { kind: 9, d: d };
}
function trimRegions() {
  if (regionBytes < 90e6) return;
  Array.from(regions.entries()).filter(function (e) { return e[1].state === 2; }).sort(function (a, b) { return a[1].used - b[1].used; }).some(function (e) {
    regionBytes -= e[1].data.length; regions.delete(e[0]);
    return regionBytes < 60e6;
  });
}

/* What to build next: nearest first, what the camera sees before the rest */
var dirty = true, order = [], farOrder = [], lastCx = 1e9, lastCz = 1e9;
function plan() {
  var cx = Math.floor(cam.x / 16), cz = Math.floor(cam.z / 16), R = opt.near, F = opt.far, x, z, d, k, c;
  dirty = false; lastCx = cx; lastCz = cz;
  order = []; farOrder = []; wanted = 0; built = 0;
  var sx = -Math.sin(cam.yaw), sz = Math.cos(cam.yaw);
  for (z = -R; z <= R; z++) for (x = -R; x <= R; x++) {
    d = x * x + z * z;
    if (d > R * R + 1) continue;
    k = (cx + x) + "," + (cz + z); c = near.get(k);
    if (!c) near.set(k, c = { cx: cx + x, cz: cz + z, gen: 0, asked: 0, parts: null, n: 0 });
    var caves = opt.caves && d <= 64, g = gen * 2 + (caves ? 1 : 0);
    c.want = g;
    if (c.none) continue;
    wanted++;
    if (c.gen === g) { built++; continue; }
    if (c.asked === g) continue;
    order.push([Math.sqrt(d) - (x * sx + z * sz > 0 || d < 9 ? 6 : 0), c, caves]);
  }
  order.sort(function (a, b) { return a[0] - b[0]; });
  near.forEach(function (c, k) { var dx = c.cx - cx, dz = c.cz - cz; if (dx * dx + dz * dz > (R + 2) * (R + 2)) { freeNear(c); near.delete(k); setCover(c, 0); } });
  if (F && !opt.xray) {
    for (z = -F; z <= F; z++) for (x = -F; x <= F; x++) {
      d = x * x + z * z;
      if (d > F * F || d < (R - 1) * (R - 1)) continue;
      k = (cx + x) + "," + (cz + z); c = farChunks.get(k);
      if (!dim.set.has(((cx + x) >> 5) + "," + ((cz + z) >> 5))) continue;
      if (!c) farChunks.set(k, c = { cx: cx + x, cz: cz + z, gen: 0, asked: 0 });
      c.fine = d < (R + 12) * (R + 12) ? 2 : 4;
      if ((c.gen === gen && !(c.cell > c.fine)) || c.asked === gen) continue;
      farOrder.push([Math.sqrt(d) - (x * sx + z * sz > 0 ? F * 0.4 : 0), c]);
    }
    farOrder.sort(function (a, b) { return a[0] - b[0]; });
  }
  tiles.forEach(function (t, k) {
    var dx = t.tx * 8 + 4 - cx, dz = t.tz * 8 + 4 - cz;
    if (dx * dx + dz * dz > (F + 20) * (F + 20)) { t.chunks.forEach(function (_, ck) { farChunks.delete(ck); }); if (t.buf) { gl.deleteBuffer(t.buf); } tiles.delete(k); }
  });
  workers.forEach(function (w) {
    var gone = [];
    w.sent.forEach(function (k) { var p = k.split(","), dx = p[0] - cx, dz = p[1] - cz; if (dx * dx + dz * dz > (R + 4) * (R + 4)) gone.push(k); });
    if (gone.length) { gone.forEach(function (k) { w.sent.delete(k); }); w.postMessage({ type: "drop", keys: gone }); }
  });
  trimRegions();
}
function pump() {
  if (!dim) return;
  if (dirty || Math.floor(cam.x / 16) !== lastCx || Math.floor(cam.z / 16) !== lastCz) plan();
  var i, c, w, skipped = [], budget = 48;
  for (i = 0; i < order.length && budget > 0; i++) {
    c = order[i][1];
    w = ownerOf(c.cx, c.cz);
    if (w.busy >= 2) { skipped.push(order[i]); budget--; continue; }
    var need = [], wait = false;
    for (var dz = -1; dz <= 1 && need; dz++) for (var dx = -1; dx <= 1; dx++) {
      var k = (c.cx + dx) + "," + (c.cz + dz);
      if (w.sent.has(k)) continue;
      var p = packed(c.cx + dx, c.cz + dz);
      if (p === undefined) wait = true; else need.push([k, p]);
      if (!dx && !dz && p === null) { c.none = true; c.gen = c.want; built++; wait = false; need = null; }
      if (!need) break;
    }
    if (!need) { setCover(c, 0); continue; }
    if (wait) { skipped.push(order[i]); budget--; continue; }
    need.forEach(function (n) {
      w.sent.add(n[0]);
      w.postMessage({ type: "chunk", key: n[0], bytes: n[1] && n[1].d, kind: n[1] && n[1].kind }, n[1] ? [n[1].d.buffer] : []);
    });
    c.asked = c.want; w.busy++;
    w.postMessage({ type: "mesh", cx: c.cx, cz: c.cz, gen: c.want, cut: opt.cut, caves: order[i][2] || opt.xray, xray: opt.xray });
  }
  order = skipped.concat(order.slice(i));
  // The land further out, whenever a worker has nothing better to do
  if (order.length > workers.length * 2 && farOrder.length && !order.every(function (o) { return region(o[1].cx >> 5, o[1].cz >> 5).state === 1; })) return;
  var later = []; budget = 60;
  for (i = 0; i < farOrder.length && budget > 0; i++) {
    w = workers.reduce(function (a, b) { return b.busy < a.busy ? b : a; });
    if (w.busy >= 4) break;
    c = farOrder[i][1];
    var f = packed(c.cx, c.cz);
    if (f === undefined) { later.push(farOrder[i]); budget -= 1; continue; }
    if (f === null) { c.gen = gen; continue; }
    c.asked = gen; w.busy++;
    w.postMessage({ type: "far", cx: c.cx, cz: c.cz, gen: gen, bytes: f.d, kind: f.kind, cell: c.fine || 4, cut: opt.cut }, [f.d.buffer]);
  }
  farOrder = later.concat(farOrder.slice(i));
}
function setCover(c, v) { var i = (c.cz & 255) << 8 | (c.cx & 255); if (cover[i] !== v) { cover[i] = v; coverDirty = true; } }
var quadVAO = null;
// One set of attributes for everything; only the place in the buffer changes. slots: how many faces look where (see the worker)
function drawQuads(buf, at, slots, x0, y0, z0, x1, y1, z1) {
  // west north up slanted south east down: can the camera (at 0, 0, 0) see any of them?
  var on = [0 < x1 + 1, 0 < z1 + 1, 0 > y0 - 1, true, 0 > z0 - 1, 0 > x0 - 1, 0 < y1 + 1], bound = false, n = 0;
  for (var i = 0; i <= 7; i++) {
    // A small group in between is cheaper to draw than to split around
    if (i < 7 && slots[i] && (on[i] || (n && slots[i] < 40))) { n += slots[i]; continue; }
    if (i < 7 && !slots[i]) continue;
    if (n) {
      if (!bound) { gl.bindBuffer(gl.ARRAY_BUFFER, buf); bound = true; }
      gl.vertexAttribIPointer(0, 4, gl.UNSIGNED_INT, 16, at * 16);
      gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, n);
      stats.draws++; stats.quads += n; at += n; n = 0;
    }
    if (i < 7) at += slots[i];
  }
}
function freeNear(c) {
  if (!c.parts) return;
  gl.deleteBuffer(c.buf); c.parts = null; c.n = 0;
}
function takeMesh(m) {
  if (m.templates) takeTemplates(m.first, m.templates);
  var c = near.get(m.cx + "," + m.cz);
  if (!c || !dim || m.gen < 2 * gen) { if (c && c.asked === m.gen) c.asked = 0; return; }
  c.asked = 0; c.gen = m.gen;
  if (c.want === c.gen) built++; else dirty = true;
  freeNear(c);
  c.base = m.base; c.lo = m.lo; c.hi = m.hi; c.n = m.quads.length / 4;
  if (c.n) {
    anyChunk = true;
    c.buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, c.buf); gl.bufferData(gl.ARRAY_BUFFER, m.quads, gl.STATIC_DRAW);
    var at = 0;
    c.parts = m.counts.map(function (slots) { var n = slots.reduce(function (a, b) { return a + b; }), p = n ? { at: at, slots: slots, n: n } : null; at += n; return p; });
  }
  setCover(c, c.n ? 1 : 0);
}
function takeFar(m) {
  var c = farChunks.get(m.cx + "," + m.cz);
  if (!c || !dim) return;
  if (m.gen !== gen) { c.asked = 0; return; }
  c.gen = m.gen; c.asked = 0; c.cell = m.cell || 4;
  var tx = m.cx >> 3, tz = m.cz >> 3, k = tx + "," + tz, t = tiles.get(k), q = m.quads, tag = (m.cx & 7) | (m.cz & 7) << 4 | (m.base + 2048) << 8;
  for (var i = 2; i < q.length; i += 4) q[i] = tag;
  if (!t) tiles.set(k, t = { tx: tx, tz: tz, chunks: new Map(), n: 0, lo: 999, hi: -999 });
  q.slots = m.counts; t.chunks.set(m.cx + "," + m.cz, q); t.dirty = true;
  if (q.length) { t.lo = Math.min(t.lo, m.lo); t.hi = Math.max(t.hi, m.hi); anyChunk = true; }
}
var tileClock = 0;
function buildTiles(now) {
  if (now - tileClock < 120) return;
  tileClock = now;
  var left = 6;
  tiles.forEach(function (t) {
    if (!t.dirty || !left) return;
    left--; t.dirty = false;
    // All chunks of a tile together, group by group
    var n = 0, at = 0, all; t.chunks.forEach(function (q) { n += q.length; });
    all = new Uint32Array(n); t.slots = [0, 0, 0, 0, 0, 0, 0];
    for (var k = 0; k < 7; k++) t.chunks.forEach(function (q) {
      if (!q.slots || !q.slots[k]) return;
      var from = 0; for (var j = 0; j < k; j++) from += q.slots[j];
      all.set(q.subarray(from * 4, (from + q.slots[k]) * 4), at); at += q.slots[k] * 4; t.slots[k] += q.slots[k];
    });
    if (t.buf) { gl.deleteBuffer(t.buf); t.buf = null; }
    t.n = n / 4;
    if (n) { t.buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, t.buf); gl.bufferData(gl.ARRAY_BUFFER, all, gl.STATIC_DRAW); }
  });
}
function rebuild() { gen++; dirty = true; }
function clearWorld() {
  near.forEach(freeNear); near.clear(); farChunks.clear();
  tiles.forEach(function (t) { if (t.buf) { gl.deleteBuffer(t.buf); } }); tiles.clear();
  closeMap(); regions.clear(); regionBytes = 0; cover.fill(0); coverDirty = true; order = []; farOrder = []; gen++; picked = null; anyChunk = false; $("info").hidden = true;
  workers.forEach(function (w) { w.sent.clear(); });
}

/* ---------- drawing ---------- */
var time = 1000, timeRuns = false, scale = 0, clock = 0, fps = 60, view = null, picked = null, frameNo = 0;
var SKY = { day: [0.47, 0.65, 1.0], fogDay: [0.71, 0.82, 1.0], night: [0.016, 0.024, 0.07], fogNight: [0.06, 0.085, 0.17], dusk: [0.82, 0.5, 0.36] };
function mix3(a, b, k) { return [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k]; }
function light() {
  var L = lightOfDay();
  // Full bright: every block in its own colours, whatever the time or the dark
  if (opt.bright) { L.amb = [1, 1, 1]; L.sky = [1, 1, 1]; L.block = [0, 0, 0]; }
  return L;
}
function lightOfDay() {
  var a = (time / 24000) * Math.PI * 2, sun = [Math.cos(a), Math.sin(a), 0], h = sun[1], day = clamp(h * 2.6 + 0.42, 0, 1), dusk = Math.exp(-h * h * 26) * (h > -0.35 ? 1 : 0);
  day = day * day * (3 - 2 * day);
  var kind = dim ? dim.kind : 0;
  if (kind === 1) return { sun: [0, 1, 0], day: 0, sky: [0, 0, 0], amb: [0.42, 0.34, 0.32], block: [1.05, 0.82, 0.62], fog: [0.2, 0.035, 0.03], zen: [0.12, 0.02, 0.02], dusk: 0, stars: 0, kind: 1 };
  if (kind === 2) return { sun: [0, 1, 0], day: 0, sky: [0.1, 0.1, 0.1], amb: [0.52, 0.5, 0.58], block: [1, 0.85, 0.7], fog: [0.075, 0.055, 0.1], zen: [0.05, 0.035, 0.07], dusk: 0, stars: 0, kind: 2 };
  if (kind === 3) return { sun: sun, day: 1, sky: [1, 1, 1], amb: [0.3, 0.3, 0.3], block: [0.9, 0.75, 0.55], fog: SKY.fogDay, zen: SKY.day, dusk: 0, stars: 0, kind: 0 };
  var fog = mix3(mix3(SKY.fogNight, SKY.fogDay, day), SKY.dusk, dusk * 0.55);
  var warm = mix3([1, 1, 1], [1.05, 0.86, 0.72], dusk * 0.8);
  var skyL = mix3([0.3, 0.36, 0.58], [1.02, 1.0, 0.97], day).map(function (v, i) { return v * warm[i]; });
  var dark = opt.xray ? 1 : opt.caves ? 0.2 : 0.045;
  return { sun: sun, day: day, sky: skyL, amb: [dark, dark, dark * 1.15], block: [1.0, 0.8, 0.52], fog: fog, zen: mix3(SKY.night, SKY.day, day), dusk: dusk, stars: 1 - clamp(day * 1.6, 0, 1), kind: 0 };
}
function matrices(w, h) {
  var fov = 70 * Math.PI / 180, f = 1 / Math.tan(fov / 2), n = 0.08, fa = Math.max(600, (Math.max(opt.far, opt.near) + 6) * 16 * 1.5 + Math.abs(cam.y));
  var proj = new Float32Array([f * h / w, 0, 0, 0, 0, f, 0, 0, 0, 0, (fa + n) / (n - fa), -1, 0, 0, 2 * fa * n / (n - fa), 0]);
  if (w < h) { proj[0] = f; proj[5] = f * w / h; }
  // Minecraft's angles: yaw 0 looks south (+z), pitch down is positive
  var cy = Math.cos(cam.yaw), sy = Math.sin(cam.yaw), cp = Math.cos(cam.pitch), sp = Math.sin(cam.pitch);
  var fw = [-sy * cp, -sp, cy * cp], rt = [-cy, 0, -sy], up = [rt[1] * fw[2] - rt[2] * fw[1], rt[2] * fw[0] - rt[0] * fw[2], rt[0] * fw[1] - rt[1] * fw[0]];
  var v = new Float32Array([rt[0], up[0], -fw[0], 0, rt[1], up[1], -fw[1], 0, rt[2], up[2], -fw[2], 0, 0, 0, 0, 1]), vp = mulMat(proj, v);
  // Back from the screen to directions: the view is a pure turn, so its transpose undoes it
  var ip = new Float32Array([1 / proj[0], 0, 0, 0, 0, 1 / proj[5], 0, 0, 0, 0, 0, 1 / proj[14], 0, 0, -1, proj[10] / proj[14]]);
  var vt = new Float32Array([v[0], v[4], v[8], 0, v[1], v[5], v[9], 0, v[2], v[6], v[10], 0, 0, 0, 0, 1]);
  var planes = [];
  for (var i = 0; i < 4; i++) { var s = i & 1 ? -1 : 1, r = i >> 1; planes.push([vp[3] + s * vp[r], vp[7] + s * vp[4 + r], vp[11] + s * vp[8 + r]]); }
  return { vp: vp, inv: mulMat(vt, ip), planes: planes, fw: fw, rt: rt, up: up, near: n, far: fa, proj: proj };
}
function seen(m, x0, y0, z0, x1, y1, z1) {
  for (var i = 0; i < 4; i++) { var p = m.planes[i]; if (p[0] * (p[0] > 0 ? x1 : x0) + p[1] * (p[1] > 0 ? y1 : y0) + p[2] * (p[2] > 0 ? z1 : z0) < 0) return false; }
  return true;
}
function lights(u, L, range) {
  gl.uniform3fv(u.uSkyLight, L.sky); gl.uniform3fv(u.uBlockLight, L.block); gl.uniform3fv(u.uAmbient, L.amb); gl.uniform3fv(u.uFog, L.fog);
  if (u.uFogUp) gl.uniform3f(u.uFogUp, 0, 0, L.dusk); if (u.uFogRange) gl.uniform2f(u.uFogRange, range[0], range[1]);
  if (u.uSun) gl.uniform3fv(u.uSun, L.sun); if (u.uDay) gl.uniform1f(u.uDay, L.day);
}
var stats = { draws: 0, quads: 0 };
function scene(m, L, pick) {
  var now = clock, reach = (opt.xray || !opt.far ? opt.near : opt.far) * 16, range = dim.kind === 1 ? [40, Math.min(reach, 260)] : [reach * 0.72, reach * 0.99], list = [], i;
  // Below ground: no sky, a lamp on the head, and only what is around
  var dark = opt.xray ? 1 : deep;
  if (dark > 0.01) {
    var night = [0.012, 0.011, 0.018];
    L.fog = mix3(L.fog, night, dark); L.zen = mix3(L.zen, night, dark); L.dusk *= 1 - dark; L.stars *= 1 - dark; if (dark > 0.4) L.kind = 1;
    if (!opt.xray) range = [range[0] + (34 - range[0]) * dark, range[1] + (150 - range[1]) * dark];
  }
  if (inWater && !pick) { range = [2, 46]; L.fog = [0.05 * (0.3 + L.day), 0.2 * (0.3 + L.day), 0.42 * (0.3 + L.day)]; }
  stats.draws = 0; stats.quads = 0;
  near.forEach(function (c) {
    if (!c.n) return;
    var x = c.cx * 16 - cam.x, z = c.cz * 16 - cam.z;
    if (!seen(m, x, c.lo - cam.y, z, x + 16, c.hi - cam.y, z + 16)) return;
    list.push([(x + 8) * (x + 8) + (z + 8) * (z + 8), c, x, z]);
  });
  list.sort(function (a, b) { return a[0] - b[0]; });
  gl.enable(gl.DEPTH_TEST); gl.depthFunc(gl.LEQUAL); gl.depthMask(true); gl.disable(gl.BLEND); gl.enable(gl.CULL_FACE);
  function pass(u, part, back) {
    gl.useProgram(u.p);
    gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D_ARRAY, blockTex); gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, tplTex);
    gl.uniform1i(u.uTex, 0); gl.uniform1i(u.uTpl, 1); gl.uniform1i(u.uPick, pick ? 1 : 0); gl.uniformMatrix4fv(u.uVP, false, m.vp);
    gl.uniform1f(u.uAppear, now % 10000); if (u.uTime) gl.uniform1f(u.uTime, now % 10000); if (u.uWater) gl.uniform1f(u.uWater, waterLayer);
    if (u.uLamp) gl.uniform1f(u.uLamp, opt.bright ? 0 : deep * 1.05);
    if (u.uCamPos) gl.uniform3f(u.uCamPos, cam.x % 4096, cam.y, cam.z % 4096);
    lights(u, L, range); gl.bindVertexArray(quadVAO);
    for (var j = 0; j < list.length; j++) {
      var e = list[back ? list.length - 1 - j : j], c = e[1], p = c.parts[part];
      if (!p) continue;
      gl.uniform3f(u.uOrigin, e[2], c.base - cam.y, e[3]);
      if (u.uWave) gl.uniform3f(u.uWave, (c.cx & 255) * 16, 0, (c.cz & 255) * 16);
      drawQuads(c.buf, p.at, p.slots, e[2], c.lo - cam.y, e[3], e[2] + 16, c.hi - cam.y, e[3] + 16);
    }
  }
  pass(P.solid, 0); pass(P.cutout, 1);
  if (!opt.xray && opt.far) {
    if (coverDirty) { coverDirty = false; gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_2D, coverTex); gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1); gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, 256, 256, gl.RED, gl.UNSIGNED_BYTE, cover.map(function (v) { return v * 255; })); }
    var u = P.far;
    gl.useProgram(u.p); gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_2D, coverTex); gl.uniform1i(u.uCover, 2);
    gl.uniformMatrix4fv(u.uVP, false, m.vp); gl.uniform1i(u.uPick, pick ? 1 : 0); lights(u, L, range); gl.bindVertexArray(quadVAO);
    tiles.forEach(function (t) {
      if (!t.n) return;
      var x = t.tx * 128 - cam.x, z = t.tz * 128 - cam.z;
      if (!seen(m, x, t.lo - cam.y, z, x + 128, t.hi - cam.y, z + 128)) return;
      gl.uniform3f(u.uOrigin, x, -cam.y, z); gl.uniform2i(u.uTile, t.tx, t.tz);
      drawQuads(t.buf, 0, t.slots, x, t.lo - cam.y, z, x + 128, t.hi - cam.y, z + 128);
    });
  }
  if (!pick) {
    drawSky(m, L);
    if (dim.kind === 0 && !opt.xray && cloudTex && deep < 0.4 && opt.cut > 400 && cam.y < 300) drawClouds(m, L);
    gl.enable(gl.BLEND); gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
  }
  gl.disable(gl.CULL_FACE); gl.enable(gl.DEPTH_TEST);
  pass(P.clear, 2, true);
  if (!pick) drawMarks(m);
}
function drawSky(m, L) {
  var u = P.sky; gl.useProgram(u.p); gl.bindVertexArray(emptyVAO); gl.depthMask(false);
  gl.uniformMatrix4fv(u.uInv, false, m.inv); gl.uniform3fv(u.uFog, L.fog); gl.uniform3fv(u.uZenith, inWater ? L.fog : L.zen); gl.uniform3f(u.uFogUp, 0, 0, L.dusk); gl.uniform3fv(u.uSun, L.sun);
  gl.uniform1f(u.uStars, L.stars); gl.uniform1f(u.uKind, inWater ? 1 : L.kind); gl.uniform1f(u.uTime, clock % 1000);
  gl.disable(gl.CULL_FACE); gl.drawArrays(gl.TRIANGLES, 0, 3);
}
function drawClouds(m, L) {
  var u = P.cloud; gl.useProgram(u.p); gl.bindVertexArray(emptyVAO);
  gl.enable(gl.BLEND); gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA); gl.depthMask(false);
  gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, cloudTex); gl.uniform1i(u.uTex, 0);
  gl.uniformMatrix4fv(u.uVP, false, m.vp); gl.uniform1f(u.uY, 192.33 - cam.y); gl.uniform1f(u.uFade, clamp((300 - cam.y) / 70, 0, 1)); gl.uniform1f(u.uSize, Math.min(m.far * 0.7, 1500)); gl.uniform2f(u.uOff, (cam.x + clock * 1.2) % 3072, cam.z % 3072);
  gl.uniform3fv(u.uFog, L.fog); gl.uniform3fv(u.uTint, mix3([0.1, 0.12, 0.2], mix3([1, 1, 1], [1, 0.78, 0.66], L.dusk * 0.8), L.day));
  gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); gl.depthMask(true);
}
function drawMarks(m) {
  gl.bindVertexArray(emptyVAO); gl.depthMask(false); gl.enable(gl.BLEND);
  var u = P.beam; gl.useProgram(u.p); gl.uniformMatrix4fv(u.uVP, false, m.vp); gl.blendFunc(gl.SRC_ALPHA, gl.ONE);
  [[places.player, [0.79, 0.6, 0.95]], [places.spawn, [0.45, 0.85, 1]]].forEach(function (b) {
    var p = b[0]; if (!p || p.dim !== dim.key) return;
    var dx = p.x - cam.x, dz = p.z - cam.z, d = Math.hypot(dx, dz);
    if (d < 6 || d > m.far * 0.7) return;
    gl.uniform3f(u.uAt, dx, p.y - cam.y, dz); gl.uniform1f(u.uW, 1.2 + d * 0.012); gl.uniform1f(u.uH, 260); gl.uniform3fv(u.uColor, b[1]);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  });
  if (picked) {
    u = P.box; gl.useProgram(u.p); gl.uniformMatrix4fv(u.uVP, false, m.vp); gl.uniform3f(u.uAt, picked.x - cam.x, picked.y - cam.y, picked.z - cam.z);
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA); gl.drawArrays(gl.LINES, 0, 24);
  }
  gl.depthMask(true);
}
function resize() {
  var dpr = Math.min(window.devicePixelRatio || 1, 2);
  if (!scale) scale = dpr;
  var s = Math.min(scale, dpr), w = Math.max(1, Math.round(innerWidth * s)), h = Math.max(1, Math.round(innerHeight * s));
  if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
}
var shotWanted = null, lastFrame = 0, slow = 0, quick = 0;
function frame(now) {
  requestAnimationFrame(frame);
  if (!dim) padInList(now);
  if (!dim || gl.isContextLost()) return;
  var dt = Math.min(0.1, (now - lastFrame) / 1000 || 0.016); lastFrame = now; clock = now / 1000; frameNo++;
  fps += (1 / Math.max(dt, 0.001) - fps) * 0.06;
  // Sharpness follows what the device can hold
  if (dt < 0.1) { if (dt > 0.024) slow++; else quick++; }
  if (slow + quick > 90) { if (slow > 45 && scale > 0.8) scale *= 0.87; else if (slow > 70 && opt.near > 5) { opt.near--; dirty = true; showSettings(); } else if (slow < 4 && scale < 2) scale = Math.min(2, scale * 1.06); slow = quick = 0; }
  if (timeRuns) { time = (time + dt * 200) % 24000; if (frameNo % 12 === 0) showTime(); }
  if (map) { mapPad(dt); if (map) { drawMap(); return; } }
  move(dt); if (!dim) return;
  pump(); buildTiles(now); animate(now); resize();
  gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, canvas.width, canvas.height);
  gl.clear(gl.DEPTH_BUFFER_BIT);
  view = matrices(canvas.width, canvas.height);
  scene(view, light(), false);
  if (shotWanted) { var f = shotWanted; shotWanted = null; canvas.toBlob(f, "image/png"); }
  if (now - statusAt > 250) { statusAt = now; status(); }
}
// What is under a point of the screen: the same picture once more, one pixel of it, with depth instead of colour
function pickAt(px, py) {
  if (!view) return;
  var w = canvas.width, h = canvas.height, x = Math.floor(px / innerWidth * w), y = h - 1 - Math.floor(py / innerHeight * h), b = new Uint8Array(4);
  gl.bindFramebuffer(gl.FRAMEBUFFER, pickFB); gl.viewport(-x, -y, w, h);
  gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
  scene(view, light(), true);
  gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, b);
  gl.bindFramebuffer(gl.FRAMEBUFFER, null);
  if (!b[3]) { picked = null; $("info").hidden = true; return; }
  var z = (b[0] * 65536 + b[1] * 256 + b[2]) / 16777215 * 2 - 1, d = view.proj[14] / (z + view.proj[10]), dir = b[3] - 1;
  var sx = (px / innerWidth * 2 - 1) * d / view.proj[0], sy = (1 - py / innerHeight * 2) * d / view.proj[5];
  var hit = [0, 1, 2].map(function (i) { return [cam.x, cam.y, cam.z][i] + view.fw[i] * d + view.rt[i] * sx + view.up[i] * sy; });
  var back = [[0, 0.3, 0], [0, -0.3, 0], [0, 0, 0.3], [0, 0, -0.3], [0.3, 0, 0], [-0.3, 0, 0]][dir] || [0, 0, 0];
  var bx = Math.floor(hit[0] + back[0]), by = Math.floor(hit[1] + back[1]), bz = Math.floor(hit[2] + back[2]);
  var c = near.get((bx >> 4) + "," + (bz >> 4));
  if (!c || !c.n) return;
  ask(ownerOf(bx >> 4, bz >> 4), { type: "ask", x: bx, y: by, z: bz }).then(function (a) {
    if (!a || !a.name) { picked = null; $("info").hidden = true; return; }
    picked = { x: bx, y: by, z: bz };
    $("infoName").textContent = pretty(a.name);
    $("infoSub").textContent = bx + ", " + by + ", " + bz + (a.biome ? " · " + pretty(a.biome) : "");
    $("info").hidden = false;
  });
}
function pretty(s) { return s.replace(/^.*:/, "").split("_").map(function (w) { return w ? w[0].toUpperCase() + w.slice(1) : w; }).join(" "); }

/* ---------- moving ---------- */
var keys = {}, stick = { x: 0, y: 0 }, pad = { x: 0, y: 0, up: 0, lx: 0, ly: 0 }, upHeld = 0, flight = null, film = null, inWater = false, deep = 0, below = false, probe = 0;
function speed() { return 4 * Math.pow(60, opt.speed / 100); }
function move(dt) {
  readPad(dt);
  if (!dim) return; // went back
  var s = -Math.sin(cam.yaw), c = Math.cos(cam.yaw), f = clamp(stick.y + pad.y + (keys.KeyW ? 1 : 0) - (keys.KeyS ? 1 : 0), -1, 1), r = clamp(stick.x + pad.x + (keys.KeyD ? 1 : 0) - (keys.KeyA ? 1 : 0), -1, 1);
  var u = clamp(upHeld + pad.up + (keys.Space ? 1 : 0) - (keys.ShiftLeft || keys.ShiftRight ? 1 : 0), -1, 1), v = speed();
  if (f || r || u) { flight = null; if (film) stopFilm(); }
  if (flight) {
    flight.t += dt / flight.time;
    var k = clamp(flight.t, 0, 1), e = k * k * (3 - 2 * k);
    cam.x = flight.a.x + (flight.b.x - flight.a.x) * e; cam.z = flight.a.z + (flight.b.z - flight.a.z) * e;
    cam.y = flight.a.y + (flight.b.y - flight.a.y) * e + Math.sin(k * Math.PI) * flight.arc;
    cam.pitch = flight.a.pitch + (flight.b.pitch - flight.a.pitch) * e; cam.yaw = flight.a.yaw + (flight.b.yaw - flight.a.yaw) * e;
    if (k >= 1) flight = null;
    cam.vx = cam.vy = cam.vz = 0;
  } else if (film) {
    film.a += dt * 0.07;
    var rad = film.r * (1 + 0.25 * Math.sin(film.a * 0.7));
    var tx = film.x + Math.cos(film.a) * rad, tz = film.z + Math.sin(film.a) * rad, ty = film.y + film.h * (1 + 0.3 * Math.sin(film.a * 1.3)), ease = 1 - Math.exp(-dt * 1.2);
    cam.x += (tx - cam.x) * ease; cam.y += (ty - cam.y) * ease; cam.z += (tz - cam.z) * ease;
    var want = Math.atan2(-(film.x - cam.x), film.z - cam.z), dy = ((want - cam.yaw + Math.PI * 3) % (Math.PI * 2)) - Math.PI;
    cam.yaw += dy * ease; cam.pitch += (Math.atan2(cam.y - film.y, Math.hypot(film.x - cam.x, film.z - cam.z)) - cam.pitch) * ease;
  } else {
    var a = 1 - Math.exp(-dt * 9);
    cam.vx += ((s * f - c * r) * v - cam.vx) * a; cam.vz += ((c * f + s * r) * v - cam.vz) * a; cam.vy += (u * v * 0.8 - cam.vy) * a;
    cam.x += cam.vx * dt; cam.y = clamp(cam.y + cam.vy * dt, -120, 900); cam.z += cam.vz * dt;
  }
  // Under water, or in a cave?
  deep = clamp(deep + (below && dim.kind === 0 && !opt.xray ? dt : -dt) * 2.5, 0, 1);
  if (clock - probe > 0.25) {
    probe = clock;
    var bx = Math.floor(cam.x), by = Math.floor(cam.y), bz = Math.floor(cam.z), w = ownerOf(bx >> 4, bz >> 4);
    if (w.sent.has((bx >> 4) + "," + (bz >> 4))) ask(w, { type: "ask", x: bx, y: by, z: bz }).then(function (q) {
      if (!q) return;
      inWater = q.fluid === 1;
      if (q.solid || q.dark) below = true; else if (q.dark === false || !q.name) below = false;
      var under = !!(q.dark && dim.kind === 0 && !opt.xray);
      if (under && !opt.caves) { opt.caves = opt.autoCaves = true; rebuildNear(); }
      else if (!under && opt.autoCaves && q.dark === false) { opt.caves = opt.autoCaves = false; rebuildNear(); }
    }); else inWater = below = false;
  }
}
function rebuildNear() { dirty = true; $("bCaves").classList.toggle("on", opt.caves && !opt.autoCaves); }
function flyTo(b, seconds) {
  var a = { x: cam.x, y: cam.y, z: cam.z, yaw: cam.yaw, pitch: cam.pitch }, d = Math.hypot(b.x - a.x, b.z - a.z);
  if (film) stopFilm();
  b.yaw = a.yaw + ((((b.yaw === undefined ? a.yaw : b.yaw) - a.yaw) % (Math.PI * 2)) + Math.PI * 3) % (Math.PI * 2) - Math.PI;
  if (b.pitch === undefined) b.pitch = a.pitch;
  flight = { a: a, b: b, t: 0, time: seconds || clamp(d / 260, 1.2, 6), arc: Math.min(120, d * 0.12) };
}
function turn(dx, dy) { cam.yaw += dx; cam.pitch = clamp(cam.pitch + dy, -1.55, 1.55); if (flight) flight = null; if (film) stopFilm(); }

/* Touch: left half flies, right half looks; a short tap asks what a block is */
var touches = {};
function toolsShown() { document.body.classList.remove("clean"); }
canvas.addEventListener("pointerdown", function (e) {
  canvas.setPointerCapture(e.pointerId);
  closePanels();
  var left = e.pointerType !== "mouse" && e.clientX < innerWidth * 0.42 && !Object.keys(touches).some(function (k) { return touches[k].move; });
  touches[e.pointerId] = { x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, t: e.timeStamp, move: left, far: 0 };
  if (left) { var s = $("stick"); s.style.left = e.clientX + "px"; s.style.top = e.clientY + "px"; s.firstChild.style.transform = ""; }
});
canvas.addEventListener("pointermove", function (e) {
  var t = touches[e.pointerId]; if (!t) return;
  var dx = e.clientX - t.x, dy = e.clientY - t.y;
  t.far = Math.max(t.far, Math.hypot(e.clientX - t.sx, e.clientY - t.sy));
  if (t.move) {
    var ox = e.clientX - t.sx, oy = e.clientY - t.sy, d = Math.hypot(ox, oy), m = Math.min(d, 56);
    if (t.far > 8) $("stick").classList.add("on");
    if (d > 0) { ox = ox / d * m; oy = oy / d * m; }
    $("stick").firstChild.style.transform = "translate(" + ox + "px," + oy + "px)";
    var k = Math.max(0, m - 7) / 49;
    stick.x = m ? ox / m * k : 0; stick.y = m ? -oy / m * k : 0;
  } else if (t.far > 6 || e.pointerType === "mouse") turn(dx * 0.0042, dy * 0.0042);
  t.x = e.clientX; t.y = e.clientY;
});
function lift(e) {
  var t = touches[e.pointerId]; if (!t) return;
  delete touches[e.pointerId];
  if (t.move) { stick.x = stick.y = 0; $("stick").classList.remove("on"); }
  if (e.type === "pointerup" && t.far < 8 && e.timeStamp - t.t < 350) { if (document.body.classList.contains("clean")) toolsShown(); else pickAt(e.clientX, e.clientY); }
}
canvas.addEventListener("pointerup", lift); canvas.addEventListener("pointercancel", lift);
canvas.addEventListener("wheel", function (e) { e.preventDefault(); opt.speed = clamp(opt.speed - Math.sign(e.deltaY) * 4, 0, 100); showSettings(); }, { passive: false });
document.addEventListener("gesturestart", function (e) { e.preventDefault(); });
addEventListener("keydown", function (e) { keys[e.code] = true; if (e.code === "Space" && dim) e.preventDefault(); if (e.code === "KeyB" && dim && !e.repeat) $("bBright").onclick(); if (e.code === "KeyM" && dim && !e.repeat) { if (map) closeMap(); else openMap(); } if (e.code === "KeyH") document.body.classList.toggle("clean"); if (e.code === "Escape") goBack(); });
addEventListener("keyup", function (e) { keys[e.code] = false; });
addEventListener("blur", function () { keys = {}; stick.x = stick.y = 0; upHeld = 0; });
[["bUp", 1], ["bDown", -1]].forEach(function (b) {
  var el = $(b[0]);
  el.addEventListener("pointerdown", function (e) { el.setPointerCapture(e.pointerId); upHeld = b[1]; el.classList.add("down"); });
  ["pointerup", "pointercancel"].forEach(function (n) { el.addEventListener(n, function () { upHeld = 0; el.classList.remove("down"); }); });
});

/* Controller: left stick flies, right stick looks, A/B up and down (or the triggers), X what is it, Y hides the buttons, bumpers change the speed */
var was = [], appPad = null;
function gamepad() {
  if (appPad) return appPad; // from the app
  return navigator.getGamepads && Array.from(navigator.getGamepads()).filter(function (p) { return p && p.connected; })[0];
}
// In the list of worlds: D-pad or stick to choose, A opens, B goes back
var padAt = 0, padNext = 0;
function padInList(now) {
  var g = gamepad(); if (!g) return;
  function b(i) { return g.buttons[i] ? g.buttons[i].value > 0.5 : false; }
  var x = (b(15) || g.axes[0] > 0.6 ? 1 : 0) - (b(14) || g.axes[0] < -0.6 ? 1 : 0), y = (b(13) || g.axes[1] > 0.6 ? 1 : 0) - (b(12) || g.axes[1] < -0.6 ? 1 : 0);
  var cards = Array.from(document.querySelectorAll("#cover .world, #cover .btn"));
  if ((x || y) && now > padNext && cards.length) {
    padNext = now + (padNext ? 170 : 380);
    var had = document.querySelector("#cover .focus"), wide = 1;
    while (wide < cards.length && cards[wide].offsetTop === cards[0].offsetTop) wide++;
    if (had) { had.classList.remove("focus"); padAt = clamp(padAt + x + y * wide, 0, cards.length - 1); } else padAt = 0;
    cards[padAt].classList.add("focus"); cards[padAt].scrollIntoView({ block: "nearest" });
  }
  if (!x && !y) padNext = 0;
  if (b(0) && !was[0]) { var f = document.querySelector("#cover .focus"); if (f) f.click(); }
  if ((b(1) && !was[1]) || (b(8) && !was[8])) goBack();
  for (var i = 0; i < 16; i++) was[i] = b(i);
}
function readPad(dt) {
  pad.x = pad.y = pad.up = 0;
  var g = gamepad();
  if (!g) return;
  function ax(i) { var v = g.axes[i] || 0, a = Math.abs(v); return a < 0.14 ? 0 : Math.sign(v) * (a - 0.14) / 0.86; }
  function b(i) { return g.buttons[i] ? g.buttons[i].value : 0; }
  function hit(i) { return b(i) > 0.5 && !was[i]; }
  pad.x = ax(0); pad.y = -ax(1);
  var lx = ax(2), ly = ax(3);
  if (lx || ly) turn(lx * Math.abs(lx) * 3 * dt, ly * Math.abs(ly) * 2.2 * dt);
  pad.up = clamp(Math.max(b(7), b(0)) - Math.max(b(6), b(1)), -1, 1);
  if (hit(2)) pickAt(innerWidth / 2, innerHeight / 2);
  if (hit(3)) document.body.classList.toggle("clean");
  if (hit(4) || hit(5)) { opt.speed = clamp(opt.speed + (b(5) > 0.5 ? 10 : -10), 0, 100); showSettings(); }
  if (hit(12)) $("bTop").click(); if (hit(13)) $("bFilm").click(); if (hit(14)) $("bXray").click(); if (hit(15)) $("bPhoto").click();
  if (hit(10) || hit(11)) openMap();
  if (hit(8) || hit(9)) { was[8] = was[9] = true; goBack(); return; }
  for (var i = 0; i < 16; i++) was[i] = b(i) > 0.5;
}

/* ---------- buttons ---------- */
function closePanels(but) { ["Time", "Cut", "Places", "Set", "Play"].forEach(function (n) { if (n !== but) { $("p" + n).hidden = true; if (n !== "Cut" || opt.cut > 900) $("b" + n).classList.remove("on"); } }); }
["Time", "Cut", "Places", "Set", "Play"].forEach(function (n) { $("b" + n).onclick = function () { closePanels(n); if (n === "Play") playText(T.playWhat); var p = $("p" + n); p.hidden = !p.hidden; $("b" + n).classList.toggle("on", !p.hidden || (n === "Cut" && opt.cut < 900)); }; });
function say(text, sub) { $("infoName").textContent = text; $("infoSub").textContent = sub || ""; $("info").hidden = false; picked = null; clearTimeout(say.t); say.t = setTimeout(function () { if (!picked) $("info").hidden = true; }, 4500); }
function showTime() {
  var m = Math.floor(((time / 1000 + 6) % 24) * 60);
  $("clock").textContent = String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0");
  if (document.activeElement !== $("time") || timeRuns) $("time").value = time;
}
$("time").oninput = function () { time = +this.value; timeRuns = false; $("bRun").classList.remove("on"); showTime(); };
document.querySelectorAll("[data-time]").forEach(function (b) { b.onclick = function () { time = +b.dataset.time; showTime(); }; });
$("bRun").onclick = function () { timeRuns = !timeRuns; this.classList.toggle("on", timeRuns); };
$("bXray").onclick = function () { closePanels(); opt.xray = !opt.xray; this.classList.toggle("on", opt.xray); if (opt.xray) say(T.xray); rebuild(); };
var cutTimer;
$("cut").oninput = function () { opt.cut = +this.value >= +this.max ? 9999 : +this.value; showCut(); clearTimeout(cutTimer); cutTimer = setTimeout(rebuild, 90); };
function showCut() { $("cutText").textContent = opt.cut > 900 ? T.all : opt.cut; $("bCut").classList.toggle("on", opt.cut < 900 || !$("pCut").hidden); }
$("bCaves").onclick = function () { opt.caves = !(opt.caves && !opt.autoCaves); opt.autoCaves = false; rebuildNear(); };
$("bWhole").onclick = function () { $("cut").value = $("cut").max; opt.cut = 9999; opt.caves = opt.autoCaves = false; showCut(); rebuildNear(); rebuild(); };
var before = null;
$("bTop").onclick = function () {
  closePanels();
  if (before) { var b = before; before = null; this.classList.remove("on"); flyTo({ x: cam.x, z: cam.z, y: b.y, pitch: b.pitch }, 1.4); return; }
  before = { y: cam.y, pitch: cam.pitch }; this.classList.add("on");
  flyTo({ x: cam.x, z: cam.z, y: Math.min(700, Math.max(280, opt.near * 26)), pitch: 1.55 }, 1.4);
};
function stopFilm() { film = null; toolsShown(); $("bFilm").classList.remove("on"); }
$("bFilm").onclick = function () {
  closePanels();
  if (film) { stopFilm(); return; }
  var d = 60, x = cam.x - Math.sin(cam.yaw) * d, z = cam.z + Math.cos(cam.yaw) * d;
  film = { x: x, z: z, y: Math.min(cam.y - 12, 90), r: d, h: Math.max(24, Math.min(60, cam.y - 70)), a: Math.atan2(cam.z - z, cam.x - x) };
  flight = null; this.classList.add("on"); document.body.classList.add("clean");
};
$("bPhoto").onclick = function () {
  closePanels();
  shotWanted = function (blob) {
    var f = $("flash"); f.classList.remove("go"); void f.offsetWidth; f.classList.add("go");
    var r = new FileReader();
    r.onload = function () {
      if (native("photo", { data: r.result.split(",")[1] })) return; // the app says when it is saved
      var a = document.createElement("a"); a.href = r.result; a.download = "world.png"; a.click();
    };
    r.readAsDataURL(blob);
  };
};
function goPlace(p) {
  closePanels(); if (!p) return;
  var go = function () { flyTo({ x: p.x + Math.sin(0.6) * 26, y: p.y + 16, z: p.z - Math.cos(0.6) * 26, yaw: 0.6, pitch: 0.5 }); };
  if (p.dim !== dim.key) { var d = world.dims.filter(function (d) { return d.key === p.dim; })[0]; if (d) { openDim(d); stand(p); } } else go();
}
$("goPlayer").onclick = function () { goPlace(places.player); }; $("goSpawn").onclick = function () { goPlace(places.spawn); };
function showSettings() {
  $("near").value = opt.near; $("far").value = opt.far; $("speed").value = opt.speed;
  $("nearText").textContent = opt.near + " " + T.chunks; $("farText").textContent = opt.far ? opt.far + " " + T.chunks : "–"; $("speedText").textContent = Math.round(speed()) + " m/s";
}
function remember() { try { localStorage.setItem("worldview", JSON.stringify({ near: opt.near, far: opt.far, speed: opt.speed, bright: opt.bright })); } catch (e) { /* not kept */ } }
function setBright(on) { opt.bright = on; $("bBright").classList.toggle("on", on); }
$("bBright").onclick = function () { setBright(!opt.bright); remember(); };
$("near").oninput = function () { opt.near = +this.value; dirty = true; showSettings(); remember(); };
$("far").oninput = function () { opt.far = +this.value; dirty = true; showSettings(); remember(); };
$("speed").oninput = function () { opt.speed = +this.value; showSettings(); remember(); };
var statusAt = 0;
function status() {
  $("where").textContent = Math.floor(cam.x) + ", " + Math.floor(cam.y) + ", " + Math.floor(cam.z);
  var left = wanted - built;
  $("load").textContent = left > 0 && anyChunk ? T.building + " " + left : "";
  if (anyChunk || (order.length === 0 && wanted === built)) $("cover").classList.add("gone");
}

/* ---------- the map: everything that is saved of this dimension, from above ---------- */
// On a server one only keeps what one was near, in places far apart: here they all are, and a tap goes there
var map = null, mapTouch = {};
function regionPath(d, k) { return (d.path ? d.path + "/" : "") + "region/" + d.files[k]; }
function openMap() {
  if (!dim || dim.level || !world) return;
  closePanels(); if (film) stopFilm(); stick.x = stick.y = 0; $("stick").classList.remove("on"); upHeld = 0; keys = {}; touches = {}; mapTouch = {};
  if (!dim.map) {
    var cx = cam.x / 512 - 0.5, cz = cam.z / 512 - 0.5;
    dim.map = { tiles: new Map(), running: 0, queue: Array.from(dim.set).sort(function (a, b) { a = a.split(","); b = b.split(","); return Math.hypot(a[0] - cx, a[1] - cz) - Math.hypot(b[0] - cx, b[1] - cz); }) };
  }
  // All of it on the screen
  var lo = [1e9, 1e9], hi = [-1e9, -1e9];
  dim.set.forEach(function (k) { k.split(",").forEach(function (v, i) { lo[i] = Math.min(lo[i], +v); hi[i] = Math.max(hi[i], +v + 1); }); });
  map = { x: (lo[0] + hi[0]) * 256, z: (lo[1] + hi[1]) * 256, s: clamp(Math.min(innerWidth / ((hi[0] - lo[0]) * 512), innerHeight / ((hi[1] - lo[1]) * 512)) * 0.86, 0.004, 1.5) };
  if (hi[0] - lo[0] <= 2 && hi[1] - lo[1] <= 2) { map.x = cam.x; map.z = cam.z; }
  map.least = Math.min(map.s / 2, 0.1);
  $("map").hidden = false; $("ui").hidden = true; $("cover").classList.add("gone");
  loadMap(dim);
}
function closeMap() {
  if (!map) return;
  map = null; mapTouch = {}; $("map").hidden = true; $("ui").hidden = false; dirty = true;
}
// Region files one after the other: grey squares for what is saved at once, its colours as a worker gets to it
function loadMap(d) {
  var m = d.map, w = world;
  while (m.running < Math.max(1, workers.length - 1) && m.queue.length) (function (k, worker) {
    m.running++;
    bytes(api("file", { w: w.id, p: regionPath(d, k) })).then(function (b) {
      var c = document.createElement("canvas"); c.width = c.height = 128;
      var x = c.getContext("2d"), v = new DataView(b), tile = { c: c, h: null, saved: new Uint8Array(1024) };
      x.fillStyle = "#5b5668";
      for (var i = 0; i < 1024 && b.byteLength >= 4096; i++) if (v.getUint32(i * 4)) { tile.saved[i] = 1; x.fillRect((i & 31) * 4, (i >> 5) * 4, 4, 4); }
      m.tiles.set(k, tile);
      return ask(worker, { type: "map", bytes: b, cut: d.kind === 1 ? 100 : 9999 }, [b]).then(function (r) {
        if (!r) return;
        x.putImageData(new ImageData(new Uint8ClampedArray(r.px.buffer), 128, 128), 0, 0);
        tile.h = r.h; tile.saved = r.has;
      });
    }).catch(function (e) { console.error("map", k, e); }).then(function () {
      m.running--;
      if (map && d === dim) loadMap(d);
    });
  })(m.queue.shift(), workers[m.running % workers.length]);
}
function drawMap() {
  var c = $("mapView"), dpr = Math.min(window.devicePixelRatio || 1, 2), w = Math.round(innerWidth * dpr), h = Math.round(innerHeight * dpr);
  if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
  var x = c.getContext("2d"), s = map.s * dpr, ox = w / 2 - map.x * s, oz = h / 2 - map.z * s, size = 512 * s;
  x.fillStyle = "#0d0a14"; x.fillRect(0, 0, w, h); x.imageSmoothingEnabled = false;
  dim.set.forEach(function (k) {
    var p = k.split(","), px = ox + p[0] * size, pz = oz + p[1] * size, t = dim.map.tiles.get(k);
    if (px > w || pz > h || px + size < 0 || pz + size < 0) return;
    if (t) x.drawImage(t.c, Math.floor(px), Math.floor(pz), Math.ceil(size), Math.ceil(size));
    else { x.fillStyle = "rgba(255,255,255,.07)"; x.fillRect(px, pz, Math.max(2 * dpr, size), Math.max(2 * dpr, size)); }
  });
  function dot(p, color) {
    if (!p || p.dim !== dim.key) return;
    x.beginPath(); x.arc(ox + p.x * s, oz + p.z * s, 6 * dpr, 0, 7); x.fillStyle = color; x.fill(); x.lineWidth = 2 * dpr; x.strokeStyle = "#fff"; x.stroke();
  }
  dot(places.spawn, "#73d9ff"); dot(places.player, "#c99af2");
  // Where the camera is, and where it looks
  x.save(); x.translate(ox + cam.x * s, oz + cam.z * s); x.rotate(Math.atan2(Math.cos(cam.yaw), -Math.sin(cam.yaw)));
  x.beginPath(); x.moveTo(12 * dpr, 0); x.lineTo(-8 * dpr, -8 * dpr); x.lineTo(-4 * dpr, 0); x.lineTo(-8 * dpr, 8 * dpr); x.closePath();
  x.fillStyle = "#fff"; x.strokeStyle = "rgba(0,0,0,.6)"; x.lineWidth = 3 * dpr; x.stroke(); x.fill(); x.restore();
  $("mapAt").textContent = Math.round(map.x) + ", " + Math.round(map.z);
}
function mapZoom(px, py, k) {
  var wx = map.x + (px - innerWidth / 2) / map.s, wz = map.z + (py - innerHeight / 2) / map.s;
  map.s = clamp(map.s * k, map.least, 8);
  map.x = wx - (px - innerWidth / 2) / map.s; map.z = wz - (py - innerHeight / 2) / map.s;
}
function mapGo(px, py) {
  var x = map.x + (px - innerWidth / 2) / map.s, z = map.z + (py - innerHeight / 2) / map.s;
  var rx = Math.floor(x / 512), rz = Math.floor(z / 512), t = dim.map.tiles.get(rx + "," + rz), near = Math.max(1, Math.round(14 / map.s / 16)), found = null;
  // The saved chunk under the finger, or one right beside it
  var cx = Math.floor(x / 16), cz = Math.floor(z / 16), R = Math.min(near, 12);
  for (var r = 0; r <= R && !found; r++) for (var dz = -r; dz <= r && !found; dz++) for (var dx = -r; dx <= r; dx++) {
    var a = cx + dx, b = cz + dz; t = dim.map.tiles.get((a >> 5) + "," + (b >> 5));
    if (t && t.saved[(b & 31) << 5 | (a & 31)]) { found = [a, b, t]; break; }
  }
  if (!found) { $("mapSay").textContent = T.mapNone; clearTimeout(mapGo.t); mapGo.t = setTimeout(function () { $("mapSay").textContent = T.mapHint; }, 2000); return; }
  if (found[0] !== cx || found[1] !== cz) { x = found[0] * 16 + 8; z = found[1] * 16 + 8; }
  var h = found[2].h, y = h ? h[(Math.floor(z / 4) & 127) * 128 + (Math.floor(x / 4) & 127)] : -32768;
  closeMap(); flight = null; stopFilm(); stand({ x: x, y: y > -32768 ? y : 70, z: z });
}
var mapCanvas = $("mapView");
mapCanvas.addEventListener("pointerdown", function (e) {
  mapCanvas.setPointerCapture(e.pointerId);
  mapTouch[e.pointerId] = { x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, t: e.timeStamp, far: 0, two: Object.keys(mapTouch).length > 0 };
  if (Object.keys(mapTouch).length > 1) Object.keys(mapTouch).forEach(function (k) { mapTouch[k].two = true; });
});
mapCanvas.addEventListener("pointermove", function (e) {
  var t = mapTouch[e.pointerId]; if (!t || !map) return;
  var other = Object.keys(mapTouch).filter(function (k) { return +k !== e.pointerId; }).map(function (k) { return mapTouch[k]; })[0];
  t.far = Math.max(t.far, Math.hypot(e.clientX - t.sx, e.clientY - t.sy));
  if (other) {
    var was = Math.hypot(t.x - other.x, t.y - other.y), is = Math.hypot(e.clientX - other.x, e.clientY - other.y);
    map.x -= (e.clientX - t.x) / 2 / map.s; map.z -= (e.clientY - t.y) / 2 / map.s;
    if (was > 10 && is > 10) mapZoom((e.clientX + other.x) / 2, (e.clientY + other.y) / 2, is / was);
  } else { map.x -= (e.clientX - t.x) / map.s; map.z -= (e.clientY - t.y) / map.s; }
  t.x = e.clientX; t.y = e.clientY;
});
function mapLift(e) {
  var t = mapTouch[e.pointerId]; if (!t) return;
  delete mapTouch[e.pointerId];
  if (map && e.type === "pointerup" && !t.two && t.far < 8 && e.timeStamp - t.t < 400) mapGo(e.clientX, e.clientY);
}
mapCanvas.addEventListener("pointerup", mapLift); mapCanvas.addEventListener("pointercancel", mapLift);
mapCanvas.addEventListener("wheel", function (e) { e.preventDefault(); if (map) mapZoom(e.clientX, e.clientY, Math.pow(1.2, -Math.sign(e.deltaY))); }, { passive: false });
// A controller: left stick moves the map, triggers zoom, A goes to the middle, B closes
function mapPad(dt) {
  var g = gamepad(); if (!g) return;
  function ax(i) { var v = g.axes[i] || 0; return Math.abs(v) < 0.14 ? 0 : v; }
  function b(i) { return g.buttons[i] ? g.buttons[i].value : 0; }
  map.x += ax(0) * 500 * dt / map.s; map.z += ax(1) * 500 * dt / map.s;
  var zoom = b(7) - b(6); if (zoom) mapZoom(innerWidth / 2, innerHeight / 2, Math.pow(3, zoom * dt));
  var go = b(0) > 0.5 && !was[0], back = (b(1) > 0.5 && !was[1]) || (b(8) > 0.5 && !was[8]);
  for (var i = 0; i < 16; i++) was[i] = b(i) > 0.5;
  if (go) mapGo(innerWidth / 2, innerHeight / 2); else if (back) closeMap();
}
$("bMap").onclick = openMap; $("bMapBack").onclick = closeMap;
$("mapIn").onclick = function () { mapZoom(innerWidth / 2, innerHeight / 2, 1.8); };
$("mapOut").onclick = function () { mapZoom(innerWidth / 2, innerHeight / 2, 1 / 1.8); };
$("mapHere").onclick = function () { map.x = cam.x; map.z = cam.z; map.s = Math.max(map.s, 0.8); };

/* ---------- play here: a world of one's own out of what was kept of a server ---------- */
var making = false;
function playText(text) { if (making) return; $("playText").textContent = text; $("playMake").hidden = text !== T.playWhat; }
$("playMake").onclick = function () {
  if (making || !world || !world.server || !dim) return;
  // Where one is now: that dimension with the others of the game beside it. One of the server's own becomes the overworld
  var to = function (d) { return d.kind === 1 ? "DIM-1" : d.kind === 2 ? "DIM1" : ""; }, taken = {}, dims = [];
  [dim].concat(world.dims.filter(function (d) { return d !== dim && d.kind < 3; })).forEach(function (d) {
    var at = to(d); if (!taken[at] && d.set.size) { taken[at] = true; dims.push({ from: d.path, to: at }); }
  });
  var level = worldLevel({ name: world.name, dimension: to(dim), kept: { nether: !!taken["DIM-1"], end: !!taken["DIM1"] }, time: Date.now(),
    at: { x: cam.x, y: cam.y - 1.62, z: cam.z, yaw: cam.yaw * 180 / Math.PI, pitch: cam.pitch * 180 / Math.PI } });
  playText(T.playBusy); making = true;
  if (!native("makeWorld", { world: world.id, name: world.name, dims: dims, level: btoa(String.fromCharCode.apply(null, level)) })) made(false, "Crystall");
};
function made(ok, text, profile) {
  making = false;
  playText(ok ? T.playDone.replace("{w}", text).replace("{p}", profile) : T.playFail.replace("{e}", text));
}

/* ---------- opening ---------- */
function progress(k) { var i = document.querySelector("#cover .track i"); if (i) i.style.width = Math.round(k * 100) + "%"; }
function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text) e.textContent = text; return e; }
function cover_(title, text, bar, button) {
  var c = $("cover"), box = el("div", "center"); c.classList.remove("gone"); c.textContent = "";
  box.appendChild(el("h1", "", title)); if (text) box.appendChild(el("p", "", text));
  if (bar) { var t = el("div", "track"); t.appendChild(el("i")); box.appendChild(t); }
  if (button) { var b = el("button", "btn", button); b.onclick = goBack; box.appendChild(b); }
  c.appendChild(box);
}
var BACK = '<svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7"/></svg>';
var worlds = [], keep = null;
function chooser() {
  dim = null; world = null; $("ui").hidden = true; document.body.classList.remove("clean");
  var c = $("cover"), p = el("div", "pick"), bar = el("div", "bar"), b = el("button", "round glass"); c.classList.remove("gone"); c.textContent = "";
  b.innerHTML = BACK; b.onclick = goBack; b.setAttribute("aria-label", T.back); bar.appendChild(b); bar.appendChild(el("h1", "", T.title)); p.appendChild(bar);
  var own = worlds.filter(function (w) { return !w.server; }), visited = worlds.filter(function (w) { return w.server; });
  p.appendChild(el("p", "", own.length ? T.choose : T.noneHint));
  p.appendChild(cards(own));
  if (keep) {
    p.appendChild(el("h2", "", T.servers)); p.appendChild(el("p", "sub", T.serversHint));
    p.appendChild(keeper()); if (visited.length) p.appendChild(cards(visited));
  }
  c.appendChild(p);
}
// Whether the chosen profile keeps the servers one plays on, and the button that makes it so
function keeper() {
  var k = keep, box = el("div", "keep " + k.state), words = function (s) { return s.replace("{p}", k.profile).replace("{e}", k.error || ""); };
  if (k.state === "on") { box.innerHTML = '<svg viewBox="0 0 24 24"><path d="M5 12.500l4.500 4.500L19 7.500"/></svg>'; box.appendChild(el("span", "", words(T.kept))); return box; }
  if (k.state === "no") { box.appendChild(el("span", "", words(T.keepNo))); return box; }
  var b = el("button", "btn", k.state === "busy" ? T.keeping : T.keep); b.disabled = k.state === "busy";
  b.onclick = function () { k.state = "busy"; k.error = ""; native("keepServers"); box.replaceWith(keeper()); };
  box.appendChild(b); box.appendChild(el("span", "", words(k.error ? T.keepFail : T.keepFor))); return box;
}
function size(n) { return n >= 1e9 ? (n / 1e9).toFixed(1) + " GB" : n >= 1e6 ? Math.round(n / 1e6) + " MB" : Math.max(1, Math.round(n / 1e3)) + " KB"; }
function cards(list) {
  var grid = el("div", "grid");
  list.forEach(function (w) {
    var card = el("button", "world"), pic = el(w.icon || w.pic ? "img" : "i", "pic"), t = el("div");
    if (w.icon || w.pic) pic.src = w.pic || api("file", { w: w.id, p: "icon.png" });
    t.appendChild(el("b", "", w.name)); t.appendChild(el("span", "", new Date(w.date).toLocaleDateString(T === TEXT.de ? "de" : T === TEXT.ar ? "ar-u-nu-latn" : "en", { day: "numeric", month: "short", year: "numeric" }))); if (w.group) t.appendChild(el("span", "", w.group));
    card.appendChild(pic); card.appendChild(t); card.onclick = function () { open(w); }; grid.appendChild(card);
    if (w.server) { server(w, card, t); return; }
    // Its real name and version, from level.dat
    if (w.level === undefined) w.level = bytes(api("file", { w: w.id, p: w.file || "level.dat" })).then(function (b) { return ask(workers[0], w.file ? { type: "level", bytes: new Uint8Array(b) } : { type: "nbt", bytes: new Uint8Array(b) }); }).then(function (m) {
      if (w.file) return { name: m && m.name !== "A Nice World" && m.name || "", version: "Classic" };
      var D = m && m.root && (m.root.Data || m.root) || {};
      return { name: typeof D.LevelName === "string" ? D.LevelName.replace(/§./g, "") : "", version: D.Version && D.Version.Name || "" };
    }).catch(function () { return null; });
    w.level.then(function (l) {
      if (!l) return;
      if (l.name) { w.name = l.name; t.firstChild.textContent = l.name; }
      var line = [l.version, w.group].filter(function (x, i, a) { return x && a.indexOf(x) === i; }).join(" · ");
      if (line) { if (!t.children[2]) t.appendChild(el("span")); t.children[2].textContent = line; }
    });
  });
  return grid;
}
function server(w, card, t) {
  t.children[1].textContent += " · " + size(w.size);
  if (w.server !== w.name) t.lastChild.textContent = w.server;
  var x = el("button", "del"), sure = 0; x.innerHTML = '<svg viewBox="0 0 24 24"><path d="M5 7h14M10 7V4.500h4V7M7 7l1 12.500h8L17 7"/></svg>'; x.setAttribute("aria-label", T.forget);
  x.onclick = function (e) {
    e.stopPropagation();
    if (sure) { native("forgetServer", { world: w.id }); return; }
    sure = setTimeout(function () { sure = 0; x.classList.remove("sure"); x.lastChild.remove(); }, 3500);
    x.classList.add("sure"); x.appendChild(el("span", "", T.forgetSure));
  };
  var hold = el("div", "held"); card.replaceWith(hold); hold.appendChild(card); hold.appendChild(x);
}
// Where one stood last on a server: in the middle of the chunks that were saved last
function lastSeen(w) {
  var d = w.dims.slice().sort(function (a, b) { return b.date - a.date; })[0];
  if (!d || !d.last) return Promise.resolve(null);
  return bytes(api("file", { w: w.id, p: (d.path ? d.path + "/" : "") + "region/" + d.last })).then(function (b) {
    var v = new DataView(b), n = d.last.split("."), all = [], x = 0, z = 0;
    if (b.byteLength < 8192) return null;
    for (var i = 0; i < 1024; i++) if (v.getUint32(i * 4)) all.push([v.getUint32(4096 + i * 4), i & 31, i >> 5]);
    if (!all.length) return null;
    var newest = Math.max.apply(null, all.map(function (a) { return a[0]; }));
    all = all.filter(function (a) { return a[0] >= newest - 60; });
    all.forEach(function (a) { x += a[1]; z += a[2]; });
    x /= all.length; z /= all.length;
    var at = { x: (n[1] * 32 + x) * 16 + 8, y: d.kind === 0 ? 75 : 60, z: (n[2] * 32 + z) * 16 + 8, dim: d.key };
    if (d.kind === 1) return at;
    // How high the land is there: the highest part of that chunk with something in it
    var c = all.sort(function (a, b) { return Math.hypot(a[1] - x, a[2] - z) - Math.hypot(b[1] - x, b[2] - z); })[0], p = (v.getUint32((c[2] * 32 + c[1]) * 4) >>> 8) * 4096;
    if (b.byteLength < p + 5 || v.getUint8(p + 4) !== 2) return at;
    return ask(workers[0], { type: "nbt", bytes: new Uint8Array(b.slice(p + 5, p + 4 + v.getUint32(p))) }).then(function (m) {
      var r = m && m.root, top = -9;
      ((r && (r.sections || r.Level && r.Level.Sections)) || []).forEach(function (s) {
        var list = s.block_states ? s.block_states.palette : s.Palette;
        if (list && list.some(function (o) { return !/:(cave_|void_)?air$/.test(o.Name || ":air"); })) top = Math.max(top, s.Y);
      });
      if (top > -9) at.y = top * 16 + 8;
      return at;
    }).catch(function () { return at; });
  }).catch(function () { return null; });
}
function goBack() { if (map) closeMap(); else if (world && !single) { clearWorld(); chooser(); } else native("close"); }
$("bBack").onclick = goBack;
var DIMS = { "": ["minecraft:overworld", 0], "DIM-1": ["minecraft:the_nether", 1], "DIM1": ["minecraft:the_end", 2] };
function describe(d) {
  var m = DIMS[d.path] || (/^dimensions\//.test(d.path) ? [d.path.split("/")[1] + ":" + d.path.split("/").slice(2).join("/"), 3] : [d.path, 3]);
  d.key = m[0]; d.kind = d.key === "minecraft:overworld" ? 0 : d.key === "minecraft:the_nether" ? 1 : d.key === "minecraft:the_end" ? 2 : m[1];
  d.name = d.kind === 0 ? T.overworld : d.kind === 1 ? T.nether : d.kind === 2 ? T.end : pretty(d.key);
  d.set = new Set(); d.files = {};
  // r.0.0.mca since 1.2, .mcr before; "single" stands for the many small files of Alpha
  d.regions.forEach(function (n) { var p = n.split("."), k = p[1] + "," + p[2]; d.set.add(k); d.files[k] = n; });
  return d;
}
function open(w) {
  world = w; cover_(w.name, T.opening, true); progress(0.03);
  // Another version's blocks: start over with that game jar
  var ready = !assets ? loadAssets(w) : json(api("jar", { w: w.id })).then(function (r) {
    if (r.key === assets.jar) return;
    location.search = "?list=1&world=" + encodeURIComponent(w.id);
    return new Promise(function () { /* the page goes away */ });
  });
  return ready.then(function () { return Promise.all([json(api("info", { w: w.id })), w.server ? null : bytes(api("file", { w: w.id, p: w.file || "level.dat" }))]); }).then(function (r) {
    if (world !== w) return;
    return (w.server ? lastSeen({ id: w.id, dims: r[0].dims.map(describe) }).then(function (at) { return { at: at }; }) : ask(workers[0], { type: w.file ? "level" : "nbt", bytes: new Uint8Array(r[1]) })).then(function (m) {
      var D = m && m.root && (m.root.Data || m.root) || {}, pl = D.Player, seenDims = {};
      w.dims = r[0].dims.map(describe).filter(function (d) { return seenDims[d.key] ? false : (seenDims[d.key] = true); });
      if (w.file && m && m.blocks) {
        D = m.spawn ? { SpawnX: m.spawn[0], SpawnY: m.spawn[1], SpawnZ: m.spawn[2] } : { SpawnX: m.w / 2, SpawnY: m.h * 2 / 3, SpawnZ: m.d / 2 };
        w.dims = [describe({ path: "", regions: [], level: m })];
        for (var lx = 0; lx * 512 < m.w; lx++) for (var lz = 0; lz * 512 < m.d; lz++) w.dims[0].set.add(lx + "," + lz);
      }
      if (!w.dims.length) throw new Error("empty");
      var pdim = pl && pl.Dimension; if (typeof pdim === "number") pdim = pdim === -1 ? "minecraft:the_nether" : pdim === 1 ? "minecraft:the_end" : "minecraft:overworld";
      places.player = pl && pl.Pos ? { x: pl.Pos[0], y: pl.Pos[1], z: pl.Pos[2], dim: pdim || "minecraft:overworld" } : m && m.at || null;
      var sp = D.spawn && D.spawn.ints ? { x: D.spawn.ints[0], y: D.spawn.ints[1], z: D.spawn.ints[2], dim: D.spawn.dimension || "minecraft:overworld" } : D.SpawnX !== undefined ? { x: D.SpawnX, y: D.SpawnY, z: D.SpawnZ, dim: "minecraft:overworld" } : null;
      places.spawn = sp;
      $("goPlayer").hidden = !places.player; $("goSpawn").hidden = !sp;
      if (D.DayTime !== undefined) time = ((D.DayTime % 24000) + 24000) % 24000;
      if (time > 12500 && time < 23500) time = 2500; // a first look by daylight
      $("name").textContent = w.name;
      var seg = $("dims"); seg.textContent = ""; seg.hidden = w.dims.length < 2;
      w.dims.forEach(function (d) { var b = d.button = el("button", "", d.name); b.onclick = function () { if (d !== dim) { openDim(d); stand(d.kind === 0 && places.player && places.player.dim === d.key ? places.player : null); } }; seg.appendChild(b); });
      var at = places.player || sp, d = at && w.dims.filter(function (d) { return d.key === at.dim; })[0] || w.dims[0];
      openDim(d); stand(at && at.dim === d.key ? at : null);
      $("ui").hidden = false; showTime(); showSettings(); showCut();
      setTimeout(function () { say(matchMedia("(pointer: coarse)").matches ? T.hint : T.hintKeys); }, 900);
      progress(1);
    });
  }).catch(function (e) { console.error(e); if (world === w) fail(e.message); });
}
function fail(why) { dim = null; $("ui").hidden = true; cover_(T.failed, why === "noJar" ? T.noJar : String(why || ""), false, T.back); }
function openDim(d) {
  clearWorld(); dim = d; $("bMap").hidden = !!d.level; $("bPlay").hidden = !world.server; dirty = true; deep = 0; below = false; opt.autoCaves = false; opt.caves = false; before = null; $("bTop").classList.remove("on"); flight = null; stopFilm();
  world.dims.forEach(function (o) { o.button.classList.toggle("on", o === d); });
  workers.forEach(function (w) { w.postMessage({ type: "dim", sky: d.kind === 0 || d.kind === 3 }); });
  var c = $("cut"); c.min = d.kind === 0 ? -60 : 1; c.max = d.kind === 0 ? 321 : d.kind === 1 ? 128 : 257;
  // The Nether has a roof: it starts sliced open
  opt.cut = d.kind === 1 ? 100 : 9999; c.value = d.kind === 1 ? 100 : c.max; showCut();
}
function stand(at) {
  cam.vx = cam.vy = cam.vz = 0;
  if (at) { cam.yaw = 0.6; cam.pitch = 0.5; cam.x = at.x + Math.sin(0.6) * 30; cam.z = at.z - Math.cos(0.6) * 30; cam.y = Math.max(at.y, dim.kind === 0 ? 62 : 0) + 24; return; }
  // Nobody was here: over the middle of what is saved
  var best = dim.set.has("0,0") ? "0,0" : dim.set.has("-1,-1") ? "-1,-1" : dim.set.values().next().value, p = best.split(",");
  cam.x = p[0] * 512 + (best === "0,0" ? 0 : best === "-1,-1" ? 500 : 256); cam.z = p[1] * 512 + (best === "0,0" ? 0 : best === "-1,-1" ? 500 : 256);
  cam.y = dim.kind === 0 ? 120 : dim.kind === 1 ? 118 : 100; cam.yaw = 0.6; cam.pitch = 0.5;
}
var single = false;
function begin() {
  document.querySelectorAll("[data-t]").forEach(function (e) { e.textContent = T[e.dataset.t]; });
  if (!gl) { cover_(T.failed, "WebGL 2", false, T.back); return; }
  try { var kept = JSON.parse(localStorage.getItem("worldview") || "{}"); ["near", "far", "speed"].forEach(function (k) { if (typeof kept[k] === "number") opt[k] = kept[k]; }); setBright(kept.bright === true); } catch (e) { /* defaults */ }
  json(api("worlds", { lang: new URLSearchParams(location.search).get("lang") || "en" })).then(function (r) {
    T = TEXT[(r.lang || "en").slice(0, 2)] || TEXT.en; worlds = r.worlds; keep = r.keep || null; if (T === TEXT.ar) document.documentElement.lang = "ar";
    document.querySelectorAll("[data-t]").forEach(function (e) { e.textContent = T[e.dataset.t]; });
    setupGL();
    return startWorkers();
  }).then(function () {
    requestAnimationFrame(frame);
    var want = new URLSearchParams(location.search).get("world"), w = worlds.filter(function (w) { return w.id === want; })[0];
    if (w) { single = !new URLSearchParams(location.search).get("list"); open(w); } else chooser();
  }).catch(function (e) { console.error(e); fail(e.message); });
}
canvas.addEventListener("webglcontextlost", function (e) { e.preventDefault(); location.reload(); });
window.worldview = { made: made, bench: function (n) {
  var b = new Uint8Array(4), t = performance.now();
  for (var i = 0; i < n; i++) { gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, canvas.width, canvas.height); gl.clear(gl.DEPTH_BUFFER_BIT); view = matrices(canvas.width, canvas.height); scene(view, light(), false); gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, b); }
  return [(performance.now() - t) / n, canvas.width, canvas.height, stats.draws, stats.quads];
}, get assets() { return assets; }, cam: cam, opt: opt, stats: stats, near: near, tiles: tiles, workers: workers, get fps() { return fps; }, get scale() { return scale; }, get left() { return [wanted - built, farOrder.length]; }, pad: function (p) { appPad = p && { axes: p[0], buttons: p[1].map(function (v) { return { value: v }; }) }; if (!p) was = []; }, saved: function (ok) { say(ok ? T.saved : T.notSaved); }, setTime: function (t) { time = t; showTime(); }, pick: pickAt, rebuild: rebuild, keeps: function (k) { keep = k; var box = document.querySelector(".keep"); if (box) box.replaceWith(keeper()); }, forgot: function (id, gone) { if (gone) worlds = worlds.filter(function (w) { return w.id !== id; }); if (!world) chooser(); }, get anims() { return anims.length; }, back: goBack };
begin();
})();
