/* Crystall World Viewer, the worker: reads Minecraft's chunk data and turns it into quads.
   Everything it knows about blocks (shapes, textures, biomes) comes from the game files on the device. */
"use strict";

/* ---------- inflate (zlib and raw deflate) ---------- */
var LBASE = new Uint16Array([3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258,0,0]);
var LEXT = new Uint8Array([0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0,0,0]);
var DBASE = new Uint16Array([1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577,0,0]);
var DEXT = new Uint8Array([0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13,0,0]);
var CLORD = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15];
var infOut = new Uint8Array(1 << 20);
var tabL = new Uint16Array(32768), tabD = new Uint16Array(32768), tabC = new Uint16Array(128);

// Table of (symbol << 4 | length), looked up with the next bits; returns how many bits
function huff(lens, from, n, tab) {
  var count = new Uint16Array(16), next = new Uint16Array(16), i, max = 0;
  for (i = 0; i < n; i++) count[lens[from + i]]++;
  count[0] = 0;
  for (i = 15; i > 0; i--) if (count[i]) { max = i; break; }
  if (!max) { tab[0] = tab[1] = 0; return 1; }
  var code = 0;
  for (i = 1; i <= 15; i++) { code = (code + count[i - 1]) << 1; next[i] = code; }
  var size = 1 << max;
  tab.fill(0, 0, size);
  for (i = 0; i < n; i++) {
    var l = lens[from + i];
    if (!l) continue;
    var c = next[l]++, r = 0;
    for (var b = 0; b < l; b++) { r = (r << 1) | (c & 1); c >>= 1; }
    for (var step = 1 << l, v = (i << 4) | l; r < size; r += step) tab[r] = v;
  }
  return max;
}

var fixedLens = null;
function inflate(src, pos, end) {
  var bits = 0, nb = 0, op = 0, out = infOut, last = 0;
  while (!last) {
    while (nb < 3) { bits |= src[pos++] << nb; nb += 8; }
    last = bits & 1;
    var type = (bits >> 1) & 3;
    bits >>>= 3; nb -= 3;
    if (type === 0) {
      pos -= nb >> 3; bits = 0; nb = 0;
      var len = src[pos] | src[pos + 1] << 8; pos += 4;
      while (op + len > out.length) { var g = new Uint8Array(out.length * 2); g.set(out); infOut = out = g; }
      out.set(src.subarray(pos, pos + len), op); op += len; pos += len;
      continue;
    }
    var ml, md;
    if (type === 1) {
      if (!fixedLens) {
        fixedLens = new Uint8Array(320);
        fixedLens.fill(8, 0, 144); fixedLens.fill(9, 144, 256); fixedLens.fill(7, 256, 280); fixedLens.fill(8, 280, 288); fixedLens.fill(5, 288, 320);
      }
      ml = huff(fixedLens, 0, 288, tabL); md = huff(fixedLens, 288, 32, tabD);
    } else if (type === 2) {
      while (nb < 14) { bits |= src[pos++] << nb; nb += 8; }
      var hl = (bits & 31) + 257, hd = ((bits >> 5) & 31) + 1, hc = ((bits >> 10) & 15) + 4;
      bits >>>= 14; nb -= 14;
      var cl = new Uint8Array(19), lens = new Uint8Array(hl + hd), i;
      for (i = 0; i < hc; i++) {
        while (nb < 3) { bits |= src[pos++] << nb; nb += 8; }
        cl[CLORD[i]] = bits & 7; bits >>>= 3; nb -= 3;
      }
      var mc = huff(cl, 0, 19, tabC);
      for (i = 0; i < hl + hd;) {
        while (nb < 14) { bits |= src[pos++] << nb; nb += 8; }
        var e = tabC[bits & ((1 << mc) - 1)], s = e >> 4;
        bits >>>= e & 15; nb -= e & 15;
        if (!(e & 15)) throw new Error("bad code lengths");
        if (s < 16) { lens[i++] = s; continue; }
        var rep, val = 0;
        if (s === 16) { val = lens[i - 1]; rep = 3 + (bits & 3); bits >>>= 2; nb -= 2; }
        else if (s === 17) { rep = 3 + (bits & 7); bits >>>= 3; nb -= 3; }
        else { rep = 11 + (bits & 127); bits >>>= 7; nb -= 7; }
        while (rep--) lens[i++] = val;
      }
      ml = huff(lens, 0, hl, tabL); md = huff(lens, hl, hd, tabD);
    } else throw new Error("bad deflate block");
    var maskL = (1 << ml) - 1, maskD = (1 << md) - 1, limit = out.length - 260;
    for (;;) {
      if (op > limit) { var g2 = new Uint8Array(out.length * 2); g2.set(out); infOut = out = g2; limit = out.length - 260; }
      while (nb < 15) { bits |= src[pos++] << nb; nb += 8; }
      var en = tabL[bits & maskL], sym = en >> 4;
      bits >>>= en & 15; nb -= en & 15;
      if (sym < 256) {
        if (!(en & 15) || pos > end + 8) throw new Error("bad data");
        out[op++] = sym;
        continue;
      }
      if (sym === 256) break;
      sym -= 257;
      var x = LEXT[sym];
      while (nb < x) { bits |= src[pos++] << nb; nb += 8; }
      var ln = LBASE[sym] + (bits & ((1 << x) - 1));
      bits >>>= x; nb -= x;
      while (nb < 15) { bits |= src[pos++] << nb; nb += 8; }
      var de = tabD[bits & maskD], ds = de >> 4;
      bits >>>= de & 15; nb -= de & 15;
      x = DEXT[ds];
      while (nb < x) { bits |= src[pos++] << nb; nb += 8; }
      var from = op - DBASE[ds] - (bits & ((1 << x) - 1));
      bits >>>= x; nb -= x;
      if (from < 0) throw new Error("bad distance");
      for (var stop = op + ln; op < stop;) out[op++] = out[from++];
    }
  }
  return out.subarray(0, op);
}

// Minecraft's "lz4" region compression: LZ4 blocks as lz4-java frames them
function unlz4(src) {
  var out = new Uint8Array(1 << 20), op = 0, p = 0;
  while (p + 21 <= src.length) {
    var method = src[p + 8] & 0xf0;
    var clen = src[p + 9] | src[p + 10] << 8 | src[p + 11] << 16 | src[p + 12] << 24;
    var dlen = src[p + 13] | src[p + 14] << 8 | src[p + 15] << 16 | src[p + 16] << 24;
    p += 21;
    if (!dlen) break;
    while (op + dlen > out.length) { var g = new Uint8Array(out.length * 2); g.set(out); out = g; }
    if (method === 0x10) out.set(src.subarray(p, p + clen), op), op += dlen;
    else {
      var i = p, end = p + clen;
      while (i < end) {
        var t = src[i++], n = t >> 4, b;
        if (n === 15) do { b = src[i++]; n += b; } while (b === 255);
        while (n--) out[op++] = src[i++];
        if (i >= end) break;
        var from = op - (src[i] | src[i + 1] << 8); i += 2;
        n = (t & 15) + 4;
        if ((t & 15) === 15) do { b = src[i++]; n += b; } while (b === 255);
        while (n--) out[op++] = out[from++];
      }
    }
    p += clen;
  }
  return out.subarray(0, op);
}

/* ---------- NBT: only what a picture of the world needs ---------- */
var WANT = { Level: 1, sections: 1, Sections: 1, Y: 1, block_states: 1, palette: 1, data: 1, Palette: 1, BlockStates: 1, biomes: 1, Biomes: 1,
  BlockLight: 1, SkyLight: 1, DataVersion: 1, Status: 1, Name: 1, Properties: 1, yPos: 1, isLightOn: 1,
  Blocks: 1, Data: 1, Add: 1 }; // the last three: before 1.13
var SIZES = [0, 1, 2, 4, 8, 4, 8];
var nb, nv, np, decoder = new TextDecoder();
function utf(p, n) {
  var s = "";
  for (var i = 0; i < n; i++) {
    if (nb[p + i] > 127) return decoder.decode(nb.slice(p, p + n));
    s += String.fromCharCode(nb[p + i]);
  }
  return s;
}
function nskip(t) {
  if (t < 7) { np += SIZES[t]; return; }
  var n, i;
  if (t === 8) { np += 2 + (nb[np] << 8 | nb[np + 1]); return; }
  if (t === 10) {
    while ((t = nb[np++]) !== 0) { np += 2 + (nb[np] << 8 | nb[np + 1]); nskip(t); }
    return;
  }
  if (t === 9) {
    t = nb[np]; n = nv.getInt32(np + 1); np += 5;
    if (t < 7) np += n * SIZES[t]; else for (i = 0; i < n; i++) nskip(t);
    return;
  }
  n = nv.getInt32(np);
  np += 4 + n * (t === 7 ? 1 : t === 11 ? 4 : 8);
}
function nread(t, all) {
  var v, n, i;
  switch (t) {
    case 1: return nv.getInt8(np++);
    case 2: v = nv.getInt16(np); np += 2; return v;
    case 3: v = nv.getInt32(np); np += 4; return v;
    case 4: v = nv.getInt32(np) * 4294967296 + nv.getUint32(np + 4); np += 8; return v;
    case 5: v = nv.getFloat32(np); np += 4; return v;
    case 6: v = nv.getFloat64(np); np += 8; return v;
    case 8: n = nb[np] << 8 | nb[np + 1]; v = utf(np + 2, n); np += 2 + n; return v;
    case 9:
      t = nb[np]; n = nv.getInt32(np + 1); np += 5; v = new Array(Math.max(0, n));
      for (i = 0; i < n; i++) v[i] = nread(t, all);
      return v;
    case 10:
      v = {};
      while ((t = nb[np++]) !== 0) {
        n = nb[np] << 8 | nb[np + 1];
        var name = utf(np + 2, n);
        np += 2 + n;
        if (all || WANT[name]) v[name] = nread(t, all || name === "Properties"); else nskip(t);
      }
      return v;
    default: // the arrays: where they are
      n = nv.getInt32(np); v = { at: np + 4, n: n, bytes: t === 7 };
      np += 4 + n * (t === 7 ? 1 : t === 11 ? 4 : 8);
      return v;
  }
}
function parseNBT(bytes, all) {
  nb = bytes; nv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength); np = 0;
  if (nb[np++] !== 10) throw new Error("not NBT");
  np += 2 + (nb[np] << 8 | nb[np + 1]);
  return nread(10, all);
}

/* ---------- block models, from the game's own files ---------- */
var A = null;            // assets: {states, models, layers, cls, avg, biomes, grass, foliage, dry}
var modelCache = {};
var DIRS = { down: 0, up: 1, north: 2, south: 3, west: 4, east: 5 };
var DX = [0, 0, 0, 0, -1, 1], DY = [-1, 1, 0, 0, 0, 0], DZ = [0, 0, -1, 1, 0, 0];
// Corners of each face (0: from, 1: to), in Minecraft's order
var CORNERS = [
  [[0,0,1],[0,0,0],[1,0,0],[1,0,1]], [[0,1,0],[0,1,1],[1,1,1],[1,1,0]],
  [[1,1,0],[1,0,0],[0,0,0],[0,1,0]], [[0,1,1],[0,0,1],[1,0,1],[1,1,1]],
  [[0,1,0],[0,0,0],[0,0,1],[0,1,1]], [[1,1,1],[1,0,1],[1,0,0],[1,1,0]]
];
function cleanId(s) { return s.indexOf("minecraft:") === 0 ? s.slice(10) : s; }

