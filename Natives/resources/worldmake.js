/* Makes level.dat for a world out of what one saw on a server: a void, the kept chunks in it, and the player where one chose.
   Written as Minecraft 1.16.5 wrote it: every newer version brings it up to date by itself, so one form serves them all. */
(function (out) {
  var END = 0, BYTE = 1, INT = 3, LONG = 4, FLOAT = 5, DOUBLE = 6, STRING = 8, LIST = 9, COMPOUND = 10;
  // [type, value]; a list is [LIST, [type of its entries, values]]
  function b(v) { return [BYTE, v ? 1 : 0]; }
  function i(v) { return [INT, v]; }
  function l(v) { return [LONG, v]; }
  function s(v) { return [STRING, String(v)]; }
  function c(v) { return [COMPOUND, v]; }
  function list(type, values) { return [LIST, [type, values]]; }

  function writer() {
    var at = [], text = new TextEncoder(), box = new DataView(new ArrayBuffer(8));
    function u8(v) { at.push(v & 255); }
    function number(n, size, how) { box[how](0, n); for (var k = 0; k < size; k++) u8(box.getUint8(k)); }
    function str(v) { var u = text.encode(v); number(u.length, 2, "setUint16"); for (var k = 0; k < u.length; k++) u8(u[k]); }
    function payload(type, v) {
      if (type === BYTE) u8(v);
      else if (type === INT) number(v, 4, "setInt32");
      else if (type === LONG) { number(Math.floor(v / 4294967296), 4, "setInt32"); number(v >>> 0, 4, "setUint32"); }
      else if (type === FLOAT) number(v, 4, "setFloat32");
      else if (type === DOUBLE) number(v, 8, "setFloat64");
      else if (type === STRING) str(v);
      else if (type === LIST) { u8(v[0]); number(v[1].length, 4, "setInt32"); v[1].forEach(function (e) { payload(v[0], e); }); }
      else if (type === COMPOUND) { Object.keys(v).forEach(function (name) { u8(v[name][0]); str(name); payload(v[name][0], v[name][1]); }); u8(END); }
    }
    return { root: function (v) { u8(COMPOUND); str(""); payload(COMPOUND, v); return new Uint8Array(at); } };
  }

  // Gzip without making it smaller: the file is tiny, and iOS 14 has nothing that compresses
  function gzip(data) {
    var table = [], k, j, v;
    for (k = 0; k < 256; k++) { v = k; for (j = 0; j < 8; j++) v = v & 1 ? 0xedb88320 ^ (v >>> 1) : v >>> 1; table[k] = v >>> 0; }
    var crc = 0xffffffff;
    for (k = 0; k < data.length; k++) crc = table[(crc ^ data[k]) & 255] ^ (crc >>> 8);
    crc = (crc ^ 0xffffffff) >>> 0;
    var head = [31, 139, 8, 0, 0, 0, 0, 0, 0, 255], parts = [];
    for (k = 0; k < data.length; k += 65535) {
      var n = Math.min(65535, data.length - k);
      parts.push([k + n >= data.length ? 1 : 0, n & 255, n >> 8, ~n & 255, (~n >> 8) & 255], data.subarray(k, k + n));
    }
    var tail = [crc & 255, (crc >>> 8) & 255, (crc >>> 16) & 255, crc >>> 24, data.length & 255, (data.length >>> 8) & 255, (data.length >>> 16) & 255, data.length >>> 24];
    parts = [head].concat(parts, [tail]);
    var all = new Uint8Array(parts.reduce(function (sum, p) { return sum + p.length; }, 0)), at = 0;
    parts.forEach(function (p) { all.set(p, at); at += p.length; });
    return all;
  }

  // Nothing but air, in the biome that is there for that
  function nothing(dimension) {
    return c({ type: s(dimension), generator: c({ type: s("minecraft:flat"), settings: c({ biome: s("minecraft:the_void"), features: b(false), lakes: b(false),
      layers: list(COMPOUND, [{ block: s("minecraft:air"), height: i(1) }]), structures: c({ structures: c({}) }) }) }) });
  }
  // As the game makes them by itself; for a dimension of which nothing was kept
  function usual(dimension, preset) {
    var noise = c({ type: s("minecraft:noise"), seed: l(0), settings: s(dimension === "minecraft:the_end" ? "minecraft:end" : "minecraft:nether"),
      biome_source: c(preset ? { type: s("minecraft:multi_noise"), seed: l(0), preset: s(preset) } : { type: s("minecraft:the_end"), seed: l(0) }) });
    return c({ type: s(dimension), generator: noise });
  }

  /* opt: name, at {x, y, z, yaw, pitch} (the feet; angles in degrees), dimension "" | "DIM-1" | "DIM1" (where the player is),
     kept {nether: bool, end: bool}, time (milliseconds now) */
  out.worldLevel = function (opt) {
    var at = opt.at, where = opt.dimension === "DIM-1" ? "minecraft:the_nether" : opt.dimension === "DIM1" ? "minecraft:the_end" : "minecraft:overworld";
    var rules = {};
    [["doMobSpawning", "false"], ["doDaylightCycle", "false"], ["doWeatherCycle", "false"], ["doFireTick", "false"], ["mobGriefing", "false"],
     ["doTraderSpawning", "false"], ["doPatrolSpawning", "false"], ["doInsomnia", "false"]].forEach(function (r) { rules[r[0]] = s(r[1]); });
    var player = {
      DataVersion: i(2586), Dimension: s(where), playerGameType: i(1),
      Pos: list(DOUBLE, [at.x, at.y, at.z]), Motion: list(DOUBLE, [0, 0, 0]), Rotation: list(FLOAT, [at.yaw, at.pitch]),
      abilities: c({ flying: b(true), mayfly: b(true), instabuild: b(true), invulnerable: b(true), mayBuild: b(true), flySpeed: [FLOAT, 0.05], walkSpeed: [FLOAT, 0.1] })
    };
    var data = {
      DataVersion: i(2586), version: i(19133), Version: c({ Id: i(2586), Name: s("1.16.5"), Snapshot: b(false) }),
      LevelName: s(opt.name), GameType: i(1), allowCommands: b(true), hardcore: b(false), initialized: b(true), Difficulty: b(false),
      LastPlayed: l(opt.time), Time: l(6000), DayTime: l(6000), raining: b(false), thundering: b(false), clearWeatherTime: i(1000000),
      SpawnX: i(Math.floor(at.x)), SpawnY: i(Math.floor(at.y)), SpawnZ: i(Math.floor(at.z)),
      GameRules: c(rules), Player: c(player),
      WorldGenSettings: c({ seed: l(0), generate_features: b(false), bonus_chest: b(false), dimensions: c({
        "minecraft:overworld": nothing("minecraft:overworld"),
        "minecraft:the_nether": opt.kept.nether ? nothing("minecraft:the_nether") : usual("minecraft:the_nether", "minecraft:nether"),
        "minecraft:the_end": opt.kept.end ? nothing("minecraft:the_end") : usual("minecraft:the_end", null)
      }) })
    };
    return gzip(writer().root({ Data: c(data) }));
  };
})(typeof module === "object" && module.exports ? module.exports : this);
