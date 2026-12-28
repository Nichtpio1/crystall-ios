// Crystall's reports and reviews, the same in the app and on the website: CrystallReport.form, .list and .reviews draw into a given place.
// They go to the server in server/ of this repository. Its address is in website/server.json.
(function () {
  "use strict";
  var PLACE = "https://nichtpio1.github.io/crystall-ios/server.json";
  var T = {
    en: {
      title: "How does it run?", sub: "Your report goes into a public list, so others see what works. It also helps to fix what doesn’t.",
      works: "Works", problems: "Has problems", broken: "Doesn’t run", wrong: "What is wrong?",
      crash: "It crashes", freeze: "It freezes", picture: "The picture is wrong", controls: "Controls", sound: "Sound", slow: "Too slow", other: "Something else",
      text: "What happened?", textHint: "For example: it closes when I open my world. Before that I installed Sodium.", textGood: "Anything to add? (optional)",
      what_: "Game", java: "Minecraft: Java Edition", itself: "The Crystall app itself", happened: "{n} closed by itself. The log can tell why. If you like, add what you were doing.", textLog: "What were you doing? (optional)", textHintGame: "For example: it closes as soon as I load a campaign.",
      game: "Minecraft version", app: "Crystall version", loader: "Mod loader", renderer: "Renderer", device: "Your device", model: "Model (optional)", modelHint: "For example iPad Air 5",
      extra: "Mods or shader pack (optional)", choose: "Choose", vanilla: "None", auto: "Automatic",
      log: "Send the log along", logWeb: "Log file (optional)", logSee: "Look at the log", logNone: "There is no log yet. Start the game once, then it is here.",
      logWhy: "The log shows what went wrong. Only the developer of Crystall can read it, and it is deleted after 90 days. Names, addresses and sign-in data are taken out before it is sent.",
      what: "Version, device type and result are shown at once. Your text and the model are shown after the developer has read them.",
      send: "Send report", sending: "Sending…", thanks: "Thank you, the report has arrived.", again: "Write another one", close: "Close",
      mended: "Fixed", mendedIn: "Fixed in {v}. The player has not confirmed it yet.", wasFixed: "Reported as “{p}”, fixed in {v}", still: "Still not solved in {v}",
      find: "1.21.11 or Legends", findName: "Search a version or a game", allDevices: "All devices", allRenderers: "All renderers", loading: "Loading…", nobody: "Nobody has reported this yet.", none: "No reports yet. Yours can be the first.", noMods: "no mods", autoRenderer: "Automatic renderer", others: "Other",
      fixed: "What you reported is fixed", fixedWhat: "You wrote about {g}: “{p}”. That is fixed in Crystall {v}.", fixedTry: "Please try it again. Does it work now?", fixedGet: "You have {a}. Update Crystall, then try it again.",
      fixedYes: "It works", fixedNo: "Still not", fixedGood: "Great, thank you! Your report now says that it works.", fixedBad: "Thank you, then we look at it again. A new report with the log helps most.",
      offline: "The server for reports does not answer. Please try again later.", share: "Share the log instead",
      rTitle: "Write a review", stars: "Stars", name: "Name (optional)", nameHint: "Not your real one", rText: "What do you think of Crystall?", rSend: "Send review", rThanks: "Thank you. It appears here after the developer has checked it for spam and insults.",
      star: "{n} of 5 stars"
    },
    ar: {
      title: "كيف يعمل؟", sub: "يُضاف بلاغك إلى قائمة عامة ليرى الآخرون ما الذي يعمل. ويساعد أيضًا على إصلاح ما لا يعمل.",
      works: "يعمل", problems: "فيه مشاكل", broken: "لا يعمل", wrong: "ما المشكلة؟",
      crash: "يتعطل", freeze: "يتجمد", picture: "الصورة خاطئة", controls: "التحكم", sound: "الصوت", slow: "بطيء جدًا", other: "شيء آخر",
      text: "ماذا حدث؟", textHint: "مثلًا: يُغلق عندما أفتح عالمي. قبل ذلك ثبّتُّ Sodium.", textGood: "هل تريد إضافة شيء؟ (اختياري)",
      what_: "اللعبة", java: "Minecraft: Java Edition", itself: "تطبيق Crystall نفسه", happened: "أُغلق {n} وحده. يمكن للسجل أن يوضح السبب. أضف ما كنت تفعله إن أردت.", textLog: "ماذا كنت تفعل؟ (اختياري)", textHintGame: "مثلًا: تُغلق اللعبة عندما أحمّل حملة.",
      game: "إصدار Minecraft", app: "إصدار Crystall", loader: "محمّل المودّات", renderer: "محرك الرسم", device: "جهازك", model: "الطراز (اختياري)", modelHint: "مثلًا iPad Air 5",
      extra: "المودّات أو حزمة الشيدر (اختياري)", choose: "اختر", vanilla: "بدون", auto: "تلقائي",
      log: "إرسال السجل معه", logWeb: "ملف السجل (اختياري)", logSee: "عرض السجل", logNone: "لا يوجد سجل بعد. ابدأ اللعبة مرة وسيكون هنا.",
      logWhy: "يبيّن السجل ما الذي حدث. لا يقرؤه إلا مطوّر Crystall ويُحذف بعد 90 يومًا. تُزال منه الأسماء والعناوين وبيانات تسجيل الدخول قبل الإرسال.",
      what: "يظهر الإصدار ونوع الجهاز والنتيجة فورًا. أما نصك والطراز فيظهران بعد أن يقرأهما المطوّر.",
      send: "إرسال البلاغ", sending: "جارٍ الإرسال…", thanks: "شكرًا، وصل البلاغ.", again: "كتابة بلاغ آخر", close: "إغلاق",
      mended: "تم الإصلاح", mendedIn: "تم الإصلاح في {v}. لم يؤكده اللاعب بعد.", wasFixed: "أُبلغ عنه: «{p}»، وأُصلح في {v}", still: "لم يُحل بعد في {v}",
      find: "1.21.11 أو Legends", findName: "ابحث عن إصدار أو لعبة", allDevices: "كل الأجهزة", allRenderers: "كل محركات الرسم", loading: "جارٍ التحميل…", nobody: "لم يبلغ أحد عن هذا بعد.", none: "لا توجد بلاغات بعد. يمكن أن يكون بلاغك الأول.", noMods: "بدون مودّات", autoRenderer: "محرك رسم تلقائي", others: "آخر",
      fixed: "تم إصلاح ما أبلغت عنه", fixedWhat: "كتبت عن {g}: «{p}». تم إصلاح ذلك في Crystall {v}.", fixedTry: "جرّبه مرة أخرى من فضلك. هل يعمل الآن؟", fixedGet: "لديك {a}. حدّث Crystall ثم جرّبه مرة أخرى.",
      fixedYes: "يعمل", fixedNo: "ليس بعد", fixedGood: "رائع، شكرًا! يقول بلاغك الآن إنه يعمل.", fixedBad: "شكرًا، سننظر فيه مرة أخرى. أكثر ما يساعد بلاغ جديد مع السجل.",
      offline: "خادم البلاغات لا يجيب. حاول لاحقًا من فضلك.", share: "مشاركة السجل بدلًا من ذلك",
      rTitle: "كتابة تقييم", stars: "النجوم", name: "الاسم (اختياري)", nameHint: "ليس اسمك الحقيقي", rText: "ما رأيك في Crystall؟", rSend: "إرسال التقييم", rThanks: "شكرًا لك. يظهر هنا بعد أن يتأكد المطوّر من خلوّه من الإزعاج والإهانات.",
      star: "{n} من 5 نجوم"
    },
    de: {
      title: "Wie läuft es?", sub: "Dein Bericht kommt in eine öffentliche Liste, damit andere sehen, was läuft. Und er hilft, Fehler zu beheben.",
      works: "Läuft", problems: "Hat Probleme", broken: "Läuft nicht", wrong: "Was stimmt nicht?",
      crash: "Es stürzt ab", freeze: "Es friert ein", picture: "Das Bild ist falsch", controls: "Steuerung", sound: "Ton", slow: "Zu langsam", other: "Etwas anderes",
      text: "Was ist passiert?", textHint: "Zum Beispiel: Es schließt sich, wenn ich meine Welt öffne. Davor habe ich Sodium installiert.", textGood: "Noch etwas? (freiwillig)",
      what_: "Spiel", java: "Minecraft: Java Edition", itself: "Die Crystall-App selbst", happened: "{n} hat sich von selbst geschlossen. Mit dem Log lässt sich herausfinden, warum. Schreib gern dazu, was du gerade gemacht hast.", textLog: "Was hast du gerade gemacht? (freiwillig)", textHintGame: "Zum Beispiel: Es schließt sich, sobald ich eine Kampagne lade.", game: "Minecraft-Version", app: "Crystall-Version", loader: "Mod-Loader", renderer: "Renderer", device: "Dein Gerät", model: "Modell (freiwillig)", modelHint: "Zum Beispiel iPad Air 5",
      extra: "Mods oder Shader-Pack (freiwillig)", choose: "Auswählen", vanilla: "Keiner", auto: "Automatisch",
      log: "Log mitschicken", logWeb: "Log-Datei (freiwillig)", logSee: "Log ansehen", logNone: "Es gibt noch kein Log. Starte das Spiel einmal, dann ist es hier.",
      logWhy: "Das Log zeigt, was schiefging. Nur der Entwickler von Crystall kann es lesen, nach 90 Tagen wird es gelöscht. Namen, Adressen und Anmeldedaten werden vor dem Senden entfernt.",
      what: "Version, Geräteart und Ergebnis erscheinen sofort. Dein Text und das Modell erscheinen, nachdem der Entwickler sie gelesen hat.",
      send: "Bericht senden", sending: "Wird gesendet…", thanks: "Danke, der Bericht ist angekommen.", again: "Noch einen schreiben", close: "Schließen",
      mended: "Behoben", mendedIn: "Behoben in {v}. Der Spieler hat es noch nicht bestätigt.", wasFixed: "Gemeldet als „{p}“, behoben in {v}", still: "Immer noch nicht gelöst in {v}",
      find: "1.21.11 oder Legends", findName: "Version oder Spiel suchen", allDevices: "Alle Geräte", allRenderers: "Alle Renderer", loading: "Lädt…", nobody: "Dazu gibt es noch keinen Bericht.", none: "Noch keine Berichte. Deiner kann der erste sein.", noMods: "ohne Mods", autoRenderer: "Automatischer Renderer", others: "Andere",
      fixed: "Dein gemeldeter Fehler ist behoben", fixedWhat: "Du hast zu {g} geschrieben: „{p}“. Das ist in Crystall {v} behoben.", fixedTry: "Bitte probier es noch einmal. Läuft es jetzt?", fixedGet: "Du hast {a}. Aktualisiere Crystall und probier es dann noch einmal.",
      fixedYes: "Es läuft", fixedNo: "Immer noch nicht", fixedGood: "Super, danke! In deinem Bericht steht jetzt, dass es läuft.", fixedBad: "Danke, dann schauen wir es uns noch einmal an. Am meisten hilft ein neuer Bericht mit dem Log.",
      offline: "Der Server für Berichte antwortet nicht. Bitte versuch es später noch einmal.", share: "Stattdessen das Log teilen"
    }
  };
  // The other games, and Crystall itself; everything else is a version of Minecraft: Java Edition
  var GAMES = ["Minecraft Legends", "Minecraft Dungeons", "Minecraft Dungeons II", "Crystall"];
  var LISTS = {
    result: ["works", "problems", "broken"], problem: ["crash", "freeze", "picture", "controls", "sound", "slow", "other"],
    platform: { ipad: "iPad", iphone: "iPhone", android: "Android", windows: "Windows", mac: "Mac", linux: "Linux" },
    loader: { vanilla: 0, fabric: "Fabric", forge: "Forge", neoforge: "NeoForge", quilt: "Quilt", cleanroom: "Cleanroom", other: 0 },
    renderer: { auto: 0, metal: "Crystall Metal", vulkan: "Crystall Vulkan", mobileglues: "MobileGlues", gl4es: "gl4es", angle: "ANGLE", zink: "Zink", ltw: "LTW", kopper: "Kopper", other: 0 }
  };

  // ---------------- the log without what is private ----------------
  function clean(log, names) {
    var hidden = {};
    (names || []).forEach(function (n) { if (n && n.length > 2) hidden[n] = 1; });
    var find = [/Setting user: (\S+)/g, /--username[,=\s]+"?([\w.]{3,})/g, /UUID of player (\S+) is/g, /Logged in as[: ]+([\w.]{3,})/gi, /\b(\w{3,16})\[(?:local|\/[^\]]+)\] logged in/g], m;
    find.forEach(function (f) { while ((m = f.exec(log))) if (!/^(null|the|user|Player|Steve|Alex)$/.test(m[1])) hidden[m[1]] = 1; });
    log = log
      .replace(/eyJ[\w-]{8,}(?:\.[\w-]*){1,4}/g, "(token)")
      .replace(/((?:access|auth|refresh|id|session|client|xbl|xsts|identity)[_-]?token["']?\s*[:=,]?\s*["']?)[^\s"',}]{6,}/gi, "$1(hidden)")
      .replace(/(Session ID is )\S+/g, "$1(hidden)").replace(/(Bearer |XBL3\.0 x=)\S+/gi, "$1(hidden)")
      .replace(/(--(?:uuid|xuid|clientId|userProperties)[,=\s]+)\S+/gi, "$1(hidden)")
      .replace(/([?&](?:[\w-]*token|key|code|sig|signature|secret|password)=)[^&\s"]+/gi, "$1(hidden)")
      .replace(/[\w.+-]+@[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}\b/gi, function (a) { return /\.(?:jar|json|dylib|so|java)$/i.test(a) ? a : "(e-mail)"; })
      .replace(/\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b/gi, "(id)").replace(/\b[0-9a-f]{32}\b/gi, "(id)")
      .replace(/(Connecting to )[^\s,]+(, ?\d+)/g, "$1(server)$2")
      .replace(/(^|[^\w.+@-])((?:\d{1,3}\.){3}\d{1,3})(?![\w.])/g, function (all, before, ip) { return /^(?:127\.|0\.0\.0\.0)/.test(ip) || ip.split(".").some(function (n) { return +n > 255; }) ? all : before + "(address)"; })
      .replace(/(^|[^\w:])(?:[0-9a-f]{1,4}:){5,7}[0-9a-f]{1,4}(?![\w:])/gi, "$1(address)").replace(/(^|[^\w:])(?:[0-9a-f]{1,4}:){2,6}(?::[0-9a-f]{1,4}){1,5}(?![\w:])/gi, "$1(address)").replace(/(^|[^\w:])[0-9a-f]{1,4}:(?::[0-9a-f]{1,4}){2,6}(?![\w:])/gi, "$1(address)")
      .replace(/((?:\/home\/|\/Users\/|[A-Z]:\\+Users\\+))[^\/\\\s"']+/g, "$1(name)")
      .replace(/(\[CHAT\]).*/g, "$1 (hidden)")
      // Steam: numbers of accounts, and the names of the computers at home
      .replace(/\b7656119\d{10}\b/g, "(steam id)").replace(/(\[steam-lan\]).*/g, "$1 (hidden)").replace(/((?:persona|account)[_ -]?(?:name|id)["']?\s*[:=]\s*["']?)[^\s"',;]+/gi, "$1(hidden)");
    Object.keys(hidden).forEach(function (n) {
      log = log.replace(new RegExp("(^|\\W)" + n.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "(?!\\w)", "g"), "$1(player)");
    });
    return log.length > 1400000 ? log.slice(0, 200000) + "\n\n(…)\n\n" + log.slice(-1190000) : log;
  }

  // ---------------- what the app calls things ----------------
  function gameOf(id) {
    id = String(id || "");
    var m;
    if ((m = /^(?:fabric|quilt)-loader-[^-]+-(.+)$/.exec(id))) id = m[1];
    if ((m = /neoforge-(\d+)\.(\d+)/.exec(id))) return +m[1] >= 26 ? m[1] + "." + m[2] : "1." + m[1] + (m[2] === "0" ? "" : "." + m[2]);
    if (/cleanroom/i.test(id)) return "1.12.2";
    m = /\d{2}w\d{2}[a-z]|[abc]?\d{1,2}(?:\.\d{1,3}){1,3}(?:[_-](?:pre|rc|snapshot)-?\d{1,2}|_\d{1,2})?/.exec(id);
    return m ? m[0] : "";
  }
  function loaderOf(id) { var m = /cleanroom|neoforge|forge|fabric|quilt/i.exec(id || ""); return m ? m[0].toLowerCase() : "vanilla"; }
  function rendererOf(name) {
    name = String(name || "auto").toLowerCase();
    if (/crystall_vulkan/.test(name)) return "vulkan";
    var known = ["metal", "mobileglues", "gl4es", "kopper", "zink", "ltw", "angle", "auto"];
    for (var i = 0; i < known.length; i++) if (name.indexOf(known[i]) >= 0) return known[i];
    return "other";
  }

  // ---------------- the server ----------------
  var address = null;
  function server() {
    if (!address) address = fetch(window.CRYSTALL_SERVER || PLACE, { cache: "no-cache", referrerPolicy: "no-referrer" }).then(function (r) { return r.json(); }).then(function (s) {
      if (!/^(https:\/\/[\w.-]+\.workers\.dev|http:\/\/localhost:\d+)$/.test(s.api)) throw new Error("not online yet");
      return s.api;
    });
    address.catch(function () { address = null; });
    return address;
  }
  function call(path, data) {
    return server().then(function (at) {
      // As text: a page of the app may send that without asking first
      return fetch(at + "/api/" + path, data ? { method: "POST", body: JSON.stringify(data), referrerPolicy: "no-referrer" } : { referrerPolicy: "no-referrer" });
    }).then(function (r) { return r.json().then(function (d) { if (!r.ok) { var e = new Error(d.error); e.said = true; throw e; } return d; }); });
  }

  // ---------------- the reports of this device: [[id, ticket], ...] ----------------
  // An app keeps them itself (info.keep, info.drop), the website keeps them in the browser
  var OWN = "crystall.reports", own = {
    all: function () { try { var l = JSON.parse(localStorage.getItem(OWN) || "[]"); return Array.isArray(l) ? l : []; } catch (e) { return []; } },
    set: function (l) { try { localStorage.setItem(OWN, JSON.stringify(l.slice(-20))); } catch (e) { /* then nobody is asked later */ } },
    keep: function (one) { own.set(own.all().concat([one])); },
    drop: function (id) { own.set(own.all().filter(function (r) { return r[0] !== id; })); }
  };

  // ---------------- building blocks ----------------
  var CSS = ".cr{--c:var(--card,#221c2a);--f:var(--field,rgba(127,120,140,.2));--t:var(--label,#f6f2fa);--s:var(--label2,#c5bbd1);--a:var(--accent-fill,#8b46c8);--l:var(--sep,#4a3e58);--good:#57d47c;--mid:#ffb84d;--bad:#ff7d76;--new:#6fb3ff;color:var(--t);font-size:16px;line-height:1.45;text-align:start}"
    + ":root:not(.dark) .cr.app{--good:#1c7a36;--mid:#8f4a00;--bad:#c0271f;--new:#1f5fae}@media(prefers-color-scheme:dark){:root:not(.light) .cr.app{--good:#57d47c;--mid:#ffb84d;--bad:#ff7d76;--new:#6fb3ff}}"
    + ".cr *{box-sizing:border-box}.cr h3{font-size:22px;margin:0 0 6px;line-height:1.2}.cr p{margin:0}.cr .soft{color:var(--s);font-size:15px;max-width:44em}"
    + ".cr label,.cr legend{display:block;font-weight:600;font-size:15px;margin:0 0 7px;padding:0}.cr fieldset{border:0;margin:20px 0 0;padding:0;min-width:0}.cr .f{margin-top:20px}"
    + ".cr input:not([type=checkbox]):not([type=radio]),.cr select,.cr textarea{width:100%;min-height:46px;padding:10px 13px;border:1px solid var(--l);border-radius:10px;background:var(--f);color:var(--t);font:inherit;font-size:16px;-webkit-user-select:text;user-select:text;-webkit-appearance:none;appearance:none}"
    + ".cr textarea{min-height:110px;resize:vertical;display:block}.cr select{background-image:linear-gradient(45deg,transparent 50%,currentColor 50%),linear-gradient(-45deg,transparent 50%,currentColor 50%);background-size:6px 6px;background-position:right 19px center,right 13px center;background-repeat:no-repeat;padding-right:36px}.cr select option{color:#111;background:#fff}"
    + ".cr .two{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,220px),1fr));gap:18px 16px;margin-top:20px}"
    + ".cr .chips{display:flex;flex-wrap:wrap;gap:8px}.cr .chip{position:relative;margin:0;font-weight:400;font-size:16px}.cr .chip input{position:absolute;inset:0;opacity:0;width:100%;height:100%;margin:0;cursor:pointer}"
    + ".cr .chip span{display:flex;align-items:center;gap:9px;min-height:46px;padding:9px 17px;border-radius:10px;background:var(--f);border:2px solid transparent}.cr .chip input:checked+span{border-color:var(--a);font-weight:600}.cr .chip input:focus-visible+span,.cr :focus-visible{outline:3px solid var(--a);outline-offset:2px}"
    + ".cr i.dot{width:11px;height:11px;border-radius:50%;flex:none;display:inline-block}.cr .works{background:var(--good)}.cr .problems{background:var(--mid)}.cr .broken{background:var(--bad)}.cr .mended{background:var(--new)}"
    + ".cr .go{min-height:50px;padding:11px 28px;border-radius:99px;border:0;background:var(--a);color:#fff;font:inherit;font-weight:600;cursor:pointer}.cr .go:disabled{opacity:.6}.cr .plain{min-height:50px;padding:11px 22px;border-radius:99px;border:0;background:var(--f);color:var(--t);font:inherit;font-weight:600;cursor:pointer}"
    + ".cr .end{display:flex;flex-wrap:wrap;gap:10px;margin-top:24px}.cr .say{margin-top:14px;font-weight:600}.cr .say.no{color:var(--bad)}.cr .say:empty{display:none}"
    + ".cr .check{display:flex;align-items:center;gap:11px;min-height:44px;margin:0}.cr .check input{width:22px;height:22px;accent-color:var(--a);margin:0;flex:none}"
    + ".cr details summary{cursor:pointer;padding:12px 0;font-weight:600}.cr pre{margin:0;max-height:300px;overflow:auto;padding:12px;border-radius:10px;background:var(--f);font:12px/1.5 ui-monospace,Menlo,Consolas,monospace;white-space:pre-wrap;overflow-wrap:anywhere;-webkit-user-select:text;user-select:text}"
    + ".cr .stars{display:inline-flex;flex-direction:row-reverse}.cr .stars label{position:relative;margin:0;cursor:pointer;font-size:38px;line-height:1.1;color:var(--l);padding:0 3px}.cr .stars input{position:absolute;opacity:0;inset:0}.cr .stars label.on{color:#f3b63f}.cr .stars label:focus-within{outline:3px solid var(--a);border-radius:8px}"
    + ".cr .entries{margin-top:18px;border-radius:14px;overflow:hidden;background:var(--c)}.cr .entries>details{border-bottom:1px solid var(--l)}.cr .entries>details:last-child{border:0}"
    + ".cr .entries summary{display:grid;grid-template-columns:minmax(90px,1fr) 2fr auto;gap:6px 18px;align-items:center;padding:15px 18px;list-style:none}.cr .entries summary::-webkit-details-marker{display:none}.cr .entries summary b{font-size:17px}"
    + ".cr .bar{display:flex;gap:3px;height:8px}.cr .bar i{border-radius:4px;min-width:5px}.cr .badge{display:inline-flex;gap:8px;align-items:center;justify-content:flex-end;font-size:15px;min-width:128px}"
    + ".cr .in{padding:0 18px 18px}.cr .one{padding:12px 0;border-top:1px solid var(--l)}.cr .one p{white-space:pre-wrap;overflow-wrap:anywhere;margin-top:5px}"
    + ".cr .fixed{margin:0 0 16px;padding:18px 20px;border-radius:16px;background:var(--c)}.cr .fixed h3{font-size:19px}.cr .fixed .end{margin-top:14px}"
    + ".cr .tools{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,200px),1fr));gap:12px;margin-top:26px}.cr .sum{display:flex;flex-wrap:wrap;gap:8px 26px;margin-top:22px;font-size:16px}.cr .sum span{display:inline-flex;gap:9px;align-items:center}"
    + "@media(max-width:560px){.cr .entries summary{grid-template-columns:1fr auto}.cr .bar{grid-row:2;grid-column:1/-1}}[hidden]{display:none!important}";
  function make(tag, more, inside) {
    var e = document.createElement(tag);
    for (var k in more || {}) if (more[k] != null) { if (k === "text") e.textContent = more[k]; else if (k === "cls") e.className = more[k]; else if (k.slice(0, 2) === "on") e[k] = more[k]; else e.setAttribute(k, more[k]); }
    (inside || []).forEach(function (c) { if (c) e.appendChild(typeof c === "string" ? document.createTextNode(c) : c); });
    return e;
  }
  var ids = 0;
  function start(host, info) {
    if (!document.getElementById("cr-css")) { var s = make("style", { id: "cr-css", text: CSS }); document.head.appendChild(s); }
    var L = T[(info.lang || "en").slice(0, 2)] || T.en, box = make("div", { cls: "cr" + (info.inApp ? " app" : "") });
    if (L === T.ar) box.dir = "rtl";
    host.textContent = "";
    host.appendChild(box);
    return { box: box, t: function (k) { return L[k] || T.en[k] || k; } };
  }
  function field(name, control) { control.id = control.id || "cr" + (++ids); return make("div", { cls: "f" }, [make("label", { "for": control.id, text: name }), control]); }
  function choice(list, t, first) {
    var e = make("select");
    if (first) e.appendChild(make("option", { value: "", text: first }));
    for (var k in list) e.appendChild(make("option", { value: k, text: list[k] || t(k) }));
    return e;
  }
  function chips(name, legend, list, t, dot, change) {
    var group = "cr" + (++ids);
    return make("fieldset", {}, [make("legend", { text: legend }), make("div", { cls: "chips" }, list.map(function (k) {
      return make("label", { cls: "chip" }, [make("input", { type: "radio", name: group, value: k, onchange: function () { change(k); } }), make("span", {}, [dot ? make("i", { cls: "dot " + k }) : null, t(k)])]);
    }))]);
  }

  /** info: { inApp, lang, platform, device, os, app, version (the id of the profile's version), renderer, log, names, close, share,
      game (one of GAMES, when it is not Minecraft: Java Edition), gameLog (the log of Legends and Dungeons), crashed (it just closed by itself) } */
  function form(host, info) {
    var ui = start(host, info), t = ui.t, said = { result: info.crashed ? "broken" : "", problem: info.crashed ? "crash" : "" }, logs = {}, log = "";
    var problems = chips("problem", t("wrong"), LISTS.problem, t, false, function (k) { said.problem = k; });
    problems.hidden = !info.crashed;
    var text = make("textarea", { maxlength: 2000 }), textField = field(t("text"), text);
    var results = chips("result", t("title"), LISTS.result, t, true, function (k) {
      said.result = k;
      problems.hidden = k === "works";
      words();
    });
    function words() {
      var good = said.result === "works";
      textField.firstChild.textContent = t(good ? "textGood" : log && (!with_ || with_.checked) ? "textLog" : "text");
      text.placeholder = good ? "" : t(isJava() ? "textHint" : "textHintGame");
    }
    results.style.marginTop = "0";
    results.firstChild.style.cssText = "font-size:22px;margin-bottom:6px";
    results.insertBefore(make("p", { cls: "soft", text: t("sub"), style: "margin-bottom:14px" }), results.lastChild);
    if (info.crashed) {
      results.querySelector("[value=broken]").checked = problems.querySelector("[value=crash]").checked = true;
      results.childNodes[1].textContent = t("happened").replace("{n}", info.game && info.game !== "Crystall" ? info.game : info.game ? "Crystall" : "Minecraft");
    }
    var which = make("select", { onchange: function () { turn(); } }, [make("option", { value: "", text: t("java") })].concat(GAMES.filter(function (g) { return g === "Crystall" || !/android|windows|mac|linux/.test(info.platform || ""); }).map(function (g) { return make("option", { value: g, text: g === "Crystall" ? t("itself") : g }); })));
    which.value = info.game || "";
    function isJava() { return !which.value; }
    var game = make("input", { value: gameOf(info.version), placeholder: "1.21.11", autocomplete: "off", autocapitalize: "off", spellcheck: "false", maxlength: 24 });
    var app = make("input", { value: info.app || "", placeholder: "1.0b117", autocomplete: "off", autocapitalize: "off", spellcheck: "false", maxlength: 24 });
    var loader = choice(LISTS.loader, t, info.version ? null : t("choose")), renderer = choice(LISTS.renderer, t, info.version ? null : t("choose")), platform = choice(LISTS.platform, t, t("choose"));
    if (info.version) { loader.value = loaderOf(info.version); renderer.value = rendererOf(info.renderer); }
    if (info.platform) platform.value = info.platform;
    var model = make("input", { placeholder: t("modelHint"), value: info.device || "", maxlength: 60 }), extra = make("input", { maxlength: 160, placeholder: "Sodium, Iris, BSL" });
    var seen = make("pre"), see = make("details", { ontoggle: function () { if (see.open) seen.textContent = log; } }, [make("summary", { text: t("logSee") }), seen]), with_ = null, logField, logSays;
    see.hidden = true;
    if (info.inApp) {
      with_ = make("input", { type: "checkbox", onchange: function () { words(); } });
      logSays = make("p", { cls: "soft" });
      logField = make("div", { cls: "f" }, [make("label", { cls: "check" }, [with_, t("log")]), logSays, see]);
    } else {
      var file = make("input", { type: "file", accept: ".txt,.log,text/plain", onchange: function () {
        var f = file.files[0]; log = ""; see.hidden = true; see.open = false;
        words();
        if (f) f.slice(Math.max(0, f.size - 4e6)).text().then(function (s) { log = clean(s, []); see.hidden = !log; words(); });
      } });
      logField = field(t("logWeb"), file);
      logField.appendChild(make("p", { cls: "soft", text: t("logWhy"), style: "margin-top:8px" }));
      logField.appendChild(see);
    }
    var say = make("p", { cls: "say", role: "status" }), go = make("button", { cls: "go", type: "submit", text: t("send") }), end = make("div", { cls: "end" }, [go]);
    if (info.close) end.appendChild(make("button", { cls: "plain", type: "button", text: t("close"), onclick: info.close }));
    var java = [field(t("game"), game), field(t("loader"), loader), field(t("renderer"), renderer), field(t("extra"), extra)];
    // Only Minecraft: Java Edition has versions, mod loaders and renderers; the other games have a log of their own
    function turn() {
      java.forEach(function (f) { f.hidden = !isJava(); });
      if (info.inApp) {
        var from = isJava() || which.value === "Crystall" ? "log" : "gameLog";
        if (logs[from] == null) logs[from] = info[from] ? clean(info[from], info.names) : "";
        log = logs[from];
        with_.checked = !!log; with_.disabled = !log;
        logSays.textContent = t(log ? "logWhy" : "logNone");
        see.hidden = !log; see.open = false;
      }
      words();
    }
    var all = make("form", { novalidate: "", onsubmit: function (e) {
      e.preventDefault();
      say.className = "say"; say.textContent = ""; go.disabled = true; go.textContent = t("sending");
      call("report", { result: said.result, problem: said.problem, platform: platform.value, app: app.value.trim(), game: which.value || game.value.trim(), loader: isJava() ? loader.value : "", renderer: isJava() ? renderer.value : "",
        device: [model.value.trim(), info.os].filter(Boolean).join(", "), extra: isJava() ? extra.value : "", text: text.value, log: !with_ || with_.checked ? log : "" }).then(function (d) {
        if (d && d.ticket) (info.inApp ? info.keep || function () {} : own.keep)([d.id, d.ticket]);
        ui.box.textContent = "";
        var close = info.close && make("button", { cls: "go", type: "button", text: t("close"), onclick: info.close });
        ui.box.appendChild(make("h3", { text: t("thanks"), tabindex: "-1" }));
        ui.box.appendChild(make("div", { cls: "end" }, [close, make("button", { cls: "plain", type: "button", text: t("again"), onclick: function () { form(host, info); } })]));
        ui.box.firstChild.focus();
        if (info.sent) info.sent();
      }).catch(function (e) {
        go.disabled = false; go.textContent = t("send");
        say.className = "say no"; say.textContent = e.said ? e.message : t("offline");
        if (!e.said && info.share && !end.querySelector(".share")) end.appendChild(make("button", { cls: "plain share", type: "button", text: t("share"), onclick: info.share }));
      });
    } }, [results, problems, textField, field(t("what_"), which),
      make("div", { cls: "two" }, [java[0], java[1], java[2], field(t("app"), app), info.platform ? null : field(t("device"), platform), field(t("model"), model)]),
      java[3], logField, make("p", { cls: "soft", text: t("what"), style: "margin-top:20px" }), say, end]);
    Array.prototype.forEach.call(all.querySelectorAll(".two .f"), function (f) { f.style.margin = "0"; });
    ui.box.appendChild(all);
    turn();
  }

  // ---------------- what you reported is fixed ----------------
  function before(a, b) {
    var x = (a.match(/\d+/g) || []).map(Number), y = (b.match(/\d+/g) || []).map(Number);
    for (var i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) < (y[i] || 0);
    return false;
  }
  /** Asks about the reports of this device and draws a card for each that is fixed. info: { inApp, lang, platform, app, reports, drop, report (opens a new one) } */
  function news(host, info) {
    var reports = info.inApp ? info.reports || [] : own.all(), drop = info.inApp ? info.drop : own.drop;
    if (!reports.length) return Promise.resolve(0);
    return call("mine", { reports: reports }).then(function (d) {
      var ui = null, n = 0;
      d.reports.forEach(function (r) {
        if (r.state === "done" || r.state === "gone") return drop(r.id);
        if (r.state !== "fixed") return;
        ui = ui || start(host, info); n++;
        var t = ui.t, ticket = reports.filter(function (o) { return o[0] === r.id; })[0][1], game = r.game === "Crystall" ? t("itself") : GAMES.indexOf(r.game) < 0 ? "Minecraft " + r.game : r.game;
        // A log of another device can be reported, too: its versions are not the ones of this app
        var old = info.app && info.platform === r.platform && before(info.app, r.fixed), say = make("p", { cls: "say", role: "status" }), end = make("div", { cls: "end" });
        function answer(works) {
          return function () {
            var all = end.querySelectorAll("button");
            all[0].disabled = all[1].disabled = true; say.className = "say"; say.textContent = "";
            call("again", { id: r.id, ticket: ticket, works: works, app: info.platform === r.platform ? info.app || "" : "" }).then(function () {
              if (works) drop(r.id);
              what.textContent = t(works ? "fixedGood" : "fixedBad"); end.textContent = "";
              if (works) return end.remove();
              what.previousSibling.remove();
              if (info.report) end.appendChild(make("button", { cls: "go", type: "button", text: t("send"), onclick: info.report }));
              else end.remove();
            }).catch(function (e) { all[0].disabled = all[1].disabled = false; say.className = "say no"; say.textContent = e.said ? e.message : t("offline"); });
          };
        }
        var what = make("p", { cls: "soft", role: "status", text: t("fixedWhat").replace("{g}", game).replace("{p}", t(r.problem || r.result)).replace("{v}", r.fixed) + " " + t(old ? "fixedGet" : "fixedTry").replace("{a}", info.app || "") });
        if (!old) [["fixedYes", true, "go"], ["fixedNo", false, "plain"]].forEach(function (b) { end.appendChild(make("button", { cls: b[2], type: "button", text: t(b[0]), onclick: answer(b[1]) })); });
        ui.box.appendChild(make("section", { cls: "fixed" }, [make("h3", { text: t("fixed") }), what, say, old ? null : end]));
      });
      return n;
    });
  }

  // ---------------- the list ----------------
  function dateOf(n, lang) { return new Date(n).toLocaleDateString(lang === "ar" ? "ar-u-nu-latn" : lang || "en", { day: "numeric", month: "short", year: "numeric" }); }
  function newer(a, b) {
    // The other games before the versions of Minecraft: Java Edition
    var ga = GAMES.indexOf(a), gb = GAMES.indexOf(b);
    if (ga >= 0 || gb >= 0) return ga < 0 ? 1 : gb < 0 ? -1 : ga - gb;
    function parts(s) { return (s.match(/\d+/g) || []).map(Number); }
    // Snapshots and very old versions after the numbered ones
    var oa = /^\d+\./.test(a) ? 0 : 1, ob = /^\d+\./.test(b) ? 0 : 1, x = parts(a), y = parts(b);
    if (oa !== ob) return oa - ob;
    for (var i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (y[i] || 0) - (x[i] || 0);
    return a < b ? 1 : -1;
  }
  // mended: reported as broken and fixed since, but the player has not said yet that it works
  var STATES = ["works", "mended", "problems", "broken"];
  function verdict(n) {
    var bad = n.problems + n.broken, all = n.works + n.mended + bad;
    if ((n.works + n.mended) * 2 >= all && n.works + n.mended >= n.broken) return n.works >= n.mended ? "works" : "mended";
    return n.broken * 2 > all ? "broken" : "problems";
  }
  function list(host, info) {
    var ui = start(host, info || {}), t = ui.t, rows = [];
    function label(kind, k) { return LISTS[kind][k] || (k === "vanilla" ? t("noMods") : k === "auto" ? t("autoRenderer") : k === "other" ? t("others") : ""); }
    var find = make("input", { type: "search", placeholder: t("find"), "aria-label": t("findName") }), device = choice(LISTS.platform, t, t("allDevices")), renderer = choice(LISTS.renderer, function (k) { return label("renderer", k); }, t("allRenderers"));
    device.setAttribute("aria-label", t("device")); renderer.setAttribute("aria-label", t("renderer"));
    var sum = make("div", { cls: "sum" }), entries = make("div", { cls: "entries" }), note = make("p", { cls: "soft", role: "status", style: "margin-top:18px", text: t("loading") });
    [make("div", { cls: "tools" }, [find, device, renderer]), sum, note, entries].forEach(function (e) { ui.box.appendChild(e); });
    function draw() {
      var games = {}, total = { works: 0, mended: 0, problems: 0, broken: 0 }, want = find.value.trim().toLowerCase();
      rows.forEach(function (r) {
        if (want && (GAMES.indexOf(r.game) < 0 ? r.game.toLowerCase().indexOf(want) !== 0 : r.game.toLowerCase().indexOf(want) < 0) || device.value && r.platform !== device.value || renderer.value && r.renderer !== renderer.value || total[r.result] == null) return;
        var g = games[r.game] = games[r.game] || { works: 0, mended: 0, problems: 0, broken: 0 }, mended = r.fixed || 0;
        g[r.result] += r.n - mended; total[r.result] += r.n - mended;
        g.mended += mended; total.mended += mended;
      });
      sum.textContent = ""; entries.textContent = "";
      STATES.forEach(function (k) { if (k !== "mended" || total[k]) sum.appendChild(make("span", {}, [make("i", { cls: "dot " + k }), t(k) + " ", make("b", { text: total[k] })])); });
      var names = Object.keys(games).sort(newer);
      entries.hidden = !names.length; sum.hidden = !rows.length;
      note.hidden = !!names.length;
      note.textContent = t(rows.length ? "nobody" : "none");
      names.forEach(function (name) {
        var g = games[name], all = g.works + g.mended + g.problems + g.broken, is = verdict(g), inside = make("div", { cls: "in" }), open = make("details", { ontoggle: function () {
          if (!open.open || inside.firstChild) return;
          inside.appendChild(make("p", { cls: "soft", text: t("loading") }));
          call("version?game=" + encodeURIComponent(name)).then(function (d) {
            inside.textContent = "";
            d.reports.filter(function (r) { return (!device.value || r.platform === device.value) && (!renderer.value || r.renderer === renderer.value); }).forEach(function (r) {
              var wrong = r.problem ? t(r.problem) : t(r.result), mended = r.fixed && !r.answer && r.result !== "works";
              inside.appendChild(make("div", { cls: "one" }, [make("div", {}, [make("i", { cls: "dot " + (mended ? "mended" : r.result), style: "margin-inline-end:9px" }), make("b", { text: r.result === "works" ? t("works") : mended ? t("mended") + ": " + wrong : wrong })]),
                make("div", { cls: "soft", text: [r.device || label("platform", r.platform), label("loader", r.loader), label("renderer", r.renderer), r.extra, r.app && "Crystall " + r.app, dateOf(r.made, (info || {}).lang)].filter(Boolean).join(" · ") }), r.fixed && (mended || r.was || r.answer > 1) ? make("div", { cls: "soft", text: t(mended ? "mendedIn" : r.result === "works" ? "wasFixed" : "still").replace("{p}", t(r.was.split("/")[1] || r.was.split("/")[0])).replace("{v}", r.fixed) }) : null, r.text ? make("p", { text: r.text }) : null]));
            });
          }).catch(function () { inside.textContent = ""; inside.appendChild(make("p", { cls: "soft", text: ui.t("offline") })); });
        } }, [make("summary", {}, [make("b", { text: name === "Crystall" ? t("itself") : name }), make("span", { cls: "bar", role: "img", "aria-label": STATES.map(function (k) { return t(k) + " " + g[k]; }).join(", ") }, STATES.map(function (k) { return g[k] ? make("i", { cls: k, style: "flex:" + g[k] }) : null; })),
          make("span", { cls: "badge" }, [make("i", { cls: "dot " + is }), t(is) + " (" + all + ")"])]), inside]);
        entries.appendChild(open);
      });
    }
    find.oninput = device.onchange = renderer.onchange = draw;
    function load() { return call("list").then(function (d) { rows = d.rows; draw(); }).catch(function (e) { note.hidden = false; note.textContent = ui.t("offline"); entries.hidden = sum.hidden = true; throw e; }); }
    return { load: load };
  }

  // ---------------- reviews ----------------
  function stars(n) { return make("span", { role: "img", "aria-label": n + " of 5 stars", style: "color:#f3b63f;letter-spacing:2px;font-size:19px", text: "★★★★★".slice(0, n) + "☆☆☆☆☆".slice(0, 5 - n) }); }
  function review(host, info) {
    var ui = start(host, info || {}), t = ui.t, given = 0, group = "cr" + (++ids), labels = [];
    for (var i = 5; i > 0; i--) (function (n) {
      labels.push(make("label", { "data-n": n }, [make("input", { type: "radio", name: group, value: n, "aria-label": t("star").replace("{n}", n), onchange: function () { given = n; labels.forEach(function (l) { l.className = +l.getAttribute("data-n") <= n ? "on" : ""; }); } }), "★"]));
    })(i);
    var text = make("textarea", { maxlength: 800 }), name = make("input", { maxlength: 30, placeholder: t("nameHint"), autocomplete: "off" }), platform = choice(LISTS.platform, t, t("choose"));
    var say = make("p", { cls: "say", role: "status" }), go = make("button", { cls: "go", type: "submit", text: t("rSend") });
    ui.box.appendChild(make("form", { novalidate: "", onsubmit: function (e) {
      e.preventDefault(); say.className = "say"; say.textContent = ""; go.disabled = true;
      call("review", { stars: given, name: name.value, platform: platform.value, text: text.value }).then(function () {
        ui.box.textContent = ""; ui.box.appendChild(make("p", { cls: "say", text: t("rThanks") }));
      }).catch(function (e) { go.disabled = false; say.className = "say no"; say.textContent = e.said ? e.message : t("offline"); });
    } }, [make("fieldset", { style: "margin:0" }, [make("legend", { text: t("stars") }), make("div", { cls: "stars" }, labels)]), field(t("rText"), text), make("div", { cls: "two" }, [field(t("device"), platform), field(t("name"), name)]), say, make("div", { cls: "end" }, [go])]));
    Array.prototype.forEach.call(ui.box.querySelectorAll(".two .f"), function (f) { f.style.margin = "0"; });
  }

  window.CrystallReport = { form: form, news: news, list: list, review: review, clean: clean, server: server, call: call, stars: stars, games: GAMES, gameOf: gameOf, loaderOf: loaderOf, rendererOf: rendererOf, dateOf: dateOf, platform: LISTS.platform };
})();