function resolveModel(name, depth) {
  name = cleanId(name);
  if (modelCache[name]) return modelCache[name];
  var raw = A.models[name], out = { textures: {}, elements: null, ao: true };
  if (raw && (depth || 0) < 12) {
    if (typeof raw === "string") raw = JSON.parse(raw);
    if (raw.parent) {
      var p = resolveModel(raw.parent, (depth || 0) + 1);
      for (var k in p.textures) out.textures[k] = p.textures[k];
      out.elements = p.elements; out.ao = p.ao;
    }
    for (var t in raw.textures || {}) {
      var v = raw.textures[t];
      out.textures[t] = typeof v === "string" ? v : v.sprite || "";
    }
    if (raw.elements) out.elements = raw.elements;
    if (raw.ambientocclusion === false) out.ao = false;
  }
  return modelCache[name] = out;
}
function textureLayer(model, ref) {
  for (var i = 0; i < 10 && ref && ref[0] === "#"; i++) ref = model.textures[ref.slice(1)];
  if (!ref) return 0;
  var l = A.layers[cleanId(ref)];
  return l === undefined ? 0 : l;
}
function rotPoint(p, axis, deg, o) {
  var a = deg * Math.PI / 180, c = Math.cos(a), s = Math.sin(a), x = p[0] - o[0], y = p[1] - o[1], z = p[2] - o[2];
  if (Math.abs(c) < 1e-9) c = 0; if (Math.abs(s) < 1e-9) s = 0;
  if (axis === "x") return [p[0], o[1] + y * c - z * s, o[2] + y * s + z * c];
  if (axis === "y") return [o[0] + x * c + z * s, p[1], o[2] - x * s + z * c];
  return [o[0] + x * c - y * s, o[1] + x * s + y * c, p[2]];
}
var MID = [0.5, 0.5, 0.5];
function turnDir(d, v) {
  if (d < 0 || (!v.x && !v.y && !v.z)) return d;
  var p = [0.5 + DX[d], 0.5 + DY[d], 0.5 + DZ[d]];
  if (v.z) p = rotPoint(p, "z", -v.z, MID);
  if (v.x) p = rotPoint(p, "x", -v.x, MID);
  if (v.y) p = rotPoint(p, "y", -v.y, MID);
  for (var i = 0; i < 6; i++) if (Math.abs(p[0] - 0.5 - DX[i]) + Math.abs(p[1] - 0.5 - DY[i]) + Math.abs(p[2] - 0.5 - DZ[i]) < 0.1) return i;
  return d;
}
function lockUV(d, p) {
  switch (d) {
    case 0: return [p[0], 1 - p[2]];
    case 1: return [p[0], p[2]];
    case 2: return [1 - p[0], 1 - p[1]];
    case 3: return [p[0], 1 - p[1]];
    case 4: return [p[2], 1 - p[1]];
    default: return [1 - p[2], 1 - p[1]];
  }
}
// One model, turned as the blockstate says -> quads {p: 4 corners, uv, layer, cull, dir, tint, shade}
function bakeModel(v, out) {
  var m = v.elements ? v : resolveModel(v.model);
  if (v.elements) m = { elements: v.elements, textures: v.textures || {} };
  (m.elements || []).forEach(function (e) {
    var f = e.from, t = e.to;
    for (var name in e.faces) {
      var face = e.faces[name], d = DIRS[name];
      if (d === undefined) continue;
      var uv = face.uv;
      if (!uv) {
        if (d === 0) uv = [f[0], 16 - t[2], t[0], 16 - f[2]];
        else if (d === 1) uv = [f[0], f[2], t[0], t[2]];
        else if (d === 2) uv = [16 - t[0], 16 - t[1], 16 - f[0], 16 - f[1]];
        else if (d === 3) uv = [f[0], 16 - t[1], t[0], 16 - f[1]];
        else if (d === 4) uv = [f[2], 16 - t[1], t[2], 16 - f[1]];
        else uv = [16 - t[2], 16 - t[1], 16 - f[2], 16 - f[1]];
      }
      var turn = ((face.rotation || 0) / 90) & 3, ps = [], us = [], nd = turnDir(d, v), slanted = false;
      for (var i = 0; i < 4; i++) {
        var c = CORNERS[d][i], j = (i + turn) & 3;
        var p = [(c[0] ? t[0] : f[0]) / 16, (c[1] ? t[1] : f[1]) / 16, (c[2] ? t[2] : f[2]) / 16];
        var r = e.rotation;
        if (r) {
          var o = [r.origin[0] / 16, r.origin[1] / 16, r.origin[2] / 16];
          if (r.axis) {
            if (r.angle) {
              slanted = true;
              if (r.rescale) {
                var k = 1 / Math.max(Math.abs(Math.cos(r.angle * Math.PI / 180)), Math.abs(Math.sin(r.angle * Math.PI / 180)));
                for (var q = 0; q < 3; q++) if ("xyz"[q] !== r.axis) p[q] = o[q] + (p[q] - o[q]) * k;
              }
              p = rotPoint(p, r.axis, r.angle, o);
            }
          } else ["x", "y", "z"].forEach(function (ax) { if (r[ax]) { slanted = true; p = rotPoint(p, ax, r[ax], o); } });
        }
        if (v.z) p = rotPoint(p, "z", -v.z, MID);
        if (v.x) p = rotPoint(p, "x", -v.x, MID);
        if (v.y) p = rotPoint(p, "y", -v.y, MID);
        ps.push(p);
        us.push([(j < 2 ? uv[0] : uv[2]) / 16, (j === 0 || j === 3 ? uv[1] : uv[3]) / 16]);
      }
      if (v.uvlock && !slanted) us = ps.map(function (p) { return lockUV(nd, p); });
      out.push({ p: ps, uv: us, layer: textureLayer(m, face.texture), cull: face.cullface ? turnDir(DIRS[cleanId(face.cullface)] === undefined ? -1 : DIRS[face.cullface], v) : -1,
        dir: nd, tint: face.tintindex !== undefined && face.tintindex >= 0, shade: e.shade !== false && !slanted });
    }
  });
}

/* Blocks the game draws with code instead of a model file: close stand-ins from its block textures */
function box(from, to, tex, only) {
  var faces = {};
  (only || ["down", "up", "north", "south", "west", "east"]).forEach(function (f) { faces[f] = { texture: typeof tex === "string" ? tex : tex[f] || tex.all }; });
  return { from: from, to: to, faces: faces };
}
var FACING = { north: 0, east: 90, south: 180, west: 270 };
function standIn(name, props) {
  var y = FACING[props.facing] || 0, m, wood, els;
  if (/chest$/.test(name)) {
    var kind = A.layers["crystall/" + name + "_front"] !== undefined ? name : /copper/.test(name) ? "copper_chest" : "chest";
    if (A.layers["crystall/" + kind + "_front"] === undefined) return [{ elements: [box([1,0,1],[15,14,15],"block/oak_planks")] }];
    var a = props.type === "right" ? 0 : 1, b = props.type === "left" ? 16 : 15;
    var t = { all: "crystall/" + kind + "_side", north: "crystall/" + kind + "_front", up: "crystall/" + kind + "_top", down: "crystall/" + kind + "_top" };
    return [{ elements: [box([a,0,1],[b,14,15],t), box([props.type === "right" ? 0 : 7,7,0],[props.type === "left" ? 16 : 9,11,1],"block/iron_block")], y: y }];
  }
  if ((m = /^(.*)_bed$/.exec(name))) {
    var wool = "block/" + m[1] + "_wool", head = props.part === "head";
    els = [box([0,3,0],[16,9,16],{ all: wool, down: "block/oak_planks" })];
    if (head) els.push(box([1,8,1],[15,10,7],"block/white_wool"), box([0,0,0],[3,3,3],"block/oak_planks"), box([13,0,0],[16,3,3],"block/oak_planks"));
    else els.push(box([0,0,13],[3,3,16],"block/oak_planks"), box([13,0,13],[16,3,16],"block/oak_planks"));
    return [{ elements: els, y: y }];
  }
  if ((m = /^(.*?)_(wall_hanging|hanging|wall)?_?sign$/.exec(name))) {
    wood = "block/" + m[1] + "_planks";
    if (A.layers[wood] === undefined) wood = "block/oak_planks";
    var turn = props.rotation !== undefined ? Math.round(props.rotation / 4) * 90 % 360 : y;
    if (m[2] === "wall") return [{ elements: [box([0,4.5,14],[16,12.5,16],wood)], y: y }];
    if (m[2]) return [{ elements: [box([1,0,7],[15,10,9],wood), box([2,10,7.5],[3,16,8.5],"block/iron_block"), box([13,10,7.5],[14,16,8.5],"block/iron_block")], y: turn }];
    return [{ elements: [box([0,8,7],[16,16,9],wood), box([7,0,7],[9,8,9],wood)], y: turn }];
  }
  if ((m = /^(.*?)_(wall_)?banner$/.exec(name))) {
    var cloth = "block/" + m[1] + "_wool";
    if (m[2]) return [{ elements: [box([1,-12,14],[15,14,15],cloth)], y: y }];
    return [{ elements: [box([1,4,6],[15,28,7],cloth), box([7,0,7],[9,28,9],"block/oak_planks")], y: Math.round((props.rotation || 0) / 4) * 90 % 360 }];
  }
  if (/_(skull|head)$/.test(name)) {
    var skin = /creeper/.test(name) ? "block/lime_wool" : /zombie/.test(name) ? "block/green_terracotta" : /dragon/.test(name) ? "block/black_concrete"
      : /wither/.test(name) ? "block/coal_block" : /piglin/.test(name) ? "block/pink_terracotta" : /player/.test(name) ? "block/terracotta" : "block/bone_block_side";
    return [/wall/.test(name) ? { elements: [box([4,4,8],[12,12,16],skin)], y: y } : { elements: [box([4,0,4],[12,8,12],skin)] }];
  }
  if (/shulker_box$/.test(name)) return [{ elements: [box([0,0,0],[16,16,16],"block/" + name)] }];
  if (name === "decorated_pot") return [{ elements: [box([1,0,1],[15,16,15],"block/terracotta"), box([4,16,4],[12,19,12],"block/terracotta")] }];
  if (name === "conduit") return [{ elements: [box([5,5,5],[11,11,11],"block/prismarine_bricks")] }];
  if (name === "end_portal") return [{ elements: [box([0,6,0],[16,12,16],"block/black_concrete",["up","down"])] }];
  if (name === "end_gateway") return [{ elements: [box([0,0,0],[16,16,16],"block/black_concrete")] }];
  return null;
}

/* ---------- block states ---------- */
var stateIds = Object.create(null), S = [null], N = 1;
// Looked at for every block, so flat arrays: what covers its neighbours' faces, is a full solid cube, fluid, ...
var sFace = new Uint8Array(65536), sSolid = new Uint8Array(65536), sKind = new Uint8Array(65536), sFluid = new Uint8Array(65536), sLevel = new Uint8Array(65536);
var sSelf = new Uint8Array(65536), sOre = new Uint8Array(65536), sPlant = new Uint8Array(65536), sGlow = new Uint8Array(65536);
var sTree = new Uint8Array(65536); // 1: leaves, 2: logs
var sTop = new Int32Array(65536), sSide = new Int32Array(65536), sTintKind = new Uint8Array(65536);
var KIND_NONE = 0, KIND_CUBE = 1, KIND_MODEL = 2;
var T_NONE = 0, T_GRASS = 1, T_FOLIAGE = 2, T_WATER = 3, T_DRY = 4, T_CONST = 5;

var ORES = /(_ore$|^ancient_debris$|^spawner$|^trial_spawner$|^vault$|chest$|^barrel$|shulker_box$|^end_portal_frame$|^budding_amethyst$|^raw_\w+_block$)/;
var PLANT = /(^short_grass|^grass$|^tall_grass|fern|flower|tulip|poppy|dandelion|orchid|allium|bluet|daisy|lily_of|sapling|mushroom$|bush$|roots$|sprouts|vine|seagrass|kelp|snow$|torch|carpet|petals|leaf_litter|litter|sugar_cane|rail$|wire$|_wall_sign|button|lever|wheat|carrots|potatoes|beetroots|rose|cobweb|moss_carpet|pressure_plate|hanging|pointed|cluster|_bud$)/;
var WAVES = /(leaves|^short_grass|^grass$|tall_grass|fern|flower|tulip|poppy|dandelion|orchid|allium|bluet|daisy|lily_of|sapling|bush$|vine|seagrass|kelp|sugar_cane|wheat|carrots|potatoes|beetroots|rose|petals|eyeblossom)/;

function matches(when, props) {
  if (when.OR) return when.OR.some(function (w) { return matches(w, props); });
  if (when.AND) return when.AND.every(function (w) { return matches(w, props); });
  for (var k in when) {
    var have = props[k] === undefined ? "" : String(props[k]), want = String(when[k]), not = want[0] === "!";
    if (not) want = want.slice(1);
    if ((want.split("|").indexOf(have) >= 0) === not) return false;
  }
  return true;
}
function pick(v) { return Array.isArray(v) ? v[0] : v; }
function variantsFor(name, props) {
  var raw = A.states[name];
  if (!raw) return null;
  if (typeof raw === "string") raw = A.states[name] = JSON.parse(raw);
  // Until 1.15 a wall only said whether it goes on; low or tall came with 1.16
  if (/_wall$/.test(name) && raw.multipart && (props.north === "true" || props.north === "false") && JSON.stringify(raw).indexOf('"low"') > 0) {
    props = { up: props.up, north: props.north === "true" ? "low" : "none", east: props.east === "true" ? "low" : "none", south: props.south === "true" ? "low" : "none", west: props.west === "true" ? "low" : "none" };
  }
  if (raw.multipart) return raw.multipart.filter(function (p) { return !p.when || matches(p.when, props); }).map(function (p) { return pick(p.apply); });
  for (var key in raw.variants) {
    var ok = !key || key === "normal" || key.split(",").every(function (kv) {
      var i = kv.indexOf("=");
      return String(props[kv.slice(0, i)]) === kv.slice(i + 1);
    });
    if (ok) return [pick(raw.variants[key])];
  }
  return null;
}

/* Quad templates: shape, picture and turn of one face, shared by every block that has it. They live in a texture. */
var tplBase = 0, tplNext = 0, tplMax = 0, tplMap = new Map(), tplFresh = [], TPL = [];
function template(q, wave, cube, glow) {
  var key = q.layer + "|" + q.dir + "|" + (q.shade ? 1 : 0) + "|" + wave + "|" + glow, i;
  for (i = 0; i < 4; i++) key += "|" + Math.round(q.p[i][0] * 256) + "," + Math.round(q.p[i][1] * 256) + "," + Math.round(q.p[i][2] * 256) + "," + Math.round(q.uv[i][0] * 256) + "," + Math.round(q.uv[i][1] * 256);
  var id = tplMap.get(key);
  if (id !== undefined) {
    if (cube && !TPL[id]) TPL[id] = aroundCorners(q); // made for a slab or the like at first
    return id;
  }
  if (tplNext >= tplMax) return tplBase;
  id = tplNext++;
  tplMap.set(key, id);
  // How the picture runs along the two directions a merged face grows in
  var axisA = q.dir > 3 ? 2 : 0, axisB = q.dir < 2 ? 2 : 1, grad = [0, 0, 0, 0];
  for (i = 0; i < 4; i++) {
    var a = q.p[i], b = q.p[(i + 1) & 3], du = Math.round(q.uv[(i + 1) & 3][0] - q.uv[i][0]), dv = Math.round(q.uv[(i + 1) & 3][1] - q.uv[i][1]);
    if (b[axisA] - a[axisA] > 0.9) { grad[0] = du; grad[1] = dv; }
    if (b[axisB] - a[axisB] > 0.9) { grad[2] = du; grad[3] = dv; }
  }
  for (i = 0; i < 4; i++) {
    tplFresh.push(q.p[i][0], q.p[i][1], q.p[i][2], Math.round(Math.max(0, Math.min(1, q.uv[i][0])) * 2048) * 4096 + Math.round(Math.max(0, Math.min(1, q.uv[i][1])) * 2048));
  }
  tplFresh.push(q.layer, q.dir + (q.shade ? 0 : 8) + (wave ? 16 : 0) + (glow ? 32 : 0), (grad[0] + 1) + (grad[1] + 1) * 3 + (grad[2] + 1) * 9 + (grad[3] + 1) * 27, 0);
  TPL[id] = cube ? aroundCorners(q) : null;
  return id;
}
// For the soft corners of a full cube: the three cells around each corner, as steps in the padded volume
function aroundCorners(q) {
  var info = new Int32Array(12);
  for (var i = 0; i < 4; i++) {
    var o = [q.p[i][0] > 0.5 ? 1 : -1, q.p[i][2] > 0.5 ? 18 : -18, q.p[i][1] > 0.5 ? 324 : -324];
    var s = q.dir < 2 ? [o[0], o[1]] : q.dir < 4 ? [o[0], o[2]] : [o[1], o[2]];
    info[i * 3] = s[0]; info[i * 3 + 1] = s[1]; info[i * 3 + 2] = s[0] + s[1];
  }
  return info;
}

var CONST_TINT = { spruce_leaves: 0x619961, birch_leaves: 0x80a755, lily_pad: 0x208030, attached_melon_stem: 0xe0c71c, attached_pumpkin_stem: 0xe0c71c, melon_stem: 0x80c020, pumpkin_stem: 0x80c020 };
function tintKind(name, props, st) {
  if (CONST_TINT[name] !== undefined) { st.tint = CONST_TINT[name]; return T_CONST; }
  if (name === "redstone_wire") { var pw = (props.power || 0) / 15; st.tint = (Math.round((pw * 0.6 + (pw > 0 ? 0.4 : 0.3)) * 255) << 16) | (Math.round(Math.max(0, pw * pw * 0.7 - 0.5) * 255) << 8); return T_CONST; }
  if (name === "leaf_litter") return T_DRY;
  if (/leaves$|^vine$/.test(name)) return T_FOLIAGE;
  if (/water/.test(name)) return T_WATER;
  return T_GRASS;
}

function stateFor(name, props) {
  name = cleanId(name);
  var key = name, k;
  if (props) for (k in props) key += "," + k + "=" + props[k];
  var id = stateIds[key];
  if (id !== undefined) return id;
  if (name === "air" || name === "cave_air" || name === "void_air" || name === "light" || name === "structure_void" || name === "barrier" || name === "moving_piston") return stateIds[key] = 0;
  id = stateIds[key] = N++;
  props = props || {};
  var st = S[id] = { name: name, props: props, faces: null, quads: null, tint: 0xffffff }, quads = [];
  sTop[id] = sSide[id] = 0x808080;
  sOre[id] = ORES.test(name) ? 1 : 0;
  sPlant[id] = PLANT.test(name) ? 1 : 0;
  sTree[id] = /leaves$|^mangrove_roots$|wart_block$|mushroom_block$/.test(name) ? 1 : /(_log|_wood|_stem|^mushroom_stem|^bee_nest)$/.test(name) ? 2 : 0;
  sTintKind[id] = tintKind(name, props, st);
  if (name === "water" || name === "bubble_column" || name === "kelp" || name === "kelp_plant" || name === "seagrass" || name === "tall_seagrass" || props.waterlogged === "true") sFluid[id] = 1;
  if (name === "lava") sFluid[id] = 2;
  sLevel[id] = (name === "water" || name === "lava") ? Number(props.level || 0) : 0;
  if (name === "water" || name === "lava" || name === "bubble_column") {
    sTop[id] = sSide[id] = name === "lava" ? 0xe0621a : 0x3f76e4;
    return id;
  }
  try {
    (standIn(name, props) || variantsFor(knownName(name, props), props) || []).forEach(function (v) { if (v) bakeModel(v, quads); });
  } catch (e) { quads = []; }
  if (!quads.length) return id;
  var wave = WAVES.test(name) ? 1 : 0;
  var glow = /^(sea_lantern|glowstone|shroomlight|lava|magma_block|jack_o_lantern|ochre_froglight|verdant_froglight|pearlescent_froglight|beacon|fire|soul_fire|end_rod)$|torch$|lantern$/.test(name) ||
    (props.lit === "true" && /lamp|furnace|smoker|campfire|candle|bulb/.test(name)) ? 1 : 0;
  sGlow[id] = glow;
  // Which sides are covered completely by something you can't see through
  var full = 0, cubeFaces = [null, null, null, null, null, null], extra = false;
  quads.forEach(function (q) {
    var d = q.dir, ax = d < 2 ? 1 : d < 4 ? 2 : 0, edge = d & 1, lo = [9, 9, 9], hi = [-9, -9, -9], onEdge = true;
    q.p.forEach(function (p) {
      for (var i = 0; i < 3; i++) { lo[i] = Math.min(lo[i], p[i]); hi[i] = Math.max(hi[i], p[i]); }
      if (Math.abs(p[ax] - edge) > 0.001) onEdge = false;
    });
    var whole = onEdge;
    for (var i = 0; i < 3; i++) if (i !== ax && (lo[i] > 0.001 || hi[i] < 0.999)) whole = false;
    if (whole && A.cls[q.layer] === 0) full |= 1 << d;
    if (whole && !cubeFaces[d]) cubeFaces[d] = q; else extra = true;
  });
  sFace[id] = full;
  sSolid[id] = full === 63 ? 1 : 0;
  var isCube = !extra && cubeFaces.every(function (q) { return q; });
  sSelf[id] = isCube && full !== 63 ? 1 : 0; // glass, leaves, ice: no faces between two of the same
  var top = null, side = null;
  function entry(q) {
    var c = A.avg[q.layer], e = { t: template(q, wave, isCube, glow), cls: A.cls[q.layer], cull: q.cull, tint: q.tint, dir: q.dir };
    if (q.dir === 1 && (!top || q.p[0][1] > top.y)) top = { c: c, tint: q.tint, y: q.p[0][1] };
    if (q.dir === 2 && !side) side = { c: c, tint: q.tint };
    return e;
  }
  if (isCube) { st.faces = cubeFaces.map(entry); sKind[id] = KIND_CUBE; }
  else { st.quads = quads.map(entry); sKind[id] = KIND_MODEL; }
  top = top || side || { c: A.avg[quads[0].layer], tint: quads[0].tint };
  side = side || top;
  // The sign bit says: this colour still wants the biome's tint
  sTop[id] = top.c | (top.tint ? 0x40000000 : 0);
  sSide[id] = side.c | (side.tint && !/grass_block/.test(name) ? 0x40000000 : 0);
  if (name === "grass_block" && props.snowy !== "true") sSide[id] = A.avg[A.layers["block/dirt"] || 0];
  return id;
}

/* ---------- biomes ---------- */
var biomeIds = Object.create(null), B = [];
// Climate and colours: up to 1.19 the game's files don't have them
var BIOMES = ("badlands:2.0,0.0,#90814d,#9e814d bamboo_jungle:0.95,0.9 basalt_deltas:2.0,0.0 beach:0.8,0.4 birch_forest:0.6,0.6 cherry_grove:0.5,0.8,#b6db61,#b6db61,#5db7ef cold_ocean:0.5,0.5,,,#3d57d6 " +
  "crimson_forest:2.0,0.0 dark_forest:0.7,0.8 deep_cold_ocean:0.5,0.5,,,#3d57d6 deep_dark:0.8,0.4 deep_frozen_ocean:0.5,0.5,,,#3938c9 deep_lukewarm_ocean:0.5,0.5,,,#45adf2 deep_ocean:0.5,0.5 " +
  "desert:2.0,0.0 dripstone_caves:0.8,0.4 end_barrens:0.5,0.5 end_highlands:0.5,0.5 end_midlands:0.5,0.5 eroded_badlands:2.0,0.0,#90814d,#9e814d flower_forest:0.7,0.8 forest:0.7,0.8 " +
  "frozen_ocean:0.0,0.5,,,#3938c9 frozen_peaks:-0.7,0.9 frozen_river:0.0,0.5,,,#3938c9 grove:-0.2,0.8 ice_spikes:0.0,0.5 jagged_peaks:-0.7,0.9 jungle:0.95,0.9 lukewarm_ocean:0.5,0.5,,,#45adf2 " +
  "lush_caves:0.5,0.5 mangrove_swamp:0.8,0.9,,#8db127,#3a7a6a meadow:0.5,0.8,,,#0e4ecf mushroom_fields:0.9,1.0 nether_wastes:2.0,0.0 ocean:0.5,0.5 old_growth_birch_forest:0.6,0.6 " +
  "old_growth_pine_taiga:0.3,0.8 old_growth_spruce_taiga:0.25,0.8 pale_garden:0.7,0.8,#778272,#878d76,#76889d plains:0.8,0.4 river:0.5,0.5 savanna:2.0,0.0 savanna_plateau:2.0,0.0 " +
  "small_end_islands:0.5,0.5 snowy_beach:0.05,0.3,,,#3d57d6 snowy_plains:0.0,0.5 snowy_slopes:-0.3,0.9 snowy_taiga:-0.5,0.4,,,#3d57d6 soul_sand_valley:2.0,0.0 sparse_jungle:0.95,0.8 " +
  "stony_peaks:1.0,0.3 stony_shore:0.2,0.3 sunflower_plains:0.8,0.4 swamp:0.8,0.9,,#6a7039,#617b64 taiga:0.25,0.8 the_end:0.5,0.5 the_void:0.5,0.5 warm_ocean:0.5,0.5,,,#43d5ee warped_forest:2.0,0.0 " +
  "windswept_forest:0.2,0.3 windswept_gravelly_hills:0.2,0.3 windswept_hills:0.2,0.3 windswept_savanna:2.0,0.0 wooded_badlands:2.0,0.0,#90814d,#9e814d").split(" ").reduce(function (o, s) {
    var p = s.split(":"), v = p[1].split(","), e = {};
    if (v[2]) e.grass_color = v[2]; if (v[3]) e.foliage_color = v[3]; if (v[4]) e.water_color = v[4];
    if (/^(swamp|dark_forest)$/.test(p[0])) e.grass_color_modifier = p[0];
    o[p[0]] = { temperature: Number(v[0]), downfall: Number(v[1]), effects: e }; return o; }, {});
function hex(v) { return typeof v === "string" ? parseInt(v.replace("#", ""), 16) : v; }
function biomeFor(name) {
  name = cleanId(String(name));
  if (biomeIds[name] !== undefined) return biomeIds[name];
  var raw = A.biomes[name] ? (typeof A.biomes[name] === "string" ? JSON.parse(A.biomes[name]) : A.biomes[name]) : BIOMES[name] || {}, e = raw.effects || {};
  var t = Math.max(0, Math.min(1, raw.temperature === undefined ? 0.8 : raw.temperature)), r = Math.max(0, Math.min(1, raw.downfall === undefined ? 0.4 : raw.downfall)) * t;
  function map(img, fallback) {
    if (!img) return fallback;
    var x = Math.floor((1 - t) * 255), y = Math.floor((1 - r) * 255), i = (y * 256 + x) * 4;
    return img[i] << 16 | img[i + 1] << 8 | img[i + 2];
  }
  var grass = e.grass_color !== undefined ? hex(e.grass_color) : map(A.grass, 0x91bd59);
  if (e.grass_color_modifier === "swamp") grass = 0x6a7039;
  if (e.grass_color_modifier === "dark_forest") grass = ((grass & 0xfefefe) + 0x28340a) >> 1;
  var b = { name: name, grass: grass, foliage: e.foliage_color !== undefined ? hex(e.foliage_color) : map(A.foliage, 0x77ab2f),
    dry: e.dry_foliage_color !== undefined ? hex(e.dry_foliage_color) : map(A.dry, 0xa37546), water: e.water_color !== undefined ? hex(e.water_color) : 0x3f76e4 };
  B.push(b);
  return biomeIds[name] = B.length - 1;
}

/* ---------- chunks ---------- */
var chunks = new Map(), sky = true;
function unpack(at, n, bits, count, spans, out, map) {
  var mask = (1 << bits) - 1, i = 0, l, b, hi, lo, v;
  if (!spans) {
    var per = (64 / bits) | 0;
    for (l = 0; l < n && i < count; l++) {
      hi = nv.getUint32(at + l * 8); lo = nv.getUint32(at + l * 8 + 4);
      for (var k = 0, sh = 0; k < per && i < count; k++, sh += bits) {
        if (sh + bits <= 32) v = (lo >>> sh) & mask;
        else if (sh >= 32) v = (hi >>> (sh - 32)) & mask;
        else v = ((lo >>> sh) | (hi << (32 - sh))) & mask;
        out[i++] = map[v];
      }
    }
    return;
  }
  // Before 1.16 a value could sit across two longs
  for (; i < count; i++) {
    b = i * bits; l = b >> 6; b &= 63; v = 0;
    for (var j = 0; j < bits; j++) {
      var bit = b + j, w = at + ((l + (bit >> 6)) << 3) + ((bit & 63) < 32 ? 4 : 0);
      v |= ((nv.getUint32(w) >>> (bit & 31)) & 1) << j;
    }
    out[i] = map[v];
  }
}
function decode(bytes, kind) {
  if (kind === 9) return classicChunk(bytes);
  var raw = kind === 3 ? bytes : kind === 4 ? unlz4(bytes) : kind === 1 ? inflate(bytes, gzipStart(bytes), bytes.length) : inflate(bytes, 2, bytes.length);
  var root = parseNBT(raw, false), lv = root.Level || root, list = lv.sections || lv.Sections || [];
  var status = String(lv.Status || "full");
  if (!/full|postprocessed|decorated|mobs_spawned|heightmaps|light|spawn|features/.test(status)) return null;
  var spans = root.DataVersion < 2529, c = { min: 99, max: -99, sec: {}, lit: (lv.isLightOn === undefined ? root.DataVersion < 1952 : lv.isLightOn !== 0) && !/features/.test(status) };
  // Every version before 1.13 saved its light, but not always correctly for what it had not finished yet
  if (lv.Blocks) { c.old = c.lit = true; oldChunk(raw, lv, c); }
  for (var i = 0; i < list.length; i++) {
    var s = list[i], bs = s.block_states, pal = bs ? bs.palette : s.Palette, data = bs ? bs.data : s.BlockStates, o = newSection();
    if (s.SkyLight && s.SkyLight.n === 2048) o.sky = raw.slice(s.SkyLight.at, s.SkyLight.at + 2048);
    if (s.BlockLight && s.BlockLight.n === 2048) o.blk = raw.slice(s.BlockLight.at, s.BlockLight.at + 2048);
    if (pal && pal.length) {
      var map = new Uint16Array(4096);
      for (var j = 0; j < pal.length; j++) map[j] = stateFor(pal[j].Name, pal[j].Properties);
      if (pal.length === 1 || !data) o.one = map[0];
      else {
        o.ids = new Uint16Array(4096);
        unpack(data.at, data.n, spans ? data.n / 64 : Math.max(4, 32 - Math.clz32(pal.length - 1)), 4096, spans, o.ids, map);
      }
      if (o.ids || o.one) { c.min = Math.min(c.min, s.Y); c.max = Math.max(c.max, s.Y); }
    }
    if (s.biomes && s.biomes.palette) {
      var bm = new Uint16Array(64), bp = s.biomes.palette;
      for (j = 0; j < bp.length; j++) bm[j] = biomeFor(bp[j]);
      o.bio = new Uint16Array(64);
      if (bp.length === 1 || !s.biomes.data) o.bio.fill(bm[0]);
      else unpack(s.biomes.data.at, s.biomes.data.n, 32 - Math.clz32(bp.length - 1), 64, false, o.bio, bm);
    }
    if (s.Blocks && s.Blocks.n === 4096) {
      c.old = c.lit = true;
      oldSection(raw, s, o);
      if (o.ids) { c.min = Math.min(c.min, s.Y); c.max = Math.max(c.max, s.Y); }
    }
    c.sec[s.Y] = o;
  }
  if (c.min > c.max) c.min = c.max = 0;
  if (lv.Biomes && lv.Biomes.n >= 256) oldBiomes(raw, lv.Biomes, c);
  return c;
}

/* ---------- worlds from before 1.13: blocks were numbers, with four bits of data ---------- */
var DYES = "white orange magenta light_blue yellow lime pink gray light_gray cyan purple blue brown green red black".split(" ");
var WOODS = "oak spruce birch jungle acacia dark_oak".split(" ");
// Numbers whose data says nothing, or only which kind it is
var OLD = ("1:stone,granite,polished_granite,diorite,polished_diorite,andesite,polished_andesite 2:grass_block 3:dirt,coarse_dirt,podzol 4:cobblestone 7:bedrock 8:water 9:water 10:lava 11:lava " +
  "12:sand,red_sand 13:gravel 14:gold_ore 15:iron_ore 16:coal_ore 19:sponge,wet_sponge 20:glass 21:lapis_ore 22:lapis_block 24:sandstone,chiseled_sandstone,cut_sandstone 30:cobweb 31:dead_bush,short_grass,fern " +
  "32:dead_bush 37:dandelion 38:poppy,blue_orchid,allium,azure_bluet,red_tulip,orange_tulip,white_tulip,pink_tulip,oxeye_daisy 39:brown_mushroom 40:red_mushroom 41:gold_block 42:iron_block 45:bricks 46:tnt " +
  "47:bookshelf 48:mossy_cobblestone 49:obsidian 52:spawner 56:diamond_ore 57:diamond_block 58:crafting_table 73:redstone_ore 74:redstone_ore 79:ice 80:snow_block 81:cactus 82:clay 83:sugar_cane 84:jukebox " +
  "87:netherrack 88:soul_sand 89:glowstone 97:infested_stone,infested_cobblestone,infested_stone_bricks,infested_mossy_stone_bricks,infested_cracked_stone_bricks,infested_chiseled_stone_bricks " +
  "98:stone_bricks,mossy_stone_bricks,cracked_stone_bricks,chiseled_stone_bricks 103:melon 110:mycelium 111:lily_pad 112:nether_bricks 116:enchanting_table 119:end_portal 121:end_stone 122:dragon_egg " +
  "129:emerald_ore 133:emerald_block 137:command_block 138:beacon 152:redstone_block 153:nether_quartz_ore 165:slime_block 166:barrier 168:prismarine,prismarine_bricks,dark_prismarine 169:sea_lantern " +
  "172:terracotta 173:coal_block 174:packed_ice 179:red_sandstone,chiseled_red_sandstone,cut_red_sandstone 200:chorus_flower 201:purpur_block 206:end_stone_bricks 208:dirt_path 209:end_gateway " +
  "210:repeating_command_block 211:chain_command_block 212:frosted_ice 213:magma_block 214:nether_wart_block 215:red_nether_bricks 217:structure_void").split(" ").reduce(function (o, s) {
    var p = s.split(":"); o[p[0]] = p[1].split(","); return o; }, {});
var HORIZ = ["south", "west", "north", "east"], SIDE = ["down", "up", "north", "south", "west", "east"], WALL = ["east", "west", "south", "north"];
var RAILS = "north_south east_west ascending_east ascending_west ascending_north ascending_south south_east south_west north_west north_east".split(" ");
var STAIRS = { 53: "oak", 67: "cobblestone", 108: "brick", 109: "stone_brick", 114: "nether_brick", 128: "sandstone", 134: "spruce", 135: "birch", 136: "jungle", 156: "quartz", 163: "acacia", 164: "dark_oak", 180: "red_sandstone", 203: "purpur" };
var DOORS = { 64: "oak", 71: "iron", 193: "spruce", 194: "birch", 195: "jungle", 196: "acacia", 197: "dark_oak" };
var GATES = { 107: "oak", 183: "spruce", 184: "birch", 185: "jungle", 186: "dark_oak", 187: "acacia" };
var FENCES = { 85: "oak", 113: "nether_brick", 188: "spruce", 189: "birch", 190: "jungle", 191: "dark_oak", 192: "acacia" };
var SLABS = "smooth_stone sandstone petrified_oak cobblestone brick stone_brick nether_brick quartz".split(" ");
var TALL = "sunflower lilac tall_grass large_fern rose_bush peony".split(" ");
var CLOTH = "red orange yellow lime green lime cyan light_blue blue purple purple magenta pink gray light_gray white".split(" ");
function yes(v) { return v ? "true" : "false"; }
function wallFace(d, on) { // torches
  return d >= 1 && d <= 4 ? WALL[d - 1] : null;
}
function oldBlock(id, d) {
  var o = OLD[id], w, h = HORIZ[d & 3], s6 = SIDE[(d & 7) % 6], s4 = s6 === "down" || s6 === "up" ? "north" : s6;
  if (id >= 8 && id <= 11) return [o[0], { level: String(d) }];
  if (id === 24 || id === 179 || id === 168) return [o[d] || o[0]];
  if (o) return [o[d] || o[0], id === 2 || id === 110 ? { snowy: "false" } : undefined];
  if (STAIRS[id]) return [STAIRS[id] + "_stairs", { facing: WALL[d & 3], half: d & 4 ? "top" : "bottom", shape: "straight" }];
  if (DOORS[id]) return [DOORS[id] + "_door", d & 8 ? { facing: "east", half: "upper", hinge: d & 1 ? "right" : "left", open: "false" } : { facing: ["east", "south", "west", "north"][d & 3], half: "lower", hinge: "left", open: yes(d & 4) }];
  if (GATES[id]) return [GATES[id] + "_fence_gate", { facing: h, in_wall: "false", open: yes(d & 4) }];
  if (FENCES[id]) return [FENCES[id] + "_fence", { north: "false", east: "false", south: "false", west: "false" }];
  if (id >= 219 && id <= 234) return [DYES[id - 219] + "_shulker_box", { facing: s6 }];
  if (id >= 235 && id <= 250) return [DYES[id - 235] + "_glazed_terracotta", { facing: h }];
  switch (id) {
    case 5: return [(WOODS[d] || "oak") + "_planks"];
    case 6: return [(WOODS[d & 7] || "oak") + "_sapling", { stage: "0" }];
    case 17: case 162: w = WOODS[(id === 162 ? 4 : 0) + (d & 3)] || "oak"; return (d & 12) === 12 ? [w + "_wood", { axis: "y" }] : [w + "_log", { axis: ["y", "x", "z"][d >> 2] }];
    case 18: case 161: return [(WOODS[(id === 161 ? 4 : 0) + (d & 3)] || "oak") + "_leaves"];
    case 23: case 158: return [id === 23 ? "dispenser" : "dropper", { facing: d ? s6 : "north" }];
    case 25: return ["note_block"];
    case 26: return ["red_bed", { facing: h, part: d & 8 ? "head" : "foot" }];
    case 27: case 28: case 157: return [{ 27: "powered_rail", 28: "detector_rail", 157: "activator_rail" }[id], { shape: RAILS[(d & 7) % 6], powered: yes(d & 8) }];
    case 29: case 33: return [id === 29 ? "sticky_piston" : "piston", { facing: s6, extended: yes(d & 8) }];
    case 34: return ["piston_head", { facing: s6, type: d & 8 ? "sticky" : "normal", short: "false" }];
    case 35: return [DYES[d] + "_wool"];
    case 43: return d === 8 ? ["smooth_stone"] : d === 9 ? ["smooth_sandstone"] : d === 15 ? ["smooth_quartz"] : [SLABS[d & 7] + "_slab", { type: "double" }];
    case 44: return [SLABS[d & 7] + "_slab", { type: d & 8 ? "top" : "bottom" }];
    case 125: case 126: return [(WOODS[d & 7] || "oak") + "_slab", { type: id === 125 ? "double" : d & 8 ? "top" : "bottom" }];
    case 181: case 182: return ["red_sandstone_slab", { type: id === 181 ? "double" : d & 8 ? "top" : "bottom" }];
    case 204: case 205: return ["purpur_slab", { type: id === 204 ? "double" : d & 8 ? "top" : "bottom" }];
    case 50: w = wallFace(d); return w ? ["wall_torch", { facing: w }] : ["torch"];
    case 75: case 76: w = wallFace(d); return w ? ["redstone_wall_torch", { facing: w, lit: yes(id === 76) }] : ["redstone_torch", { lit: yes(id === 76) }];
    case 51: return ["fire", { north: "false", east: "false", south: "false", west: "false", up: "false" }];
    case 54: case 146: return [id === 54 ? "chest" : "trapped_chest", { facing: d ? s4 : "none", type: "single" }];
    case 130: return ["ender_chest", { facing: s4 }];
    case 55: return ["redstone_wire", { power: String(d), north: "none", east: "none", south: "none", west: "none" }];
    case 59: return ["wheat", { age: String(d & 7) }];
    case 60: return ["farmland", { moisture: String(d & 7) }];
    case 61: case 62: return ["furnace", { facing: s4, lit: yes(id === 62) }];
    case 63: return ["oak_sign", { rotation: String(d) }];
    case 65: return ["ladder", { facing: s4 }];
    case 66: return ["rail", { shape: RAILS[d] || RAILS[0] }];
    case 68: return ["oak_wall_sign", { facing: s4 }];
    case 69: w = d & 7; return ["lever", { powered: yes(d & 8), face: w === 0 || w === 7 ? "ceiling" : w > 4 ? "floor" : "wall", facing: w >= 1 && w <= 4 ? WALL[w - 1] : w === 5 || w === 7 ? "south" : "east" }];
    case 70: case 72: return [id === 70 ? "stone_pressure_plate" : "oak_pressure_plate", { powered: yes(d) }];
    case 147: case 148: return [id === 147 ? "light_weighted_pressure_plate" : "heavy_weighted_pressure_plate", { power: String(d) }];
    case 77: case 143: w = d & 7; return [id === 77 ? "stone_button" : "oak_button", { powered: yes(d & 8), face: w === 0 ? "ceiling" : w === 5 ? "floor" : "wall", facing: w >= 1 && w <= 4 ? WALL[w - 1] : "north" }];
    case 78: return ["snow", { layers: String((d & 7) + 1) }];
    case 86: case 91: return [id === 86 ? "carved_pumpkin" : "jack_o_lantern", { facing: h }];
    case 90: return ["nether_portal", { axis: d === 2 ? "z" : "x" }];
    case 92: return ["cake", { bites: String(Math.min(6, d)) }];
    case 93: case 94: return ["repeater", { facing: h, delay: String((d >> 2) + 1), locked: "false", powered: yes(id === 94) }];
    case 149: case 150: return ["comparator", { facing: h, mode: d & 4 ? "subtract" : "compare", powered: yes(id === 150 || d & 8) }];
    case 95: return [DYES[d] + "_stained_glass"];
    case 96: case 167: return [id === 96 ? "oak_trapdoor" : "iron_trapdoor", { facing: ["north", "south", "west", "east"][d & 3], open: yes(d & 4), half: d & 8 ? "top" : "bottom" }];
    case 99: case 100: w = { north: "false", east: "false", south: "false", west: "false", up: "false", down: "false" };
      if (d === 10 || d === 15) { ["north", "east", "south", "west"].concat(d === 15 ? ["up", "down"] : []).forEach(function (k) { w[k] = "true"; }); return [d === 15 && id === 99 ? "brown_mushroom_block" : "mushroom_stem", w]; }
      if (d === 14) for (var k in w) w[k] = "true";
      else if (d) { w.up = "true"; if (d <= 3) w.north = "true"; if (d >= 7) w.south = "true"; if (d % 3 === 1) w.west = "true"; if (d % 3 === 0) w.east = "true"; }
      return [id === 99 ? "brown_mushroom_block" : "red_mushroom_block", w];
    case 101: return ["iron_bars", { north: "false", east: "false", south: "false", west: "false" }];
    case 102: return ["glass_pane", { north: "false", east: "false", south: "false", west: "false" }];
    case 160: return [DYES[d] + "_stained_glass_pane", { north: "false", east: "false", south: "false", west: "false" }];
    case 104: case 105: return [id === 104 ? "pumpkin_stem" : "melon_stem", { age: String(d & 7) }];
    case 106: return ["vine", { south: yes(d & 1), west: yes(d & 2), north: yes(d & 4), east: yes(d & 8), up: "false" }];
    case 115: return ["nether_wart", { age: String(d & 3) }];
    case 117: return ["brewing_stand", { has_bottle_0: yes(d & 1), has_bottle_1: yes(d & 2), has_bottle_2: yes(d & 4) }];
    case 118: return d & 3 ? ["water_cauldron", { level: String(d & 3) }] : ["cauldron"];
    case 120: return ["end_portal_frame", { facing: h, eye: yes(d & 4) }];
    case 123: case 124: return ["redstone_lamp", { lit: yes(id === 124) }];
    case 127: return ["cocoa", { facing: h, age: String(Math.min(2, d >> 2)) }];
    case 131: return ["tripwire_hook", { facing: h, attached: yes(d & 4), powered: yes(d & 8) }];
    case 132: return ["tripwire", { attached: yes(d & 4), north: "false", east: "false", south: "false", west: "false" }];
    case 139: return [d === 1 ? "mossy_cobblestone_wall" : "cobblestone_wall", { up: "true", north: "none", east: "none", south: "none", west: "none" }];
    case 140: return [["flower_pot", "potted_poppy", "potted_dandelion", "potted_oak_sapling", "potted_spruce_sapling", "potted_birch_sapling", "potted_jungle_sapling", "potted_red_mushroom", "potted_brown_mushroom", "potted_cactus", "potted_dead_bush", "potted_fern"][d] || "flower_pot"];
    case 141: case 142: return [id === 141 ? "carrots" : "potatoes", { age: String(d & 7) }];
    case 207: return ["beetroots", { age: String(d & 3) }];
    case 144: return (d & 7) > 1 ? ["skeleton_wall_skull", { facing: s4 }] : ["skeleton_skull", { rotation: "0" }];
    case 145: return [["anvil", "chipped_anvil", "damaged_anvil"][d >> 2] || "anvil", { facing: h }];
    case 151: case 178: return ["daylight_detector", { inverted: yes(id === 178) }];
    case 154: return ["hopper", { facing: s6 === "up" ? "down" : s6 }];
    case 155: return d === 1 ? ["chiseled_quartz_block"] : d > 1 ? ["quartz_pillar", { axis: d === 3 ? "x" : d === 4 ? "z" : "y" }] : ["quartz_block"];
    case 202: return ["purpur_pillar", { axis: d & 4 ? "x" : d & 8 ? "z" : "y" }];
    case 159: return [DYES[d] + "_terracotta"];
    case 170: return ["hay_block", { axis: d & 4 ? "x" : d & 8 ? "z" : "y" }];
    case 216: return ["bone_block", { axis: d & 4 ? "x" : d & 8 ? "z" : "y" }];
    case 171: return [DYES[d] + "_carpet"];
    case 175: return d & 8 ? ["tall_grass", { half: "upper", old: "1" }] : [TALL[d & 7] || "tall_grass", { half: "lower" }];
    case 176: return ["white_banner", { rotation: String(d) }];
    case 177: return ["white_wall_banner", { facing: s4 }];
    case 198: return ["end_rod", { facing: s6 }];
    case 199: return ["chorus_plant", { north: "false", east: "false", south: "false", west: "false", up: "false", down: "false" }];
    case 218: return ["observer", { facing: s6, powered: yes(d & 8) }];
    case 251: return [DYES[d] + "_concrete"];
    case 252: return [DYES[d] + "_concrete_powder"];
    case 255: return ["structure_block", { mode: ["save", "load", "corner", "data"][d & 3] }];
  }
  return ["air"];
}
// What looks different next to certain neighbours. The game used to work that out while it drew; new versions save it
var JOIN = { FENCE: 1, PANE: 2, WALL: 3, STAIRS: 4, DOOR: 5, CHEST: 6, WIRE: 7, SNOWY: 8, TALL: 9, STEM: 10, VINE: 11, STRING: 12, CHORUS: 13, PORTAL: 14 };
var sJoin = new Uint8Array(65536);
function joinOf(name) {
  return /_fence$/.test(name) ? JOIN.FENCE : name === "iron_bars" || /glass_pane$/.test(name) ? JOIN.PANE : /cobblestone_wall$/.test(name) ? JOIN.WALL : /_stairs$/.test(name) ? JOIN.STAIRS
    : /_door$/.test(name) ? JOIN.DOOR : name === "chest" || name === "trapped_chest" ? JOIN.CHEST : name === "redstone_wire" ? JOIN.WIRE : name === "grass_block" || name === "mycelium" || name === "podzol" ? JOIN.SNOWY
    : name === "tall_grass" ? JOIN.TALL : /^(pumpkin|melon)_stem$/.test(name) ? JOIN.STEM : name === "vine" ? JOIN.VINE : name === "tripwire" ? JOIN.STRING : name === "chorus_plant" ? JOIN.CHORUS : name === "nether_portal" ? JOIN.PORTAL : 0;
}
var oldIds = new Int32Array(65536).fill(-1);
function oldState(id, d) {
  var k = id << 4 | d, v = oldIds[k];
  if (v >= 0) return v;
  var b = oldBlock(id, d);
  v = stateFor(b[0], b[1]);
  sJoin[v] = joinOf(b[0]);
  return oldIds[k] = v;
}
var TURN = { north: "east", east: "south", south: "west", west: "north" }, BACKWARDS = { north: "south", south: "north", west: "east", east: "west" };
var AT = { north: -18, south: 18, west: -1, east: 1 }, FOUR = ["north", "east", "south", "west"];
// The chunk in vol, after gather(): the blocks above get what their neighbours decide
function joinUp() {
  var changes = [];
  for (var y = 0; y < yCount; y++) for (var z = 0; z < 16; z++) for (var x = 0, i = (y + 1) * L + (z + 1) * W + 1; x < 16; x++, i++) {
    var j = sJoin[vol[i]];
    if (!j) continue;
    var st = S[vol[i]], name = st.name, p = {}, k, o, n = {};
    for (k in st.props) p[k] = st.props[k];
    FOUR.forEach(function (f) { n[f] = vol[i + AT[f]]; });
    var up = vol[i + L], down = vol[i - L], nm = function (id) { return S[id] ? S[id].name : ""; }, pr = function (id) { return S[id] ? S[id].props : {}; };
    switch (j) {
      case JOIN.FENCE: FOUR.forEach(function (f) { p[f] = yes(sSolid[n[f]] || /_fence_gate$/.test(nm(n[f])) || (sJoin[n[f]] === JOIN.FENCE && (name === "nether_brick_fence") === (nm(n[f]) === "nether_brick_fence"))); }); break;
      case JOIN.PANE: FOUR.forEach(function (f) { p[f] = yes(sSolid[n[f]] || sJoin[n[f]] === JOIN.PANE || /glass$/.test(nm(n[f]))); }); break;
      case JOIN.WALL:
        FOUR.forEach(function (f) { p[f] = sSolid[n[f]] || sJoin[n[f]] === JOIN.WALL || /_fence_gate$/.test(nm(n[f])) ? "low" : "none"; });
        k = FOUR.map(function (f) { return p[f] === "low" ? 1 : 0; }).join("");
        p.up = yes(!((k === "1010" || k === "0101") && !up)); break;
      case JOIN.STAIRS:
        var f = p.facing, same = function (d) { var q = vol[i + AT[d]]; return sJoin[q] === JOIN.STAIRS && pr(q).half === p.half && pr(q).facing === f; };
        var a = vol[i + AT[f]], b = vol[i + AT[BACKWARDS[f]]], left = TURN[BACKWARDS[f]];
        if (sJoin[a] === JOIN.STAIRS && pr(a).half === p.half && pr(a).facing !== f && pr(a).facing !== BACKWARDS[f] && !same(BACKWARDS[pr(a).facing])) p.shape = pr(a).facing === left ? "outer_left" : "outer_right";
        else if (sJoin[b] === JOIN.STAIRS && pr(b).half === p.half && pr(b).facing !== f && pr(b).facing !== BACKWARDS[f] && !same(pr(b).facing)) p.shape = pr(b).facing === left ? "inner_left" : "inner_right";
        break;
      case JOIN.DOOR:
        o = p.half === "upper" ? down : up;
        if (nm(o) !== name || pr(o).half === p.half) break;
        if (p.half === "upper") { p.facing = pr(o).facing; p.open = pr(o).open; } else p.hinge = pr(o).hinge;
        break;
      case JOIN.CHEST:
        o = FOUR.filter(function (f) { return nm(n[f]) === name; })[0];
        if (p.facing === "none") p.facing = o ? (o === "west" || o === "east" ? "south" : "east") : FOUR.filter(function (f) { return sSolid[n[BACKWARDS[f]]] && !sSolid[n[f]]; })[0] || "south";
        if (o === TURN[p.facing]) p.type = "left"; else if (o === BACKWARDS[TURN[p.facing]]) p.type = "right";
        break;
      case JOIN.WIRE:
        FOUR.forEach(function (f) {
          var q = n[f], at = i + AT[f];
          p[f] = !sSolid[up] && sSolid[q] && sJoin[vol[at + L]] === JOIN.WIRE ? "up" : sJoin[q] === JOIN.WIRE || /^(redstone_|lever|repeater|comparator|observer)|_button$|_pressure_plate$|detector/.test(nm(q)) || (!sSolid[q] && sJoin[vol[at - L]] === JOIN.WIRE) ? "side" : "none";
        });
        // One arm alone goes straight on
        k = FOUR.filter(function (f) { return p[f] !== "none"; });
        if (k.length === 1) p[BACKWARDS[k[0]]] = "side";
        break;
      case JOIN.SNOWY: p.snowy = yes(/^snow/.test(nm(up))); break;
      case JOIN.TALL: if (p.half === "upper" && pr(down).half === "lower") { name = nm(down); delete p.old; } break;
      case JOIN.STEM:
        o = p.age === "7" && FOUR.filter(function (f) { return nm(n[f]) === (name === "melon_stem" ? "melon" : "carved_pumpkin"); })[0];
        if (o) { name = "attached_" + name; p = { facing: o }; }
        break;
      case JOIN.VINE: p.up = yes(sSolid[up]); break;
      case JOIN.STRING: FOUR.forEach(function (f) { p[f] = yes(/^tripwire/.test(nm(n[f]))); }); break;
      case JOIN.CHORUS: FOUR.concat(["up", "down"]).forEach(function (f) { var q = f === "up" ? up : f === "down" ? down : n[f]; p[f] = yes(/^chorus/.test(nm(q)) || (f === "down" && nm(q) === "end_stone")); }); break;
      case JOIN.PORTAL: if (nm(n.north) === "nether_portal" || nm(n.south) === "nether_portal") p.axis = "z"; break;
    }
    changes.push(i, stateFor(name, p));
  }
  for (k = 0; k < changes.length; k += 2) vol[changes[k]] = changes[k + 1];
}
function half(raw, at, i) { var b = raw[at + (i >> 1)]; return i & 1 ? b >> 4 : b & 15; }
function newSection() { return { ids: null, one: 0, sky: null, blk: null, bio: null }; }
function putIn(c, y, s, any) {
  c.sec[y] = s;
  if (any) { c.min = Math.min(c.min, y); c.max = Math.max(c.max, y); } else s.ids = null;
}
// A section from 1.2 to 1.12
function oldSection(raw, s, o) {
  o.ids = new Uint16Array(4096);
  var any = false, at = s.Blocks.at, data = s.Data && s.Data.n === 2048 ? s.Data.at : -1, more = s.Add && s.Add.n === 2048 ? s.Add.at : -1;
  for (var i = 0; i < 4096; i++) {
    var id = raw[at + i];
    if (more >= 0) id |= half(raw, more, i) << 8;
    if (!id) continue;
    if ((o.ids[i] = oldState(id, data < 0 ? 0 : half(raw, data, i)))) any = true;
  }
  if (!any) o.ids = null;
}
// Before 1.2 a chunk was one piece, 128 high, column by column
function oldChunk(raw, lv, c) {
  var H = lv.Blocks.n >> 8, at = lv.Blocks.at, data = lv.Data ? lv.Data.at : -1, i;
  for (var sy = 0; sy < H >> 4; sy++) {
    var o = newSection(), any = false;
    o.ids = new Uint16Array(4096);
    if (lv.SkyLight && lv.SkyLight.n === H * 128) o.sky = new Uint8Array(2048);
    if (lv.BlockLight && lv.BlockLight.n === H * 128) o.blk = new Uint8Array(2048);
    for (var x = 0; x < 16; x++) for (var z = 0; z < 16; z++) for (var y = 0; y < 16; y++) {
      var from = (x << 4 | z) * H + (sy << 4 | y), to = y << 8 | z << 4 | x, id = raw[at + from];
      if (id && (o.ids[to] = oldState(id, data < 0 ? 0 : half(raw, data, from)))) any = true;
      if (o.sky) o.sky[to >> 1] |= half(raw, lv.SkyLight.at, from) << ((to & 1) << 2);
      if (o.blk) o.blk[to >> 1] |= half(raw, lv.BlockLight.at, from) << ((to & 1) << 2);
    }
    putIn(c, sy, o, any);
  }
}
// Classic, and what was before it: a level as one block of bytes. Coloured cloth had numbers of its own
function classicChunk(bytes) {
  var H = bytes.length >> 8, c = { min: 99, max: -99, sec: {}, lit: false, old: true };
  for (var sy = 0; sy < H + 15 >> 4; sy++) {
    var o = newSection(), any = false;
    o.ids = new Uint16Array(4096);
    for (var i = 0; i < 4096 && (sy << 12) + i < bytes.length; i++) {
      var id = bytes[(sy << 12) + i];
      if (!id) continue;
      o.ids[i] = id >= 21 && id <= 36 ? stateFor(CLOTH[id - 21] + "_wool") : oldState(id, 0);
      any = true;
    }
    putIn(c, sy, o, any);
  }
  if (c.min > c.max) c.min = c.max = 0;
  return c;
}

// level.dat of Classic (and .mclevel of Indev): the blocks as one array, 64 high as a rule
function classicLevel(m) {
  var b = m.bytes[0] === 31 ? inflate(m.bytes, gzipStart(m.bytes), m.bytes.length).slice() : m.bytes, out = { type: "nbt", id: m.id, w: 0, d: 0, h: 0, blocks: null, name: "" };
  var v = new DataView(b.buffer, b.byteOffset, b.byteLength), i, n, p = 5;
  var text = function () { var l = v.getUint16(p), s = utfOf(b, p + 2, l); p += 2 + l; return s; };
  if (b[0] === 10) {
    var root = parseNBT(b, true), map = root.Map || {}, blocks = map.Blocks;
    if (!blocks) return out;
    out.w = map.Width; out.d = map.Length; out.h = map.Height;
    out.blocks = b.slice(blocks.at, blocks.at + blocks.n);
    out.spawn = map.Spawn; out.name = root.About && root.About.Name || "";
  } else if (b.length === 256 * 256 * 64) {
    // The first ones: 1 is solid; its top layer was drawn as grass
    out.w = out.d = 256; out.h = 64; out.blocks = b;
    for (i = 0, n = 0; i < b.length; i++) if (b[i] > 1) { n = 1; break; }
    if (!n) for (i = 42 * 65536; i < 43 * 65536; i++) if (b[i]) b[i] = 2;
  } else if (v.getUint32(0) === 0x271bb788 && b[4] === 1) {
    out.name = text(); text(); p += 8;
    out.w = v.getUint16(p); out.d = v.getUint16(p + 2); out.h = v.getUint16(p + 4); p += 6;
    out.blocks = b.slice(p, p + out.w * out.d * out.h);
  } else if (v.getUint32(0) === 0x271bb788) {
    // A Java object: its three sizes and the one big array of bytes are all it takes
    n = 0;
    for (i = 5; i < b.length - 8; i++) if (b[i] === 91 && b[i + 1] === 66 && b[i - 1] === 2 && b[i - 2] === 0) break; // the class "[B"
    for (; i < b.length - 4; i++) if (b[i] === 0x78 && b[i + 1] === 0x70 && (n = v.getInt32(i + 2)) >= 4096 && i + 6 + n <= b.length) break;
    if (!(n >= 4096)) return out;
    out.blocks = b.slice(i + 6, i + 6 + n);
    var f = {}, names = "BCDFIJSZ[L", sizes = { B: 1, C: 2, D: 8, F: 4, I: 4, J: 8, S: 2, Z: 1 };
    // Fields of the level's class in their saved order, then their values
    for (i = 5; i < b.length - 40; i++) if (b[i] === 0x72) break;
    p = i + 1; text(); p += 9; n = v.getUint16(p); p += 2;
    var order = [];
    for (; n > 0; n--) {
      var t = String.fromCharCode(b[p++]);
      if (names.indexOf(t) < 0) return out;
      var name = text();
      if (t === "[" || t === "L") { if (b[p] === 0x74) { p++; text(); } else p += 5; } else order.push([name, t]);
    }
    p += 2; // end of the class, no parent
    order.forEach(function (o) { f[o[0]] = o[1] === "I" ? v.getInt32(p) : 0; p += sizes[o[1]]; });
    out.w = f.width; out.d = f.height; out.h = f.depth;
    if (f.xSpawn !== undefined) out.spawn = [f.xSpawn, f.ySpawn, f.zSpawn];
    if (!(out.w * out.d * out.h === out.blocks.length)) { out.h = 64; out.w = out.d = Math.round(Math.sqrt(out.blocks.length / 64)); }
  }
  return out;
}
function utfOf(b, p, n) { return decoder.decode(b.slice(p, p + n)); }

var OLD_BIOMES = ("0:ocean 1:plains 2:desert 3:windswept_hills 4:forest 5:taiga 6:swamp 7:river 8:nether_wastes 9:the_end 10:frozen_ocean 11:frozen_river 12:snowy_plains 13:snowy_plains 14:mushroom_fields 15:mushroom_fields " +
  "16:beach 17:desert 18:forest 19:taiga 20:windswept_hills 21:jungle 22:jungle 23:sparse_jungle 24:deep_ocean 25:stony_shore 26:snowy_beach 27:birch_forest 28:birch_forest 29:dark_forest 30:snowy_taiga 31:snowy_taiga " +
  "32:old_growth_pine_taiga 33:old_growth_pine_taiga 34:windswept_forest 35:savanna 36:savanna_plateau 37:badlands 38:wooded_badlands 39:badlands 40:small_end_islands 41:end_midlands 42:end_highlands 43:end_barrens " +
  "44:warm_ocean 45:lukewarm_ocean 46:cold_ocean 47:deep_lukewarm_ocean 48:deep_lukewarm_ocean 49:deep_cold_ocean 50:deep_frozen_ocean 127:the_void 129:sunflower_plains 130:desert 131:windswept_gravelly_hills " +
  "132:flower_forest 133:taiga 134:swamp 140:ice_spikes 149:jungle 151:sparse_jungle 155:old_growth_birch_forest 156:old_growth_birch_forest 157:dark_forest 158:snowy_taiga 160:old_growth_spruce_taiga " +
  "161:old_growth_spruce_taiga 162:windswept_gravelly_hills 163:windswept_savanna 164:windswept_savanna 165:eroded_badlands 166:wooded_badlands 167:badlands 168:bamboo_jungle 169:bamboo_jungle 170:soul_sand_valley " +
  "171:crimson_forest 172:warped_forest 173:basalt_deltas 174:dripstone_caves 175:lush_caves 177:meadow 178:grove 179:snowy_slopes 180:jagged_peaks 181:frozen_peaks 182:stony_peaks").split(" ").reduce(function (o, s) {
    var p = s.split(":"); o[p[0]] = p[1]; return o; }, {});
// Until 1.17 biomes were numbers: one per column, since 1.15 one per 4x4x4 blocks
function oldBiomes(raw, b, c) {
  var wide = b.n >= 1024, look = function (i) {
    var v = b.bytes ? raw[b.at + i] : raw[b.at + i * 4 + 2] << 8 | raw[b.at + i * 4 + 3];
    return biomeFor(OLD_BIOMES[v] || "plains");
  };
  for (var y in c.sec) {
    var s = c.sec[y], sy = Number(y);
    if (s.bio) continue;
    s.bio = new Uint16Array(64);
    for (var i = 0; i < 64; i++) s.bio[i] = look(wide ? Math.max(0, Math.min((b.n >> 4) - 1, sy * 4 + (i >> 4))) << 4 | (i & 15) : ((i >> 2 & 3) * 4 + 2) << 4 | ((i & 3) * 4 + 2));
  }
}

/* The textures may come from another version than the world: names that changed in between, both ways */
var RENAMED = { grass: "short_grass", grass_path: "dirt_path", sign: "oak_sign", wall_sign: "oak_wall_sign", stone_slab: "smooth_stone_slab", chain: "iron_chain", scute: "turtle_scute" };
for (var renamed in { grass: 1, grass_path: 1, chain: 1, sign: 1, wall_sign: 1 }) RENAMED[RENAMED[renamed]] = renamed;
function knownName(name, props) {
  if (A.states[name]) return name;
  if (name === "cauldron" && props.level > 0) return "water_cauldron";
  return RENAMED[name] && A.states[RENAMED[name]] ? RENAMED[name] : name;
}

/* ---------- meshing ---------- */
var W = 18, L = 324;
var vol = new Uint16Array(L * 390), lig = new Uint8Array(L * 390);
var STEP = [-L, L, -W, W, -1, 1];
var qb = [new Uint32Array(65536), new Uint32Array(65536), new Uint32Array(65536)], qn = [0, 0, 0];
function room(c) { if (qn[c] + 8 > qb[c].length) { var g = new Uint32Array(qb[c].length * 2); g.set(qb[c]); qb[c] = g; } }

var yBase, yCount;
// The chunk and one block around it, in one flat block: [y][z][x]
function gather(cx, cz, near, cut) {
  var x, y, z, me = near[4], lo = me.min, hi = me.max, i;
  yBase = lo * 16; yCount = Math.min((hi - lo + 1) * 16, 384);
  vol.fill(0, 0, L * (yCount + 2));
  lig.fill(sky ? 0xf0 : 0, 0, L * (yCount + 2));
  for (var dz = -1; dz <= 1; dz++) for (var dx = -1; dx <= 1; dx++) {
    var c = near[(dz + 1) * 3 + dx + 1];
    if (!c) continue;
    var x0 = dx < 0 ? 15 : 0, x1 = dx > 0 ? 0 : 15, z0 = dz < 0 ? 15 : 0, z1 = dz > 0 ? 0 : 15;
    var above = null;
    for (var sy = hi + 1; sy >= lo - 1; sy--) {
      var s = c.sec[sy], sl = s && s.sky, bl = s && s.blk, ids = s && s.ids, one = s ? s.one : 0;
      var y0 = sy > hi ? 0 : sy < lo ? 15 : 0, y1 = sy > hi ? 0 : 15;
      for (y = y1; y >= y0; y--) {
        var wy = sy * 16 + y, vy = wy - yBase + 1;
        if (vy < 0 || vy > yCount + 1) continue;
        for (z = z0; z <= z1; z++) {
          i = vy * L + (z + dz * 16 + 1) * W + x0 + dx * 16 + 1;
          var si = y << 8 | z << 4 | x0, skyMissing = !sl;
          for (x = x0; x <= x1; x++, i++, si++) {
            if (wy < cut) vol[i] = ids ? ids[si] : one;
            var l = 0;
            if (sky) {
              if (!skyMissing) l = (si & 1 ? sl[si >> 1] >> 4 : sl[si >> 1] & 15) << 4;
              else if (above) { var ai = z << 4 | x; l = (ai & 1 ? above[ai >> 1] >> 4 : above[ai >> 1] & 15) << 4; }
              else l = 0xf0;
            }
            if (bl) l |= si & 1 ? bl[si >> 1] >> 4 : bl[si >> 1] & 15;
            lig[i] = l;
          }
        }
      }
      if (sl) above = sl; // its lowest layer goes on down where nothing was saved
    }
  }
  // Never lit by the game yet, or sliced open: daylight from above, straight down
  var sliced = cut < 900;
  if (sky) for (z = 0; z < W; z++) for (x = 0; x < W; x++) {
    var at = near[(z === 0 ? 0 : z === 17 ? 6 : 3) + (x === 0 ? 0 : x === 17 ? 2 : 1)], known = !at || at.lit;
    if (known && !sliced) continue;
    var light = 15;
    for (y = yCount + 1; y >= 0; y--) {
      i = y * L + z * W + x;
      var here = vol[i];
      if (sSolid[here]) light = 0; else if (here && light && (sFluid[here] || sSelf[here])) light--;
      // Stairs and slabs let no light down either
      else if (here && light && sKind[here] === KIND_MODEL && (sFace[here] & 3)) light = 0;
      lig[i] = Math.max(light, known && y + yBase - 1 < cut ? lig[i] >> 4 : 0) << 4 | (lig[i] & 15);
    }
  }
}

var tintCache, tintNear;
function biomeAt(x, y, z) {
  var c = tintNear[((z >> 4) + 1) * 3 + (x >> 4) + 1] || tintNear[4], sy = y >> 4;
  var s = c.sec[sy];
  if (!s || !s.bio) { for (var i = 1; i < 26; i++) { s = c.sec[sy - i]; if (s && s.bio) break; s = c.sec[sy + i]; if (s && s.bio) break; } }
  return s && s.bio ? B[s.bio[((y & 15) >> 2) << 4 | ((z & 15) >> 2) << 2 | ((x & 15) >> 2)]] : null;
}
var TINT_FIELD = ["", "grass", "foliage", "water", "dry"], TINT_PLAIN = [0xffffff, 0x91bd59, 0x77ab2f, 0x3f76e4, 0xa37546];
// Colours of grass, leaves and water, blended over the borders of biomes as in the game
function tintAt(kind, x, y, z) {
  var k = kind * 1000 + (y >> 2), g = tintCache.get(k), i, j;
  if (!g) {
    g = new Uint32Array(256).fill(0xff000000);
    tintCache.set(k, g);
    var f = TINT_FIELD[kind], first = biomeAt(0, y, 0), same = true;
    for (i = -4; i <= 20 && same; i += 4) for (j = -4; j <= 20; j += 4) if (biomeAt(Math.min(i, 17), y, Math.min(j, 17)) !== first) { same = false; break; }
    if (same) g.fill((first ? first[f] : TINT_PLAIN[kind]) & 0xf8f8f8 | 0x040404);
  }
  var v = g[z << 4 | x];
  if (v !== 0xff000000) return v;
  var r = 0, gr = 0, b = 0;
  for (i = -2; i <= 2; i++) for (j = -2; j <= 2; j++) {
    var bi = biomeAt(x + i, y, z + j), c = bi ? bi[TINT_FIELD[kind]] : TINT_PLAIN[kind];
    r += c >> 16; gr += c >> 8 & 255; b += c & 255;
  }
  return g[z << 4 | x] = ((r / 25) << 16 | (gr / 25) << 8 | (b / 25)) & 0xf8f8f8 | 0x040404;
}

var fluidTpl = new Map();
function fluidQuad(kind, dir, h, flow) {
  var key = kind + dir * 4 + (flow ? 64 : 0) + "," + h[0] + "," + h[1] + "," + h[2] + "," + h[3], t = fluidTpl.get(key);
  if (t !== undefined) return t;
  var name = kind === 1 ? "water" : "lava", layer = A.layers["block/" + name + (flow ? "_flow" : "_still")] || 0;
  // h: the corners' heights (sixteenths) at x0z0, x1z0, x0z1, x1z1
  var p = CORNERS[dir].map(function (c) { return [c[0], c[1] ? h[c[0] + c[2] * 2] / 16 : 0, c[2]]; });
  var uv = p.map(function (q) { return lockUV(dir, q); });
  t = template({ p: p, uv: uv, layer: layer, dir: dir, shade: true }, 0, false, kind === 2 ? 1 : 0);
  fluidTpl.set(key, t);
  return t;
}
function fluidHeight(i, kind) {
  var id = vol[i];
  if (sFluid[id] !== kind) return sSolid[id] ? -1 : 0;
  if (sFluid[vol[i + L]] === kind) return 16;
  var l = sLevel[id];
  return l >= 8 ? 14.2 : (8 - l) / 9 * 16;
}
function cornerHeight(i, kind, a, b) {
  var hs = [fluidHeight(i, kind), fluidHeight(i + a, kind), fluidHeight(i + b, kind), fluidHeight(i + a + b, kind)], sum = 0, n = 0;
  for (var k = 0; k < 4; k++) {
    if (hs[k] >= 16) return 16;
    if (hs[k] < 0) continue;
    if (hs[k] >= 12.8) { sum += hs[k] * 10; n += 10; } else { sum += hs[k]; n++; }
  }
  return Math.max(1, Math.round(sum / n));
}

var openAt = new Int32Array(6 * 16), rowAt = new Int32Array(6 * 256);
function mesh(cx, cz, near, opt) {
  gather(cx, cz, near, opt.cut);
  if (near[4].old) joinUp();
  tintCache = new Map(); tintNear = near;
  qn[0] = qn[1] = qn[2] = 0;
  var hideDark = sky && !opt.caves, xray = opt.xray, lowest = 9999, highest = -9999;
  openAt.fill(-1); rowAt.fill(-1);
  var lc = [0, 0, 0, 0], ao = [3, 3, 3, 3];
  for (var y = 0; y < yCount; y++) {
    for (var f = 0; f < 2; f++) rowAt.fill(-1, f * 256, f * 256 + 256);
    for (var z = 0; z < 16; z++) {
      for (f = 0; f < 4; f++) openAt[f * 16] = -1;
      var i = (y + 1) * L + (z + 1) * W + 1;
      for (var x = 0; x < 16; x++, i++) {
        var id = vol[i];
        if (!id) continue;
        if (xray && !sOre[id]) continue;
        var kind = sKind[id], st = S[id], wy = y + yBase, d, q, n, nid, e, tint, w0, k, c;
        if (kind === KIND_CUBE) {
          for (d = 0; d < 6; d++) {
            n = i + STEP[d]; nid = vol[n];
            if (!xray && (sFace[nid] & (1 << (d ^ 1)))) continue;
            if (nid === id && sSelf[id]) continue;
            var here = lig[n];
            // The dark side of the world: caves nobody sees from outside
            if (hideDark && here < 16 && !sFluid[nid] && !xray) continue;
            if (y === 0 && d === 0 && !opt.caves) continue;
            e = st.faces[d]; c = e.cls;
            var info = TPL[e.t], flat = true, first = 0, s0 = 0, s1 = 0, s2 = 0;
            for (k = 0; k < 4; k++) {
              var n1 = n + info[k * 3], n2 = n + info[k * 3 + 1], n3 = n + info[k * 3 + 2];
              s0 = sSolid[vol[n1]]; s1 = sSolid[vol[n2]]; s2 = s0 && s1 ? 1 : sSolid[vol[n3]];
              ao[k] = xray ? 3 : s0 && s1 ? 0 : 3 - s0 - s1 - s2;
              var sum = here & 15, sus = here >> 4, cnt = 1, li;
              if (!s0) { li = lig[n1]; sum += li & 15; sus += li >> 4; cnt++; }
              if (!s1) { li = lig[n2]; sum += li & 15; sus += li >> 4; cnt++; }
              if (!s2) { li = lig[n3]; sum += li & 15; sus += li >> 4; cnt++; }
              lc[k] = xray ? 0xff : (Math.round(sus / cnt) << 4) | Math.round(sum / cnt);
              if (k === 0) first = lc[0]; else if (lc[k] !== first) flat = false;
              if (ao[k] !== ao[0]) flat = false;
            }
            tint = 0xffffff;
            if (e.tint) { k = sTintKind[id]; tint = k === T_CONST ? st.tint : tintAt(k, x, wy, z); }
            var w1 = e.t | ao[0] << 16 | ao[1] << 18 | ao[2] << 20 | ao[3] << 22;
            var wl = (lc[0] | lc[1] << 8 | lc[2] << 16 | lc[3] << 24) >>> 0;
            if (ao[0] + ao[2] < ao[1] + ao[3]) w1 |= 1 << 24;
            w1 >>>= 0;
            // Same neighbour on the left? Then that face just grows; whole rows grow downwards the same way
            var slot = d < 4 ? d * 16 : d * 16 + x, along = d < 4 ? x : z, open = openAt[slot], buf = qb[c];
            if (flat && open >= 0 && (open & 3) === c) {
              q = open >> 2;
              if (buf[q + 1] === w1 && buf[q + 2] === wl && (buf[q + 3] & 0xffffff) === tint) {
                var len = (buf[q] >>> 17 & 15) + 1, start = d < 4 ? buf[q] & 15 : buf[q] >>> 4 & 15, row = d < 4 ? z : -1;
                if (start + len === along && (d < 4 ? (buf[q] >>> 4 & 15) === z : (buf[q] & 15) === x) && (buf[q] >>> 8 & 511) === y) {
                  buf[q] += 1 << 17;
                  continue;
                }
              }
            }
            room(c); buf = qb[c]; q = qn[c]; qn[c] += 4;
            buf[q] = x | z << 4 | y << 8; buf[q + 1] = w1; buf[q + 2] = wl; buf[q + 3] = tint;
            openAt[slot] = flat ? q << 2 | c : -1;
            if (wy < lowest) lowest = wy; if (wy > highest) highest = wy;
          }
        } else if (kind === KIND_MODEL) {
          var own = lig[i];
          if (!(hideDark && own < 16 && !sFluid[id] && !xray) || sFace[id]) {
            for (k = 0; k < st.quads.length; k++) {
              e = st.quads[k]; var use = own;
              if (e.cull >= 0) {
                n = i + STEP[e.cull]; nid = vol[n];
                if (!xray && (sFace[nid] & (1 << (e.cull ^ 1)))) continue;
                if (nid === id && sFluid[id] === 0 && e.cls === 2) continue;
                if (sFace[id]) use = lig[n];
              } else if (sFace[id]) {
                li = lig[i + STEP[e.dir]];
                if (li > use) use = li;
              }
              if (hideDark && use < 16 && !sFluid[id] && !xray) continue;
              if (xray) use = 0xff;
              tint = 0xffffff;
              if (e.tint) { c = sTintKind[id]; tint = c === T_CONST ? st.tint : tintAt(c, x, wy, z); }
              c = e.cls;
              room(c); buf = qb[c]; q = qn[c]; qn[c] += 4;
              buf[q] = x | z << 4 | y << 8; buf[q + 1] = (e.t | 0xff << 16) >>> 0;
              buf[q + 2] = (use | use << 8 | use << 16 | use << 24) >>> 0; buf[q + 3] = tint;
            }
            if (wy < lowest) lowest = wy; if (wy > highest) highest = wy;
          }
        }
        var fk = sFluid[id];
        if (fk && !xray) {
          own = lig[i];
          if (hideDark && own < 16 && fk === 2) continue;
          var up = vol[i + L], hs;
          c = fk === 1 ? 2 : 0;
          tint = fk === 1 ? tintAt(T_WATER, x, wy, z) : 0xffffff;
          use = fk === 2 ? own | 15 : own;
          for (d = 0; d < 6; d++) {
            n = i + STEP[d]; nid = vol[n];
            if (sFluid[nid] === fk) continue;
            if (d !== 1 && (sFace[nid] & (1 << (d ^ 1)))) continue;
            if (d !== 1 && (sFace[id] & (1 << d))) continue;
            // Pressed against a ceiling, with no air beside it: only somebody inside the rock would see it
            if (d === 1 && (sFace[nid] & 1)) {
              var shut = true;
              for (var e2 = 2; e2 < 6 && shut; e2++) { var sid2 = vol[i + STEP[e2]]; shut = sFluid[sid2] === fk || sSolid[sid2] === 1; }
              if (shut) continue;
            }
            if (!hs) hs = sFluid[up] === fk ? [16, 16, 16, 16] : [cornerHeight(i, fk, -1, -W), cornerHeight(i, fk, 1, -W), cornerHeight(i, fk, -1, W), cornerHeight(i, fk, 1, W)];
            var still = hs[0] === hs[1] && hs[1] === hs[2] && hs[2] === hs[3];
            var li2 = Math.max(lig[n] & 15, use & 15) | Math.max(lig[n] >> 4, use >> 4) << 4;
            w1 = (fluidQuad(fk, d, hs, d > 1 || !still) | 0xff << 16) >>> 0;
            wl = (li2 | li2 << 8 | li2 << 16 | li2 << 24) >>> 0;
            buf = qb[c];
            if (d === 1 && still) {
              open = openAt[16];
              if (open >= 0 && (open & 3) === c) {
                q = open >> 2;
                if (buf[q + 1] === w1 && buf[q + 2] === wl && (buf[q + 3] & 0xffffff) === tint && (buf[q] >>> 4 & 15) === z && (buf[q] >>> 8 & 511) === y && (buf[q] & 15) + (buf[q] >>> 17 & 15) + 1 === x) {
                  buf[q] += 1 << 17;
                  continue;
                }
              }
            }
            room(c); buf = qb[c]; q = qn[c]; qn[c] += 4;
            buf[q] = x | z << 4 | y << 8; buf[q + 1] = w1; buf[q + 2] = wl; buf[q + 3] = tint;
            if (d === 1) openAt[16] = still ? q << 2 | c : -1;
          }
          hs = null;
          if (wy < lowest) lowest = wy; if (wy > highest) highest = wy;
        }
      }
    }
  }
  var total = 0, ns = [grow(0), grow(1), grow(2)], counts = [];
  var out = new Uint32Array((ns[0] + ns[1] + ns[2]) * 4), at = 0;
  for (c = 0; c < 3; c++) {
    counts.push(sorted(qb[c], ns[c], out, at, function (w1) { return c === 2 ? 3 : slotOf[w1 & 0xffff]; }));
    at += ns[c] * 4;
  }
  return { quads: out, counts: counts, base: yBase, lo: lowest, hi: highest + 1 };
}
/* Faces in groups by where they look (west, north, up, slanted, south, east, down), so that the page can leave out
   whole groups that look away. This order keeps what is usually visible in one piece. */
var SLOT = [6, 2, 1, 4, 0, 5], slotOf = new Uint8Array(65536);
function sorted(buf, n, out, at, slot) {
  var count = [0, 0, 0, 0, 0, 0, 0], start = [], i, k, sum = at;
  for (i = 0; i < n; i++) count[slot(buf[i * 4 + 1])]++;
  for (k = 0; k < 7; k++) { start[k] = sum; sum += count[k] * 4; }
  for (i = 0; i < n * 4; i += 4) {
    k = slot(buf[i + 1]); var o = start[k]; start[k] += 4;
    out[o] = buf[i]; out[o + 1] = buf[i + 1]; out[o + 2] = buf[i + 2]; out[o + 3] = buf[i + 3];
  }
  return count;
}

// Second direction: faces of the same width right under each other become one
var growMap = new Map();
function grow(c) {
  var buf = qb[c], n = qn[c], w = 0;
  growMap.clear();
  for (var r = 0; r < n; r += 4) {
    var a = buf[r], t = buf[r + 1], info = TPL[t & 0xffff];
    // Only full cubes and still water have a picture that may repeat
    if ((t >>> 16 & 0xff) !== 0xff && (t >>> 16 & 3) * 0x55 !== (t >>> 16 & 0xff)) info = null;
    if (info) {
      var dir = dirOf[t & 0xffff], key, line;
      if (dir < 2) { line = a >>> 4 & 15; key = (a >>> 8 & 511) * 16 + (a & 15); }
      else if (dir < 4) { line = a >>> 8 & 511; key = 8192 + (a >>> 4 & 15) * 16 + (a & 15); }
      else { line = a >>> 8 & 511; key = 16384 + (a & 15) * 16 + (a >>> 4 & 15); }
      key = key * 8 + dir;
      var p = growMap.get(key);
      if (p !== undefined && buf[p + 1] === t && buf[p + 2] === buf[r + 2] && buf[p + 3] === buf[r + 3] && (buf[p] >>> 17 & 15) === (a >>> 17 & 15)) {
        var h = (buf[p] >>> 21 & 15) + 1, l0 = dir < 2 ? buf[p] >>> 4 & 15 : buf[p] >>> 8 & 511;
        if (h < 16 && l0 + h === line) { buf[p] += 1 << 21; continue; }
      }
      growMap.set(key, w);
    }
    if (w !== r) { buf[w] = a; buf[w + 1] = t; buf[w + 2] = buf[r + 2]; buf[w + 3] = buf[r + 3]; }
    w += 4;
  }
  return w / 4;
}
var dirOf = new Uint8Array(65536);
var plainTemplate = template;
template = function (q, wave, cube, glow) { var id = plainTemplate(q, wave, cube, glow); dirOf[id] = q.dir;
  var ax = q.dir < 2 ? 1 : q.dir < 4 ? 2 : 0, even = q.p.every(function (p) { return Math.abs(p[ax] - q.p[0][ax]) < 0.001; });
  slotOf[id] = even && !wave ? SLOT[q.dir] : even && cube ? SLOT[q.dir] : 3;
  return id; };

/* ---------- far away: one coloured column per cell ---------- */
var FAR_TINT = { 1: "grass", 2: "foliage", 3: "water", 4: "dry" };
function mul(c, t) { return ((c >> 16 & 255) * (t >> 16 & 255) / 255) << 16 | ((c >> 8 & 255) * (t >> 8 & 255) / 255) << 8 | ((c & 255) * (t & 255) / 255); }
// What one sees of a chunk from above, column by column
function columns(c, top, bottom) {
  var x, z, y;
  // The ground (H) and, above it, the treetops (from E up to K), each with a colour for its top and its sides
  var H = new Int16Array(256), C = new Uint32Array(256), D = new Uint32Array(256), K = new Int16Array(256).fill(-999), E = new Int16Array(256), KC = new Uint32Array(256);
  tintNear = [null, null, null, null, c, null, null, null, null];
  function tinted(col, id, x, y, z) {
    if (!(col & 0x40000000)) return col & 0xffffff;
    var t = sTintKind[id] === T_CONST ? S[id].tint : 0x91bd59, b = biomeAt(x, y, z);
    if (sTintKind[id] !== T_CONST && b && FAR_TINT[sTintKind[id]]) t = b[FAR_TINT[sTintKind[id]]];
    return mul(col, t);
  }
  for (z = 0; z < 16; z++) for (x = 0; x < 16; x++) {
    var h = bottom, col = 0x404040, side = 0x404040, water = -999, p = z << 4 | x;
    for (y = top; y >= bottom; y--) {
      var s = c.sec[y >> 4];
      if (!s || (!s.ids && !s.one)) { y = (y >> 4) * 16; continue; }
      var id = s.ids ? s.ids[(y & 15) << 8 | z << 4 | x] : s.one;
      if (!id) continue;
      if (sFluid[id] === 1 && sKind[id] !== KIND_CUBE) { if (water < -900) water = y; if (water - y < 24) continue; }
      else if (sPlant[id] || (!sKind[id] && !sFluid[id])) continue;
      if (sTree[id] && water < -900) {
        if (sTree[id] === 1) { if (K[p] < -900) { K[p] = y + 1; KC[p] = tinted(sTop[id], id, x, y, z); } E[p] = y; }
        continue;
      }
      h = y + 1;
      col = tinted(sTop[id], id, x, y, z); side = tinted(sSide[id], id, x, y, z);
      break;
    }
    if (water > -900) {
      var bw = biomeAt(x, water, z), wc = mul(bw ? bw.water : 0x3f76e4, 0x8c9cb4), w = Math.min(0.94, 0.66 + (water - h) * 0.03), dim = Math.pow(0.86, water - h);
      col = mul(col, Math.round(dim * 255) * 0x10101);
      col = ((col >> 16 & 255) * (1 - w) + (wc >> 16 & 255) * w) << 16 | ((col >> 8 & 255) * (1 - w) + (wc >> 8 & 255) * w) << 8 | ((col & 255) * (1 - w) + (wc & 255) * w);
      side = wc; h = water + 1;
    }
    H[p] = h; C[p] = col; D[p] = side;
  }
  return { H: H, C: C, D: D, K: K, E: E, KC: KC };
}
/* ---------- the map: a region file from above, a quarter chunk per dot ---------- */
function mapOf(bytes, cut) {
  var has = new Uint8Array(1024), px = new Uint8Array(128 * 128 * 4), hs = new Int16Array(128 * 128).fill(-32768), v = new DataView(bytes), all = new Uint8Array(bytes), i, x, z, k;
  for (i = 0; i < 1024 && bytes.byteLength >= 8192; i++) {
    var loc = v.getUint32(i * 4), at = (loc >>> 8) * 4096;
    if (!loc || at + 5 > all.length) continue;
    var n = v.getUint32(at), kind = all[at + 4], c = null, bad = true, ox = (i & 31) * 4, oz = (i >> 5) * 4;
    if (!(kind & 128) && n > 1 && at + 4 + n <= all.length) try { c = decode(all.slice(at + 5, at + 4 + n), kind); bad = false; } catch (e) { c = null; }
    var cl = c && columns(c, Math.min(c.max * 16 + 15, cut - 1), c.min * 16);
    for (z = 0; z < 4; z++) for (x = 0; x < 4; x++) {
      var r = 0, g = 0, b = 0, h = 0, seen = 0, o = (oz + z) * 128 + ox + x;
      for (k = 0; cl && k < 16; k++) {
        var p = (z * 4 + (k >> 2)) << 4 | (x * 4 + (k & 3)), leaf = cl.K[p] > -900, top = leaf ? cl.K[p] : cl.H[p], col = leaf ? cl.KC[p] : cl.C[p];
        if (top <= c.min * 16) continue;
        r += col >> 16 & 255; g += col >> 8 & 255; b += col & 255; h += top; seen++;
      }
      // A chunk that is saved but can't be read stays grey
      if (seen) { px[o * 4] = r / seen; px[o * 4 + 1] = g / seen; px[o * 4 + 2] = b / seen; hs[o] = h / seen; }
      else if (bad) { px[o * 4] = 91; px[o * 4 + 1] = 86; px[o * 4 + 2] = 104; }
      else continue;
      px[o * 4 + 3] = 255; has[i] = 1;
    }
  }
  // Slopes as on the game's own maps: brighter where it rises towards the south, darker where it falls
  for (i = 128; i < 128 * 128; i++) {
    if (hs[i] === -32768 || hs[i - 128] === -32768 || hs[i] === hs[i - 128]) continue;
    var f = hs[i] > hs[i - 128] ? 1.16 : 0.82;
    for (k = 0; k < 3; k++) px[i * 4 + k] = Math.min(255, px[i * 4 + k] * f);
  }
  return { px: px, h: hs, has: has };
}
function far(c, cell, cut) {
  var n = 16 / cell, out = [], x, z, y, i, j, k, p, top = Math.min(c.max * 16 + 15, cut - 1), bottom = c.min * 16;
  var cl = columns(c, top, bottom), H = cl.H, C = cl.C, D = cl.D, K = cl.K, E = cl.E, KC = cl.KC;
  var ch = new Int16Array(n * n), cc = new Uint32Array(n * n), cs = new Uint32Array(n * n), kt = new Int16Array(n * n).fill(-999), kb = new Int16Array(n * n), kc = new Uint32Array(n * n), m = cell * cell;
  for (j = 0; j < n; j++) for (i = 0; i < n; i++) {
    var hs = [], r = 0, g = 0, bl = 0, r2 = 0, g2 = 0, b2 = 0, r3 = 0, g3 = 0, b3 = 0, leaves = 0, hi = 0, lo = 0;
    for (z = 0; z < cell; z++) for (x = 0; x < cell; x++) {
      p = (j * cell + z) << 4 | (i * cell + x);
      hs.push(H[p]);
      r += C[p] >> 16; g += C[p] >> 8 & 255; bl += C[p] & 255;
      r2 += D[p] >> 16; g2 += D[p] >> 8 & 255; b2 += D[p] & 255;
      if (K[p] > -900) { leaves++; hi += K[p]; lo += E[p]; r3 += KC[p] >> 16; g3 += KC[p] >> 8 & 255; b3 += KC[p] & 255; }
    }
    hs.sort(function (a, b) { return b - a; });
    k = j * n + i;
    ch[k] = hs[cell >> 1];
    cc[k] = (r / m) << 16 | (g / m) << 8 | (bl / m);
    cs[k] = (r2 / m) << 16 | (g2 / m) << 8 | (b2 / m);
    if (leaves * 2 >= m) {
      kt[k] = Math.round(hi / leaves); kb[k] = Math.max(ch[k], Math.min(kt[k] - 1, Math.round(lo / leaves)));
      kc[k] = (r3 / leaves) << 16 | (g3 / leaves) << 8 | (b3 / leaves);
      if (kt[k] <= ch[k]) kt[k] = -999;
    }
  }
  // Quads: x, z, y, w, h as in the near ones; the direction where the template would be
  function add(x, z, y, w, h, dir, color, shade) {
    out.push((x | z << 4 | (y - bottom) << 8 | (w - 1) << 17 | (h - 1) << 21) >>> 0, dir | (cell === 2 ? 8 : 0) | shade << 16, 0, color);
  }
  function wall(i, j, from, to, dir, color, shade) {
    while (from > to) { var part = Math.min(16, from - to); from -= part; add(i * cell, j * cell, from, cell, part, dir, color, shade); }
  }
  for (j = 0; j < n; j++) for (i = 0; i < n; i++) {
    k = j * n + i;
    var me = ch[k], leafy = kt[k] > -900;
    var around = leafy ? 1 : 0;
    for (var d = 2; d < 6; d++) {
      var ni = i + DX[d], nj = j + DZ[d], edge = ni < 0 || nj < 0 || ni >= n || nj >= n, nk = nj * n + ni;
      var to = edge ? Math.max(bottom, me - 10) : ch[nk];
      if (!edge && to - me > 2) around++;
      if (me > bottom) wall(i, j, me, to, d, cs[k], 3);
      if (leafy) wall(i, j, kt[k], edge || kt[nk] < -900 ? kb[k] : Math.max(kb[k], Math.min(kt[k], kt[nk])), d, kc[k], 2);
    }
    // Whole rows of the same colour are rare out here, so every cell has its own top
    if (me > bottom) add(i * cell, j * cell, me - 1, cell, cell, 1, cc[k], 3 - Math.min(2, around));
    if (leafy) add(i * cell, j * cell, kt[k] - 1, cell, cell, 1, kc[k], 3);
  }
  var all = new Uint32Array(out.length), counts = sorted(out, out.length / 4, all, 0, function (w1) { return SLOT[w1 & 7]; });
  return { quads: all, counts: counts, base: bottom, lo: bottom, hi: top + 1, cell: cell };
}

/* ---------- messages ---------- */
var emptyChunk = { min: 0, max: 0, sec: {}, lit: true };
onmessage = function (event) {
  var m = event.data;
  try {
    if (m.type === "assets") {
      A = m.assets;
      tplBase = tplNext = m.base; tplMax = m.base + m.room;
      template({ p: CORNERS[1], uv: [[0,0],[0,1],[1,1],[1,0]], layer: 0, dir: 1, shade: true }, 0, true, 0);
      postMessage({ type: "ready" });
    } else if (m.type === "dim") {
      sky = m.sky; chunks.clear();
    } else if (m.type === "chunk") {
      var c = null;
      try { c = m.bytes ? decode(m.bytes, m.kind) : null; } catch (e) { c = null; }
      chunks.set(m.key, c);
    } else if (m.type === "drop") {
      m.keys.forEach(function (k) { chunks.delete(k); });
    } else if (m.type === "mesh") {
      var near = [], t0 = performance.now();
      for (var dz = -1; dz <= 1; dz++) for (var dx = -1; dx <= 1; dx++) near.push(chunks.get((m.cx + dx) + "," + (m.cz + dz)) || null);
      var r = near[4] ? mesh(m.cx, m.cz, near, m) : { quads: new Uint32Array(0), counts: null, base: 0, lo: 0, hi: 0 };
      var fresh = tplFresh.length ? new Float32Array(tplFresh) : null;
      r.type = "mesh"; r.cx = m.cx; r.cz = m.cz; r.gen = m.gen; r.caves = m.caves; r.ms = performance.now() - t0;
      if (fresh) { r.templates = fresh; r.first = tplNext - fresh.length / 20; tplFresh = []; }
      postMessage(r, fresh ? [r.quads.buffer, fresh.buffer] : [r.quads.buffer]);
    } else if (m.type === "far") {
      var fc = null;
      try { fc = decode(m.bytes, m.kind); } catch (e) { fc = null; }
      var fr = fc ? far(fc, m.cell, m.cut) : { quads: new Uint32Array(0), base: 0, lo: 0, hi: 0 };
      fr.type = "far"; fr.cx = m.cx; fr.cz = m.cz; fr.gen = m.gen;
      postMessage(fr, [fr.quads.buffer]);
    } else if (m.type === "map") {
      var mp = mapOf(m.bytes, m.cut);
      mp.type = "map"; mp.id = m.id;
      postMessage(mp, [mp.px.buffer, mp.h.buffer, mp.has.buffer]);
    } else if (m.type === "ask") {
      var ch = chunks.get((m.x >> 4) + "," + (m.z >> 4)), sec = ch && ch.sec[m.y >> 4], answer = { type: "answer", id: m.id, name: null };
      if (sec) {
        var si = (m.y & 15) << 8 | (m.z & 15) << 4 | (m.x & 15), sid = sec.ids ? sec.ids[si] : sec.one, info2 = S[sid];
        if (info2) { answer.name = info2.name; answer.props = info2.props; }
        tintNear = [null, null, null, null, ch, null, null, null, null];
        var bio = biomeAt(m.x & 15, m.y, m.z & 15);
        answer.biome = bio && bio.name;
        answer.fluid = sFluid[sid];
        var daylight = sec.sky ? (si & 1 ? sec.sky[si >> 1] >> 4 : sec.sky[si >> 1] & 15) : -1;
        answer.solid = !!(sSolid[sid] && !sTree[sid]);
        // Inside a block says nothing about being underground
        if (!sSolid[sid] && daylight >= 0) answer.dark = daylight === 0; else if (!sSolid[sid] && m.y < 40 && sid === 0) answer.dark = true;
      }
      postMessage(answer);
    } else if (m.type === "unzip") {
      var files = m.files.map(function (f) { return { name: f.name, d: inflate(f.d, 0, f.d.length).slice() }; });
      postMessage({ type: "unzipped", files: files }, files.map(function (f) { return f.d.buffer; }));
    } else if (m.type === "level") {
      // Classic: one level in one file
      postMessage(classicLevel(m));
    } else if (m.type === "nbt") {
      // level.dat: gzip around NBT
      // level.dat is gzip, a chunk of a region file is zlib
      var plain = inflate(m.bytes, m.bytes[0] === 31 ? gzipStart(m.bytes) : 2, m.bytes.length).slice();
      postMessage({ type: "nbt", id: m.id, root: parseNBT(plain, true) });
    }
  } catch (e) {
    postMessage({ type: "error", of: m.type, cx: m.cx, cz: m.cz, id: m.id, gen: m.gen, message: String(e && e.stack || e) });
  }
};
function gzipStart(b) {
  var p = 10, f = b[3];
  if (f & 4) p += 2 + (b[p] | b[p + 1] << 8);
  if (f & 8) while (b[p++]);
  if (f & 16) while (b[p++]);
  if (f & 2) p += 2;
  return p;
}
