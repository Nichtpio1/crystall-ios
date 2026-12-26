/* Crystall "Mods & more": search Modrinth and CurseForge, show a project, install it into a profile.
   Network requests, downloads and files all go through the app (window.webkit.messageHandlers.crystall),
   which only talks to the Modrinth and CurseForge APIs and their download servers. */
(function () {
  "use strict";

  var MR = "https://api.modrinth.com/v2";
  var CF = "https://api.curseforge.com/v1";
  var CF_GAME = 432;
  var PAGE = 24;

  var TYPES = [
    { id: "mod", mr: "mod", cf: 6 },
    { id: "resourcepack", mr: "resourcepack", cf: 12 },
    { id: "shader", mr: "shader", cf: 6552 },
    { id: "datapack", mr: "datapack", cf: 6945 },
    { id: "world", mr: null, cf: 17 },
    { id: "modpack", mr: "modpack", cf: 4471 }
  ];
  var CF_SORT = { relevance: 2, downloads: 6, updated: 3, newest: 11 };
  var CF_LOADER = { forge: 1, fabric: 4, quilt: 4, neoforge: 6 };
  var LOADER_NAME = { fabric: "Fabric", quilt: "Quilt", forge: "Forge", neoforge: "NeoForge" };

  var T = {
    en: {
      title: "Mods & more", installTo: "Install to",
      t_mine: "My mods", search_mine: "Search my mods", modCount: "{k} mods", offCount: "{k} off", checking: "Looking for updates…", canUpdate: "{k} update(s) ready", upToDate: "Everything is up to date",
      allOff: "Turn all off", allOn: "Turn all on", updateAll: "Update all ({k})", updating: "Updating {i} of {k}: {n}", updatedMods: "{k} mod(s) updated.", notUpdated: "Not updated: {l}",
      offTitle: "Turn off {n}?", offText: "These do not work without it: {l}", offAlso: "Turn {k} off", alsoOn: "Also turned on, because it is needed: {l}",
      noMods: "No mods yet", noModsText: "Mods you install show up here. You can turn them off, update and remove them.", findMods: "Find mods", turnOff: "Turn off", turnOn: "Turn on",
      t_mod: "Mods", t_resourcepack: "Resource packs", t_shader: "Shaders", t_datapack: "Data packs", t_world: "Worlds", t_modpack: "Modpacks",
      search_mod: "Search mods", search_resourcepack: "Search resource packs", search_shader: "Search shaders",
      search_datapack: "Search data packs", search_world: "Search worlds", search_modpack: "Search modpacks",
      s_relevance: "Relevance", s_downloads: "Downloads", s_updated: "Updated", s_newest: "Newest",
      compat: "For {p}", compatAny: "All versions",
      by: "by {a}", install: "Install", installed: "Installed", update: "Update", website: "Website", remove: "Remove",
      working: "Getting ready", downloads: "{n} downloads", followers: "{n} followers", updatedAgo: "Updated {d}",
      back: "Back", about: "Description", versions: "Versions", gallery: "Images",
      onlyCompat: "Only versions for {p}", allVersions: "All versions", showAll: "Show all",
      noVersions: "No versions for {p}.", noVersionsAll: "No downloadable versions.",
      noResults: "Nothing found", noResultsText: "Try another search, or turn off “{c}” to see all versions.",
      noResultsPlain: "Try another search.",
      noWorldsMr: "Modrinth has no worlds", noWorldsMrText: "Worlds are on CurseForge.", toCurseForge: "Switch to CurseForge",
      cfKeyTitle: "CurseForge needs an API key",
      cfKeyText: "CurseForge only lets apps use its catalogue with a personal key. It is free and stays on this device.",
      cfKeyStep1: "Sign in at console.curseforge.com.", cfKeyStep2: "Open “API Keys” and copy your key.", cfKeyStep3: "Paste it here.",
      cfKeySave: "Save", cfKeyOpen: "Open console.curseforge.com", cfKeyBad: "CurseForge did not accept this key.",
      cfKeyChecking: "Checking…", cfKeyChange: "Change CurseForge key", cfKeyRemove: "Remove key", cfKeySaved: "CurseForge key saved",
      data: "Data from {s}",
      wrongLoader: "{k} mod(s) in {p} are for another mod loader and do not work: {l}", swap: "Get the {l} versions",
      swapping: "Getting the right versions… {i} of {k}", swapped: "{k} mod(s) replaced.", swapLeft: "Not replaced: {l}",
      crystallMod: "Crystall mod", crystallModText: "New menus, a HUD, zoom and full brightness for Minecraft. Crystall Metal and Bobby are inside.",
      crystallModOn: "It starts with {p} the next time you play.", crystallModOff: "{p} plays without it.",
      vanillaMods: "{p} has no mod loader. Mods need a Fabric, Quilt, Forge or NeoForge profile.",
      shaderHint: "Shader packs need Iris (Fabric) or Oculus (Forge) in the profile.", findIris: "Find Iris", shaderOptiFine: "Shader packs for Minecraft {v} need OptiFine. Get it from its own page; Crystall makes a profile of it.", getOptiFine: "Get OptiFine",
      datapackInfo: "Data packs are added to one of the profile’s worlds.",
      worldInfo: "Worlds are saved in the profile’s saves folder.",
      modpackInfo: "A modpack gets its own new profile. Fabric and Quilt modpacks are supported.",
      cfModpacks: "CurseForge modpacks can’t be installed yet. Use Modrinth, or open the website.",
      installedIn: "“{n}” is installed in {p}.", plusDeps: "Also installed {k} required mod(s).",
      depsMissing: "Couldn’t get these required mods: {l}",
      noCompatible: "No version of this for {p}.",
      blocked: "The author only allows downloads on the CurseForge website.",
      modpackLoader: "Only Fabric and Quilt modpacks can be installed.",
      modpackStarted: "Installing “{n}” as a new profile…",
      pickWorld: "Add to which world?", noWorlds: "This profile has no worlds yet. Play once and create one.",
      removeTitle: "Remove “{n}”?", removeFile: "{f} will be deleted from the profile.", removeWorld: "The world “{f}” will be deleted for good.",
      removed: "“{n}” removed.", cancel: "Cancel", ok: "OK",
      noProfile: "Create a profile first.", pickProfile: "Install to",
      errNetwork: "Can’t reach {s}.", errServer: "{s} answered with error {c}.", errNotFound: "Not found.",
      retry: "Try again", updateTo: "Update available: {v}", installedVersion: "Installed: {v}",
      openFolder: "Open folder", video: "Video", required: "Requires: {l}"
    },
    ar: {
      title: "المودّات والمزيد", installTo: "التثبيت في",
      t_mine: "مودّاتي", search_mine: "البحث في مودّاتي", modCount: "المودّات: {k}", offCount: "متوقفة: {k}", checking: "جارٍ البحث عن تحديثات…", canUpdate: "تحديثات جاهزة: {k}", upToDate: "كل شيء محدّث",
      allOff: "إيقاف الكل", allOn: "تشغيل الكل", updateAll: "تحديث الكل ({k})", updating: "جارٍ تحديث {i} من {k}: {n}", updatedMods: "المودّات المحدّثة: {k}.", notUpdated: "لم تُحدَّث: {l}",
      offTitle: "إيقاف {n}؟", offText: "هذه لا تعمل بدونه: {l}", offAlso: "إيقاف {k}", alsoOn: "تم تشغيل هذه أيضًا لأنها مطلوبة: {l}",
      noMods: "لا توجد مودّات بعد", noModsText: "تظهر هنا المودّات التي تثبّتها. يمكنك إيقافها وتحديثها وإزالتها.", findMods: "البحث عن مودّات", turnOff: "إيقاف", turnOn: "تشغيل",
      t_mod: "المودّات", t_resourcepack: "حزم الموارد", t_shader: "الشيدر", t_datapack: "حزم البيانات", t_world: "العوالم", t_modpack: "حزم المودّات",
      search_mod: "البحث عن مودّات", search_resourcepack: "البحث عن حزم موارد", search_shader: "البحث عن حزم شيدر",
      search_datapack: "البحث عن حزم بيانات", search_world: "البحث عن عوالم", search_modpack: "البحث عن حزم مودّات",
      s_relevance: "الصلة", s_downloads: "التنزيلات", s_updated: "آخر تحديث", s_newest: "الأحدث",
      compat: "لـ {p}", compatAny: "كل الإصدارات",
      by: "من {a}", install: "تثبيت", installed: "مثبّت", update: "تحديث", website: "الموقع", remove: "إزالة",
      working: "جارٍ التحضير", downloads: "{n} تنزيل", followers: "{n} متابع", updatedAgo: "آخر تحديث {d}",
      back: "رجوع", about: "الوصف", versions: "الإصدارات", gallery: "الصور",
      onlyCompat: "إصدارات {p} فقط", allVersions: "كل الإصدارات", showAll: "عرض الكل",
      noVersions: "لا توجد إصدارات لـ {p}.", noVersionsAll: "لا توجد إصدارات قابلة للتنزيل.",
      noResults: "لا توجد نتائج", noResultsText: "جرّب بحثًا آخر، أو أوقف «{c}» لرؤية كل الإصدارات.",
      noResultsPlain: "جرّب بحثًا آخر.",
      noWorldsMr: "لا توجد عوالم على Modrinth", noWorldsMrText: "العوالم موجودة على CurseForge.", toCurseForge: "الانتقال إلى CurseForge",
      cfKeyTitle: "يحتاج CurseForge إلى مفتاح API",
      cfKeyText: "لا يسمح CurseForge للتطبيقات باستخدام فهرسه إلا بمفتاح شخصي. وهو مجاني ويبقى على هذا الجهاز.",
      cfKeyStep1: "سجّل الدخول على console.curseforge.com.", cfKeyStep2: "افتح «API Keys» وانسخ مفتاحك.", cfKeyStep3: "الصقه هنا.",
      cfKeySave: "حفظ", cfKeyOpen: "فتح console.curseforge.com", cfKeyBad: "لم يقبل CurseForge هذا المفتاح.",
      cfKeyChecking: "جارٍ الفحص…", cfKeyChange: "تغيير مفتاح CurseForge", cfKeyRemove: "إزالة المفتاح", cfKeySaved: "تم حفظ مفتاح CurseForge",
      data: "البيانات من {s}",
      wrongLoader: "مودّات في {p} مصنوعة لمحمّل آخر ولا تعمل ({k}): {l}", swap: "جلب إصدارات {l}",
      swapping: "جارٍ جلب الإصدارات الصحيحة… {i} من {k}", swapped: "المودّات المستبدلة: {k}.", swapLeft: "لم تُستبدل: {l}",
      crystallMod: "مود Crystall", crystallModText: "قوائم جديدة وواجهة HUD وتقريب وإضاءة كاملة لـ Minecraft. يحتوي على Crystall Metal وBobby.",
      crystallModOn: "سيبدأ مع {p} في المرة القادمة التي تلعب فيها.", crystallModOff: "سيعمل {p} بدونه.",
      vanillaMods: "لا يوجد محمّل مودّات في {p}. تحتاج المودّات إلى ملف شخصي مع Fabric أو Quilt أو Forge أو NeoForge.",
      shaderHint: "تحتاج حزم الشيدر إلى Iris ‏(Fabric) أو Oculus ‏(Forge) في الملف الشخصي.", findIris: "البحث عن Iris", shaderOptiFine: "تحتاج حزم الشيدر لـ Minecraft {v} إلى OptiFine. نزّله من صفحته، وسينشئ Crystall ملفًا شخصيًا منه.", getOptiFine: "الحصول على OptiFine",
      datapackInfo: "تُضاف حزم البيانات إلى أحد عوالم الملف الشخصي.",
      worldInfo: "تُحفظ العوالم في مجلد saves الخاص بالملف الشخصي.",
      modpackInfo: "تحصل كل حزمة مودّات على ملف شخصي جديد. حزم Fabric وQuilt مدعومة.",
      cfModpacks: "لا يمكن تثبيت حزم مودّات CurseForge بعد. استخدم Modrinth أو افتح الموقع.",
      installedIn: "تم تثبيت «{n}» في {p}.", plusDeps: "وثُبّتت أيضًا المودّات المطلوبة: {k}.",
      depsMissing: "تعذّر جلب هذه المودّات المطلوبة: {l}",
      noCompatible: "لا يوجد إصدار من هذا لـ {p}.",
      blocked: "لا يسمح المؤلف بالتنزيل إلا من موقع CurseForge.",
      modpackLoader: "يمكن تثبيت حزم مودّات Fabric وQuilt فقط.",
      modpackStarted: "جارٍ تثبيت «{n}» كملف شخصي جديد…",
      pickWorld: "إلى أي عالم تُضاف؟", noWorlds: "لا توجد عوالم في هذا الملف الشخصي بعد. العب مرة وأنشئ عالمًا.",
      removeTitle: "إزالة «{n}»؟", removeFile: "سيُحذف {f} من الملف الشخصي.", removeWorld: "سيُحذف العالم «{f}» نهائيًا.",
      removed: "تمت إزالة «{n}».", cancel: "إلغاء", ok: "حسنًا",
      noProfile: "أنشئ ملفًا شخصيًا أولًا.", pickProfile: "التثبيت في",
      errNetwork: "لا يمكن الوصول إلى {s}.", errServer: "أجاب {s} بالخطأ {c}.", errNotFound: "غير موجود.",
      retry: "المحاولة مرة أخرى", updateTo: "يتوفر تحديث: {v}", installedVersion: "المثبّت: {v}",
      openFolder: "فتح المجلد", video: "فيديو", required: "يحتاج إلى: {l}"
    },
    de: {
      title: "Mods & mehr", installTo: "Installieren in",
      t_mine: "Meine Mods", search_mine: "Meine Mods suchen", modCount: "{k} Mods", offCount: "{k} aus", checking: "Suche nach Updates…", canUpdate: "{k} Update(s) bereit", upToDate: "Alles ist aktuell",
      allOff: "Alle ausschalten", allOn: "Alle einschalten", updateAll: "Alle aktualisieren ({k})", updating: "Aktualisiere {i} von {k}: {n}", updatedMods: "{k} Mod(s) aktualisiert.", notUpdated: "Nicht aktualisiert: {l}",
      offTitle: "{n} ausschalten?", offText: "Diese Mods gehen nicht ohne sie: {l}", offAlso: "{k} ausschalten", alsoOn: "Auch eingeschaltet, weil es gebraucht wird: {l}",
      noMods: "Noch keine Mods", noModsText: "Installierte Mods stehen hier. Du kannst sie ausschalten, aktualisieren und entfernen.", findMods: "Mods finden", turnOff: "Ausschalten", turnOn: "Einschalten",
      t_mod: "Mods", t_resourcepack: "Ressourcenpakete", t_shader: "Shader", t_datapack: "Datenpakete", t_world: "Welten", t_modpack: "Modpacks",
      search_mod: "Mods suchen", search_resourcepack: "Ressourcenpakete suchen", search_shader: "Shader suchen",
      search_datapack: "Datenpakete suchen", search_world: "Welten suchen", search_modpack: "Modpacks suchen",
      s_relevance: "Relevanz", s_downloads: "Downloads", s_updated: "Aktualisiert", s_newest: "Neueste",
      compat: "Für {p}", compatAny: "Alle Versionen",
      by: "von {a}", install: "Installieren", installed: "Installiert", update: "Aktualisieren", website: "Webseite", remove: "Entfernen",
      working: "Wird vorbereitet", downloads: "{n} Downloads", followers: "{n} Follower", updatedAgo: "Aktualisiert {d}",
      back: "Zurück", about: "Beschreibung", versions: "Versionen", gallery: "Bilder",
      onlyCompat: "Nur Versionen für {p}", allVersions: "Alle Versionen", showAll: "Alle zeigen",
      noVersions: "Keine Versionen für {p}.", noVersionsAll: "Keine Versionen zum Herunterladen.",
      noResults: "Nichts gefunden", noResultsText: "Versuch einen anderen Suchbegriff oder schalte „{c}“ aus, um alle Versionen zu sehen.",
      noResultsPlain: "Versuch einen anderen Suchbegriff.",
      noWorldsMr: "Modrinth hat keine Welten", noWorldsMrText: "Welten gibt es auf CurseForge.", toCurseForge: "Zu CurseForge wechseln",
      cfKeyTitle: "CurseForge braucht einen API-Schlüssel",
      cfKeyText: "CurseForge lässt Apps nur mit einem persönlichen Schlüssel auf seinen Katalog zugreifen. Der Schlüssel ist kostenlos und bleibt auf diesem Gerät.",
      cfKeyStep1: "Auf console.curseforge.com anmelden.", cfKeyStep2: "„API Keys“ öffnen und den Schlüssel kopieren.", cfKeyStep3: "Hier einfügen.",
      cfKeySave: "Speichern", cfKeyOpen: "console.curseforge.com öffnen", cfKeyBad: "CurseForge hat diesen Schlüssel nicht akzeptiert.",
      cfKeyChecking: "Wird geprüft…", cfKeyChange: "CurseForge-Schlüssel ändern", cfKeyRemove: "Schlüssel entfernen", cfKeySaved: "CurseForge-Schlüssel gespeichert",
      data: "Daten von {s}",
      wrongLoader: "{k} Mod(s) in {p} sind für einen anderen Mod-Loader und laufen nicht: {l}", swap: "{l}-Versionen holen",
      swapping: "Die richtigen Versionen werden geholt… {i} von {k}", swapped: "{k} Mod(s) ersetzt.", swapLeft: "Nicht ersetzt: {l}",
      crystallMod: "Crystall-Mod", crystallModText: "Neue Menüs, ein HUD, Zoom und volle Helligkeit für Minecraft. Crystall Metal und Bobby sind schon drin.",
      crystallModOn: "Beim nächsten Spielen startet sie mit {p}.", crystallModOff: "{p} spielt ohne sie.",
      vanillaMods: "{p} hat keinen Mod-Loader. Mods brauchen ein Fabric-, Quilt-, Forge- oder NeoForge-Profil.",
      shaderHint: "Shader brauchen Iris (Fabric) oder Oculus (Forge) im Profil.", findIris: "Iris suchen", shaderOptiFine: "Shader für Minecraft {v} brauchen OptiFine. Hol es von seiner eigenen Seite; Crystall macht daraus ein Profil.", getOptiFine: "OptiFine holen",
      datapackInfo: "Datenpakete kommen in eine der Welten des Profils.",
      worldInfo: "Welten landen im saves-Ordner des Profils.",
      modpackInfo: "Ein Modpack bekommt ein eigenes neues Profil. Fabric- und Quilt-Modpacks werden unterstützt.",
      cfModpacks: "CurseForge-Modpacks lassen sich noch nicht installieren. Nutz Modrinth oder öffne die Webseite.",
      installedIn: "„{n}“ ist in {p} installiert.", plusDeps: "{k} benötigte Mod(s) wurden mitinstalliert.",
      depsMissing: "Diese benötigten Mods gab es nicht: {l}",
      noCompatible: "Davon gibt es keine Version für {p}.",
      blocked: "Der Autor erlaubt Downloads nur auf der CurseForge-Webseite.",
      modpackLoader: "Nur Fabric- und Quilt-Modpacks lassen sich installieren.",
      modpackStarted: "„{n}“ wird als neues Profil installiert…",
      pickWorld: "In welche Welt?", noWorlds: "Dieses Profil hat noch keine Welten. Spiel einmal und erstelle eine.",
      removeTitle: "„{n}“ entfernen?", removeFile: "{f} wird aus dem Profil gelöscht.", removeWorld: "Die Welt „{f}“ wird endgültig gelöscht.",
      removed: "„{n}“ entfernt.", cancel: "Abbrechen", ok: "OK",
      noProfile: "Erstell zuerst ein Profil.", pickProfile: "Installieren in",
      errNetwork: "{s} ist nicht erreichbar.", errServer: "{s} meldet Fehler {c}.", errNotFound: "Nicht gefunden.",
      retry: "Erneut versuchen", updateTo: "Update verfügbar: {v}", installedVersion: "Installiert: {v}",
      openFolder: "Ordner öffnen", video: "Video", required: "Benötigt: {l}"
    }
  };

  var ICON = {
    mine: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M3 5.500h2M8 5.500h9M3 10h2M8 10h9M3 14.500h2M8 14.500h9"/></svg>',
    mod: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><path d="M10 2.5 16.5 6v8L10 17.5 3.5 14V6z"/><path d="M3.5 6 10 9.5 16.5 6M10 9.5v8"/></svg>',
    resourcepack: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><rect x="3" y="3" width="14" height="14" rx="2.5"/><path d="M3 13.5 7.5 9l3.5 3.5 2-2 4 4"/><circle cx="13" cy="7" r="1.3"/></svg>',
    shader: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><circle cx="10" cy="10" r="3.4"/><path d="M10 2v2M10 16v2M2 10h2M16 10h2M4.3 4.3l1.4 1.4M14.3 14.3l1.4 1.4M4.3 15.7l1.4-1.4M14.3 5.7l1.4-1.4"/></svg>',
    datapack: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M7 3.5H6a2 2 0 0 0-2 2v2.5L2.5 10 4 12v2.5a2 2 0 0 0 2 2h1M13 3.5h1a2 2 0 0 1 2 2v2.5l1.5 2-1.5 2v2.5a2 2 0 0 1-2 2h-1"/></svg>',
    world: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7"><circle cx="10" cy="10" r="7.5"/><path d="M2.5 10h15M10 2.5c2.2 2.3 3 4.8 3 7.5s-.8 5.2-3 7.5c-2.2-2.3-3-4.8-3-7.5s.8-5.2 3-7.5z"/></svg>',
    modpack: '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><path d="M3 6.5 10 3l7 3.5-7 3.5z"/><path d="M3 10l7 3.5 7-3.5M3 13.5 10 17l7-3.5"/></svg>',
    download: '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 1.5v6.5M3.2 5.5 6 8.3l2.8-2.8M2 10.5h8"/></svg>',
    clock: '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><circle cx="6" cy="6" r="4.6"/><path d="M6 3.4V6l1.8 1.2"/></svg>',
    heart: '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"><path d="M6 10.2S1.5 7.6 1.5 4.6A2.4 2.4 0 0 1 6 3.4a2.4 2.4 0 0 1 4.5 1.2c0 3-4.5 5.6-4.5 5.6z"/></svg>',
    tag: '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linejoin="round"><path d="M1.5 6.3V1.5h4.8l4.2 4.2-4.8 4.8z"/><circle cx="4" cy="4" r=".8"/></svg>',
    check: '<svg viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m2.5 7.3 3 3 6-6.6"/></svg>',
    ext: '<svg viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2h4v4M12 2 6.5 7.5M10.5 8.5v3a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1h3"/></svg>',
    info: '<svg viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><circle cx="9" cy="9" r="7.3"/><path d="M9 8v4.6M9 5.4v.1"/></svg>',
    warn: '<svg viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M9 2.2 16.4 15H1.6z"/><path d="M9 7.2v3.6M9 12.9v.1"/></svg>',
    play: '<svg viewBox="0 0 14 14" fill="currentColor"><path d="M3 1.8v10.4c0 .8.9 1.3 1.6.9l8.2-5.2a1 1 0 0 0 0-1.8L4.6.9C3.9.5 3 1 3 1.8z"/></svg>',
    trash: '<svg viewBox="0 0 14 14" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M2 3.8h10M5.4 3.8V2.4h3.2v1.4M3.4 3.8l.6 8h6l.6-8"/></svg>'
  };

  var S = {
    lang: "en", source: "modrinth", type: "mod", query: "", sort: "relevance", compat: true,
    profiles: [], profile: null, latest: null, cfKey: false,
    items: [], total: 0, page: 0, loading: false, done: false, gen: 0,
    installed: {}, files: {}, jobs: {}, wrong: [], swap: "", noSwap: {}, detail: null,
    mine: false, mods: null, mineGen: 0, checking: false, checkError: "", updating: "", off: {}
  };

  // ---------------- small helpers ----------------
  function $(id) { return document.getElementById(id); }
  function locale() { return S.lang === "ar" ? "ar-u-nu-latn" : S.lang; }
  function t(key, map) {
    var L = T[S.lang] || T.en;
    var s = L[key] != null ? L[key] : T.en[key];
    if (s == null) return key;
    return map ? String(s).replace(/\{(\w+)\}/g, function (_, k) { return map[k] != null ? map[k] : ""; }) : s;
  }
  function h(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }
  function svg(name) { var d = document.createElement("span"); d.innerHTML = ICON[name]; return d.firstChild; }
  function typeById(id) { for (var i = 0; i < TYPES.length; i++) if (TYPES[i].id === id) return TYPES[i]; return TYPES[0]; }
  function srcName(s) { return s === "curseforge" ? "CurseForge" : "Modrinth"; }
  function keyOf(it) { return it.source + ":" + it.id; }
  function qs(params) {
    return Object.keys(params).filter(function (k) { return params[k] != null && params[k] !== ""; })
      .map(function (k) { return encodeURIComponent(k) + "=" + encodeURIComponent(params[k]); }).join("&");
  }
  function store(k, v) { try { localStorage.setItem("crystall.browse." + k, JSON.stringify(v)); } catch (e) {} }
  function load(k, d) { try { var v = localStorage.getItem("crystall.browse." + k); return v == null ? d : JSON.parse(v); } catch (e) { return d; } }
  function compact(n) {
    n = +n || 0;
    try { return new Intl.NumberFormat(locale(), { notation: "compact", maximumFractionDigits: 1 }).format(n); }
    catch (e) { return n >= 1e6 ? (n / 1e6).toFixed(1) + "M" : n >= 1e3 ? Math.round(n / 1e3) + "K" : String(n); }
  }
  function ago(ms) {
    if (!ms) return "";
    var s = (ms - Date.now()) / 1000, a = Math.abs(s);
    var units = [["year", 31536000], ["month", 2592000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60]];
    for (var i = 0; i < units.length; i++) {
      if (a >= units[i][1] || i === units.length - 1) {
        var v = Math.round(s / units[i][1]);
        try { return new Intl.RelativeTimeFormat(locale(), { numeric: "auto" }).format(v, units[i][0]); }
        catch (e) { return new Date(ms).toLocaleDateString(locale()); }
      }
    }
    return "";
  }
  function day(ms) {
    if (!ms) return "";
    try { return new Date(ms).toLocaleDateString(locale(), { day: "numeric", month: "short", year: "numeric" }); }
    catch (e) { return new Date(ms).toDateString(); }
  }
  function bytes(n) {
    n = +n || 0;
    if (n < 1024 * 1024) return Math.max(1, Math.round(n / 1024)) + " KB";
    return (n / 1048576).toLocaleString(locale(), { maximumFractionDigits: 1 }) + " MB";
  }
  function httpsUrl(u) {
    if (typeof u !== "string" || !u) return "";
    if (u.indexOf("//") === 0) u = "https:" + u;
    if (/^http:\/\//i.test(u)) u = "https://" + u.slice(7);
    return /^https:\/\//i.test(u) ? u : "";
  }

  // ---------------- bridge to the app ----------------
  var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.crystall;
  function call(action, data) {
    if (!bridge) return Promise.reject(new Error("Crystall bridge missing"));
    var msg = { action: action };
    if (data) for (var k in data) if (Object.prototype.hasOwnProperty.call(data, k)) msg[k] = data[k];
    return Promise.resolve(bridge.postMessage(msg));
  }

  var cache = {};
  function request(source, url, opts) {
    opts = opts || {};
    var ckey = (opts.method || "GET") + " " + url + (opts.body || "");
    var hit = cache[ckey];
    if (hit && !opts.testKey && Date.now() - hit.at < 300000) return Promise.resolve(hit.data);
    return call("request", { source: source, url: url, method: opts.method || "GET", body: opts.body || "", testKey: opts.testKey || "" })
      .then(function (r) {
        if (!r || typeof r.status !== "number") throw new Error(t("errNetwork", { s: srcName(source) }));
        var err;
        if (r.status === 401 || r.status === 403) {
          err = new Error(source === "curseforge" ? t("cfKeyBad") : t("errServer", { s: srcName(source), c: r.status }));
          err.status = r.status; throw err;
        }
        if (r.status === 404) { err = new Error(t("errNotFound")); err.status = 404; throw err; }
        if (r.status >= 400) { err = new Error(t("errServer", { s: srcName(source), c: r.status })); err.status = r.status; throw err; }
        var data = JSON.parse(r.body);
        if (!opts.testKey) cache[ckey] = { at: Date.now(), data: data };
        return data;
      }, function (e) {
        var err = new Error(t("errNetwork", { s: srcName(source) }));
        err.cause = e;
        throw err;
      });
  }

  // ---------------- profiles ----------------
  function parseProfile(p) {
    var id = p.version || "", r = { mc: "", loader: "" }, m;
    if (id === "latest-release") r.mc = (S.latest && S.latest.release) || "";
    else if (id === "latest-snapshot") r.mc = (S.latest && S.latest.snapshot) || "";
    else if ((m = /^fabric-loader-([^-]+)-(.+)$/.exec(id))) { r.loader = "fabric"; r.mc = m[2]; }
    else if ((m = /^quilt-loader-([^-]+)-(.+)$/.exec(id))) { r.loader = "quilt"; r.mc = m[2]; }
    else if ((m = /^neoforge-(\d+)\.(\d+)\./i.exec(id))) {
      // NeoForge 21.1.x is for Minecraft 1.21.1, 20.4.x for 1.20.4, 26.1.x for 26.1
      var major = +m[1], minor = m[2];
      r.loader = "neoforge";
      r.mc = major < 25 ? "1." + major + (minor !== "0" ? "." + minor : "") : major + "." + minor;
    }
    else if (/^neoforge-/i.test(id)) r.loader = "neoforge";
    else if ((m = /^(.+?)-forge-?(.+)$/i.exec(id))) { r.loader = "forge"; r.mc = m[1]; }
    else if (/cleanroom/i.test(id)) { r.loader = "forge"; r.mc = "1.12.2"; } // Forge's mods for 1.12.2 run in it
    else if ((m = /^(.+?)-OptiFine_/i.exec(id))) r.mc = m[1];
    else r.mc = id;
    if (p.inherits) r.mc = p.inherits;          // the installed version file knows best
    if (!r.loader && p.loader) r.loader = p.loader;
    return r;
  }
  function currentProfile() {
    for (var i = 0; i < S.profiles.length; i++) if (S.profiles[i].key === S.profile) return S.profiles[i];
    return S.profiles[0] || null;
  }
  function profileInfo() { var p = currentProfile(); return p ? p.info : { mc: "", loader: "" }; }
  function profileLabel(info) {
    info = info || profileInfo();
    var l = info.loader ? LOADER_NAME[info.loader] : "";
    return (l ? l + " " : "") + (info.mc || "");
  }
  function loaderList(l) { return l === "quilt" ? ["quilt", "fabric"] : l ? [l] : []; }
  function versionLoaders(typeId, info) {
    if (typeId === "mod") return loaderList(info.loader);
    if (typeId === "datapack") return ["datapack"];
    return [];
  }
  function installedEntry(it) {
    var key = keyOf(it);
    if (S.installed[key]) return { key: key, entry: S.installed[key] };
    for (var k in S.installed) if (k.indexOf(key + "@") === 0) return { key: k, entry: S.installed[k] };
    return null;
  }

  // ---------------- normalise API data ----------------
  function fromModrinthHit(hit, typeId) {
    var type = typeById(typeId);
    return {
      source: "modrinth", typeId: typeId, id: hit.project_id || hit.id, slug: hit.slug, title: hit.title || "",
      author: hit.author || "", summary: hit.description || "", icon: httpsUrl(hit.icon_url),
      downloads: hit.downloads || 0, follows: hit.follows || hit.followers || 0,
      updated: Date.parse(hit.date_modified || hit.updated || "") || 0,
      url: "https://modrinth.com/" + (type.mr || "mod") + "/" + (hit.slug || hit.project_id || hit.id),
      gallery: (hit.gallery || []).map(function (g) { return typeof g === "string" ? { url: httpsUrl(g), thumb: httpsUrl(g) } : { url: httpsUrl(g.raw_url || g.url), thumb: httpsUrl(g.url), title: g.title || "" }; }),
      cats: hit.display_categories || hit.categories || []
    };
  }
  function fromCurseForgeMod(m, typeId) {
    return {
      source: "curseforge", typeId: typeId, id: String(m.id), slug: m.slug, title: m.name || "",
      author: (m.authors && m.authors[0] && m.authors[0].name) || "", summary: m.summary || "",
      icon: httpsUrl(m.logo && (m.logo.thumbnailUrl || m.logo.url)), downloads: m.downloadCount || 0, follows: 0,
      updated: Date.parse(m.dateModified || m.dateReleased || "") || 0,
      url: httpsUrl(m.links && m.links.websiteUrl) || "https://www.curseforge.com/minecraft",
      gallery: (m.screenshots || []).map(function (s) { return { url: httpsUrl(s.url), thumb: httpsUrl(s.thumbnailUrl || s.url), title: s.title || "" }; }),
      cats: (m.categories || []).map(function (c) { return c.name; }),
      blockedAll: m.allowModDistribution === false
    };
  }
  function fromModrinthVersion(v) {
    var files = v.files || [];
    var f = files.filter(function (x) { return x.primary; })[0] || files[0];
    return {
      id: v.id, project: v.project_id || "", name: v.name || v.version_number || "", number: v.version_number || "", kind: v.version_type || "release",
      mcs: v.game_versions || [], loaders: v.loaders || [], date: Date.parse(v.date_published || "") || 0, downloads: v.downloads || 0,
      file: f && httpsUrl(f.url) ? { url: httpsUrl(f.url), filename: f.filename, sha1: (f.hashes && f.hashes.sha1) || "", size: f.size || 0 } : null,
      deps: (v.dependencies || []).filter(function (d) { return d.dependency_type === "required" && d.project_id; })
        .map(function (d) { return { project: d.project_id, version: d.version_id || "" }; })
    };
  }
  function fromCurseForgeFile(f) {
    var gv = f.gameVersions || [];
    var sha1 = (f.hashes || []).filter(function (x) { return x.algo === 1; })[0];
    return {
      id: String(f.id), name: f.displayName || f.fileName || "", number: f.fileName || "",
      kind: ["release", "release", "beta", "alpha"][f.releaseType] || "release",
      mcs: gv.filter(function (x) { return /^\d+(\.\d+)+/.test(x); }),
      loaders: gv.filter(function (x) { return /^(forge|neoforge|fabric|quilt)$/i.test(x); }).map(function (x) { return x.toLowerCase(); }),
      date: Date.parse(f.fileDate || "") || 0, downloads: f.downloadCount || 0,
      file: httpsUrl(f.downloadUrl) ? { url: httpsUrl(f.downloadUrl), filename: f.fileName, sha1: sha1 ? sha1.value : "", size: f.fileLength || 0 } : null,
      blocked: !httpsUrl(f.downloadUrl),
      deps: (f.dependencies || []).filter(function (d) { return d.relationType === 3; }).map(function (d) { return { project: String(d.modId) }; })
    };
  }

  // ---------------- API calls ----------------
  function searchPage() {
    var type = typeById(S.type), info = profileInfo(), offset = S.page * PAGE;
    if (S.source === "modrinth") {
      var facets = [["project_type:" + type.mr]];
      if (S.compat) {
        if (info.mc && type.id !== "modpack") facets.push(["versions:" + info.mc]);
        if (type.id === "mod" && info.loader) facets.push(loaderList(info.loader).map(function (l) { return "categories:" + l; }));
      }
      return request("modrinth", MR + "/search?" + qs({ query: S.query, facets: JSON.stringify(facets), index: S.sort, offset: offset, limit: PAGE }))
        .then(function (r) {
          return { total: r.total_hits || 0, items: (r.hits || []).map(function (x) { return fromModrinthHit(x, type.id); }) };
        });
    }
    var params = { gameId: CF_GAME, classId: type.cf, searchFilter: S.query, sortField: CF_SORT[S.sort] || 2, sortOrder: "desc", index: offset, pageSize: PAGE };
    if (S.compat) {
      if (info.mc && type.id !== "modpack") params.gameVersion = info.mc;
      if (type.id === "mod" && info.loader) params.modLoaderType = CF_LOADER[info.loader];
    }
    if (offset + PAGE > 10000) return Promise.resolve({ total: 0, items: [] });
    return request("curseforge", CF + "/mods/search?" + qs(params)).then(function (r) {
      var p = r.pagination || {};
      return { total: Math.min(p.totalCount || 0, 10000), items: (r.data || []).map(function (x) { return fromCurseForgeMod(x, type.id); }) };
    });
  }

  function fetchVersions(it, compat) {
    var info = profileInfo();
    if (it.source === "modrinth") {
      var params = {};
      if (compat) {
        var loaders = versionLoaders(it.typeId, info);
        if (loaders.length) params.loaders = JSON.stringify(loaders);
        if (info.mc && it.typeId !== "modpack") params.game_versions = JSON.stringify([info.mc]);
      }
      return request("modrinth", MR + "/project/" + encodeURIComponent(it.id) + "/version?" + qs(params)).then(function (list) {
        return (list || []).map(fromModrinthVersion);
      });
    }
    var p = { index: 0, pageSize: 50 };
    if (compat) {
      if (info.mc && it.typeId !== "modpack") p.gameVersion = info.mc;
      if (it.typeId === "mod" && info.loader) p.modLoaderType = CF_LOADER[info.loader];
    }
    return request("curseforge", CF + "/mods/" + encodeURIComponent(it.id) + "/files?" + qs(p)).then(function (r) {
      return (r.data || []).map(fromCurseForgeFile).sort(function (a, b) { return b.date - a.date; });
    });
  }

  function pickVersion(list) {
    var usable = list.filter(function (v) { return v.file; });
    var release = usable.filter(function (v) { return v.kind === "release"; })[0];
    if (release || usable[0]) return release || usable[0];
    return list.length ? { blocked: true } : null;
  }
  function bestVersion(it) { return fetchVersions(it, true).then(pickVersion); }

  function loadProject(source, id, typeId) {
    if (source === "modrinth") {
      return request("modrinth", MR + "/project/" + encodeURIComponent(id)).then(function (p) {
        var it = fromModrinthHit(p, typeId || "mod");
        it.body = p.body || "";
        it.license = p.license && (p.license.name || p.license.id);
        return it;
      });
    }
    return request("curseforge", CF + "/mods/" + encodeURIComponent(id)).then(function (r) { return fromCurseForgeMod(r.data || {}, typeId || "mod"); });
  }

  // Does this version run in the profile? Same rules as the "For Fabric 26.3" filter.
  function fits(v, it, info) {
    if (info.mc && it.typeId !== "modpack" && v.mcs.indexOf(info.mc) < 0) return false;
    var ls = it.source === "curseforge" && it.typeId === "datapack" ? [] : versionLoaders(it.typeId, info);
    return !ls.length || ls.some(function (l) { return v.loaders.indexOf(l) >= 0; });
  }

  // The start of a file name without its version: "sodium-fabric-0.8.15+mc1.21.11.jar" -> "sodium-fabric"
  function nameStem(f) { return f.toLowerCase().replace(/\.jar$/, "").replace(/[-_+]v?[0-9].*$/, ""); }
  // The profile has this mod already, maybe in another version: two of them stop the game from starting
  function hasMod(filename, info) {
    var stem = nameStem(filename), fabric = info.loader === "fabric" || info.loader === "quilt";
    return (S.files.mods || []).some(function (f) {
      return f === filename || (/\.jar$/i.test(f) && nameStem(f) === stem && !(fabric && /forge/i.test(f)));
    });
  }

  // Required mods of a version, and theirs, that the profile does not have yet.
  async function resolveDeps(it, v, info, seen, depth) {
    var out = [];
    if (depth > 3) return out;
    for (var i = 0; i < v.deps.length; i++) {
      var d = v.deps[i], key = it.source + ":" + d.project;
      if (seen[key]) continue;
      seen[key] = true;
      if (S.installed[key]) {
        // There, but turned off: it is needed now
        if (S.off[key]) await call("switchMods", { profile: currentProfile().key, files: [S.installed[key].file], on: true });
        continue;
      }
      var dep;
      try { dep = await loadProject(it.source, d.project, "mod"); } catch (e) {
        // Once more, then say so: the game does not start without it
        try { dep = await loadProject(it.source, d.project, "mod"); } catch (again) { out.push({ item: { title: d.project }, missing: true }); continue; }
      }
      var dv = null;
      if (d.version && it.source === "modrinth") {
        try {
          dv = fromModrinthVersion(await request("modrinth", MR + "/version/" + encodeURIComponent(d.version)));
          if (!fits(dv, dep, info) || !dv.file) dv = null;
        } catch (e) { dv = null; }
      }
      if (!dv) { try { dv = await bestVersion(dep); } catch (e) { dv = null; } }
      if (!dv || dv.blocked || !dv.file) { out.push({ item: dep, missing: true }); continue; }
      if (hasMod(dv.file.filename, info)) continue;
      out.push({ item: dep, version: dv });
      out = out.concat(await resolveDeps(dep, dv, info, seen, depth + 1));
    }
    return out;
  }

  // ---------------- installing ----------------
  function setJob(key, job) { if (job) S.jobs[key] = job; else delete S.jobs[key]; repaintButtons(key); }

  // The file of this mod in the profile, also when it was put there by hand
  function fileOf(it) {
    if (it.typeId !== "mod" || !S.mods) return "";
    var m = S.mods.filter(function (x) { return known[x.sha1] && known[x.sha1].project === it.id; })[0];
    return m ? m.file : "";
  }

  async function install(it, version, quiet) {
    var key = keyOf(it);
    if (S.jobs[key]) return;
    var prof = currentProfile();
    if (!prof && it.typeId !== "modpack") { toast(t("noProfile"), "warn"); return; }
    // Without a mod loader there is no right file: the first one is often for NeoForge, and stays when Fabric is added
    if (it.typeId === "mod" && !prof.info.loader) { toast(t("vanillaMods", { p: prof.name }), "warn"); return; }
    setJob(key, { step: 0, steps: 1, frac: -1 });
    try {
      if (it.typeId === "modpack") { await installModpack(it, version); return; }
      if (it.source === "curseforge" && it.blockedAll) { showBlocked(it); return; }
      var world = "";
      if (it.typeId === "datapack") {
        world = await pickWorld(prof);
        if (!world) return;
      }
      var v = version || await bestVersion(it);
      if (!v) { toast(t("noCompatible", { p: profileLabel(prof.info) }), "warn"); openDetail(it, "versions"); return; }
      if (v.blocked || !v.file) { showBlocked(it); return; }
      var plan = [{ item: it, version: v }], missing = [];
      if (it.typeId === "mod") {
        var seen = {}; seen[key] = true;
        var deps = await resolveDeps(it, v, prof.info, seen, 1);
        deps.forEach(function (d) { if (d.missing) missing.push(d.item.title); else plan.push(d); });
      }
      for (var i = 0; i < plan.length; i++) {
        var p = plan[i];
        setJob(key, { step: i, steps: plan.length, frac: 0 });
        await call("install", {
          job: key, profile: prof.key, type: p.item.typeId, world: world, file: p.version.file, replaces: fileOf(p.item),
          meta: {
            key: keyOf(p.item), source: p.item.source, id: p.item.id, title: p.item.title,
            version: p.version.id, versionName: p.version.name, icon: p.item.icon || ""
          }
        });
      }
      await loadInstalled();
      if (!quiet) toast(t("installedIn", { n: it.title, p: prof.name }) + (plan.length > 1 ? " " + t("plusDeps", { k: plan.length - 1 }) : ""), "ok");
      if (missing.length) toast(t("depsMissing", { l: missing.join(", ") }), "warn");
    } catch (e) {
      toast(e && e.message ? e.message : String(e), "warn");
    } finally {
      setJob(key, null);
      if (S.detail && keyOf(S.detail.item) === key) renderDetail();
    }
  }

  async function installModpack(it, version) {
    if (it.source !== "modrinth") { openURL(it.url); return; }
    var v = version;
    if (!v) {
      var list = await fetchVersions(it, false);
      v = list.filter(function (x) { return x.file && (x.loaders.indexOf("fabric") >= 0 || x.loaders.indexOf("quilt") >= 0); })[0];
    }
    if (!v || !v.file || !(v.loaders.indexOf("fabric") >= 0 || v.loaders.indexOf("quilt") >= 0)) { toast(t("modpackLoader"), "warn"); return; }
    await call("installModpack", { title: it.title, icon: it.icon || "", name: v.name, file: v.file });
    toast(t("modpackStarted", { n: it.title }), "ok");
  }

  async function removeInstalled(it) {
    var found = installedEntry(it), prof = currentProfile();
    if (!found || !prof) return;
    var file = found.entry.file || "";
    var ok = await confirmSheet(t("removeTitle", { n: it.title }),
      it.typeId === "world" ? t("removeWorld", { f: file }) : t("removeFile", { f: file }), t("remove"), true);
    if (!ok) return;
    try {
      await call("remove", { profile: prof.key, key: found.key });
      await loadInstalled();
      toast(t("removed", { n: it.title }), "ok");
    } catch (e) { toast(e && e.message ? e.message : String(e), "warn"); }
    if (S.detail) renderDetail();
  }

  function showBlocked(it) {
    toast(t("blocked"), "warn");
    openURL(it.url);
  }
  function openURL(url) { url = httpsUrl(url); if (url) call("openURL", { url: url }).catch(function () {}); }

  async function loadInstalled() {
    var prof = currentProfile();
    if (!prof) { S.installed = {}; S.files = {}; S.wrong = []; repaintButtons(); return; }
    try {
      var r = await call("installed", { profile: prof.key });
      S.installed = (r && r.index) || {};
      S.files = (r && r.files) || {};
      S.off = {};
      ((r && r.off) || []).forEach(function (k) { S.off[k] = true; });
    } catch (e) { S.installed = {}; S.files = {}; }
    repaintButtons();
    renderNotices();
    if (!S.swap) findWrongLoader(prof);
  }

  // Mods in the profile that are for another mod loader, such as NeoForge files in a Fabric profile
  async function findWrongLoader(prof) {
    var allowed = loaderList(prof.info.loader), wrong = [], byVersion = {}, ids = [];
    if (allowed.length) {
      for (var k in S.installed) {
        var e = S.installed[k];
        if (e.source === "modrinth" && e.type === "mod" && e.version && e.id) { byVersion[e.version] = e; ids.push(e.version); }
      }
      try {
        for (var i = 0; i < ids.length; i += 80) {
          var list = await request("modrinth", MR + "/versions?" + qs({ ids: JSON.stringify(ids.slice(i, i + 80)) }));
          (list || []).forEach(function (v) {
            var loaders = v.loaders || [];
            if (byVersion[v.id] && loaders.length && !loaders.some(function (l) { return allowed.indexOf(l) >= 0; })) wrong.push(byVersion[v.id]);
          });
        }
      } catch (e2) { return; }
    }
    var cur = currentProfile();
    if (S.swap || !cur || cur.key !== prof.key) return;
    // No version for this loader: said once, the loader ignores the file
    S.wrong = wrong.filter(function (e) { return !S.noSwap[prof.key + " " + e.version]; });
    renderNotices();
  }
  async function swapWrongLoader() {
    var list = S.wrong.slice(), prof = currentProfile(), left = [], done = 0, cur;
    if (S.swap || !prof || !list.length) return;
    for (var i = 0; i < list.length; i++) {
      S.swap = t("swapping", { i: i + 1, k: list.length });
      renderNotices();
      try {
        cur = currentProfile();
        if (!cur || cur.key !== prof.key) break;
        var it = await loadProject("modrinth", list[i].id, "mod"), v = await bestVersion(it);
        if (v && v.file) await install(it, v, true);
        var now = S.installed[keyOf(it)];
        if (v && v.file && now && now.version === v.id) done++;
        else { left.push(list[i].title); if (!v) S.noSwap[prof.key + " " + list[i].version] = true; }
      } catch (e) { left.push(list[i].title); }
    }
    S.swap = "";
    toast(t("swapped", { k: done }), done ? "ok" : "warn");
    if (left.length) toast(t("swapLeft", { l: left.join(", ") }), "warn");
    await loadInstalled();
    if (S.mine) loadMine(true);
  }

  // Native progress callback: received/expected bytes of the current file.
  function progress(job, received, expected) {
    var j = S.jobs[job];
    if (!j) return;
    j.frac = expected > 0 ? Math.min(1, received / expected) : -1;
    repaintButtons(job);
  }

  // ---------------- buttons ----------------
  function paintButton(btn, it) {
    var key = keyOf(it), job = S.jobs[key], inst = installedEntry(it);
    btn.className = btn.className.replace(/\b(done|busy|update|web)\b/g, "").replace(/\s+/g, " ").trim();
    btn.textContent = "";
    btn.disabled = false;
    if (job) {
      btn.classList.add("busy");
      var frac = job.frac < 0 ? -1 : (job.step + job.frac) / Math.max(1, job.steps);
      btn.appendChild(ring(frac));
      btn.appendChild(document.createTextNode(frac < 0 ? "" : Math.round(frac * 100) + " %"));
      return;
    }
    if (it.source === "curseforge" && (it.typeId === "modpack" || (it.blockedAll && !inst))) {
      btn.classList.add("web"); btn.appendChild(document.createTextNode(t("website"))); btn.appendChild(svg("ext"));
      return;
    }
    if (inst) {
      btn.classList.add("done"); btn.appendChild(svg("check")); btn.appendChild(document.createTextNode(t("installed")));
      return;
    }
    btn.appendChild(document.createTextNode(t("install")));
  }
  function ring(frac) {
    var d = document.createElement("span");
    var c = 2 * Math.PI * 7;
    d.innerHTML = '<svg class="ring' + (frac < 0 ? " spin" : "") + '" viewBox="0 0 18 18"><circle class="bg" cx="9" cy="9" r="7"/><circle class="fg" cx="9" cy="9" r="7" stroke-dasharray="' +
      c.toFixed(2) + '" stroke-dashoffset="' + (frac < 0 ? c * 0.7 : c * (1 - frac)).toFixed(2) + '"/></svg>';
    return d.firstChild;
  }
  function repaintButtons(key) {
    var list = document.querySelectorAll(".get[data-key]");
    for (var i = 0; i < list.length; i++) {
      var b = list[i];
      if (key && b.getAttribute("data-key") !== key) continue;
      var it = itemForButton(b);
      if (it) paintButton(b, it);
    }
  }
  function itemForButton(b) {
    var i = b.getAttribute("data-i");
    if (i === "detail") return S.detail && S.detail.item;
    return S.items[+i];
  }

  // ---------------- list ----------------
  function iconEl(it, cls) {
    var url = httpsUrl(it.icon);
    if (url) {
      var img = h("img", cls);
      img.alt = "";
      img.loading = "lazy";
      img.referrerPolicy = "no-referrer";
      img.src = url;
      img.onerror = function () { if (img.parentNode) img.parentNode.replaceChild(placeholder(it, cls), img); };
      return img;
    }
    return placeholder(it, cls);
  }
  function placeholder(it, cls) {
    var colors = ["#6b4fa3", "#3d7a5a", "#a35a2e", "#2f6694", "#8a3d5c", "#5b6b2f", "#4b5563"];
    var n = 0, s = it.title || "?";
    for (var i = 0; i < s.length; i++) n = (n * 31 + s.charCodeAt(i)) >>> 0;
    var d = h("div", cls + " ph", (s.replace(/[^\p{L}\p{N}]/gu, "")[0] || "?").toUpperCase());
    d.style.background = colors[n % colors.length];
    return d;
  }
  function metaItem(icon, text) { var s = h("span"); s.appendChild(svg(icon)); s.appendChild(document.createTextNode(text)); return s; }

  function card(it, i) {
    var a = h("article", "item");
    a.setAttribute("data-i", i);
    a.appendChild(iconEl(it, "ic"));
    var body = h("div", "body");
    var head = h("div", "head");
    head.appendChild(h("b", "name", it.title));
    if (it.author) head.appendChild(h("span", "by", t("by", { a: it.author })));
    body.appendChild(head);
    body.appendChild(h("p", "desc", it.summary));
    var meta = h("div", "meta");
    meta.appendChild(metaItem("download", compact(it.downloads)));
    if (it.updated) meta.appendChild(metaItem("clock", ago(it.updated)));
    body.appendChild(meta);
    a.appendChild(body);
    var btn = h("button", "get");
    btn.type = "button";
    btn.setAttribute("data-key", keyOf(it));
    btn.setAttribute("data-i", i);
    paintButton(btn, it);
    a.appendChild(btn);
    return a;
  }

  async function search(reset) {
    if (reset) {
      S.gen++; S.items = []; S.page = 0; S.done = false; S.total = 0; S.loading = false;
      $("list").textContent = ""; $("list").className = "grid"; $("empty").hidden = true;
      renderNotices(); renderCredit();
      if (S.mine) { S.done = true; if (S.mods) renderMine(); else loadMine(); return; }
    }
    if (S.loading || S.done) return;
    var gen = S.gen, type = typeById(S.type);
    if (S.source === "modrinth" && !type.mr) {
      S.done = true;
      showEmpty(t("noWorldsMr"), t("noWorldsMrText"), t("toCurseForge"), function () { setSource("curseforge"); });
      renderMore(); return;
    }
    if (S.source === "curseforge" && !S.cfKey) { S.done = true; showKeyForm(""); renderMore(); return; }
    S.loading = true; renderMore();
    try {
      var page = await searchPage();
      if (gen !== S.gen) return;
      var start = S.items.length;
      S.items = S.items.concat(page.items);
      S.total = page.total;
      S.page++;
      S.done = page.items.length < PAGE || S.items.length >= page.total;
      var list = $("list");
      page.items.forEach(function (it, j) { list.appendChild(card(it, start + j)); });
      if (!S.items.length) {
        var c = t("compat", { p: profileLabel() });
        showEmpty(t("noResults"), S.compat && profileLabel() ? t("noResultsText", { c: c }) : t("noResultsPlain"),
          S.compat && profileLabel() ? t("compatAny") : null, function () { setCompat(false); });
      }
    } catch (e) {
      if (gen !== S.gen) return;
      S.done = true;
      if (S.source === "curseforge" && (e.status === 401 || e.status === 403)) { S.cfKey = false; showKeyForm(e.message); return; }
      showEmpty(e.message || String(e), "", t("retry"), function () { search(true); });
    } finally {
      if (gen === S.gen) { S.loading = false; renderMore(); }
    }
  }

  function showEmpty(title, text, button, action) {
    var e = $("empty");
    e.textContent = "";
    e.appendChild(h("b", null, title));
    if (text) e.appendChild(h("p", null, text));
    if (button) {
      var b = h("button", "btn", button);
      b.type = "button";
      b.onclick = action;
      e.appendChild(b);
    }
    e.hidden = false;
  }

  function renderMore() {
    var m = $("more");
    m.textContent = "";
    if (S.loading) m.appendChild(h("div", "spinner"));
  }

  function renderCredit() {
    var c = $("credit");
    c.textContent = "";
    c.appendChild(document.createTextNode(t("data", { s: srcName(S.source) })));
    if (S.source === "curseforge" && S.cfKey) {
      c.appendChild(document.createTextNode(" · "));
      var b = h("button", null, t("cfKeyChange"));
      b.type = "button";
      b.onclick = function () { keySheet(); };
      c.appendChild(b);
    }
  }

  function notice(text, kind, button, action) {
    var n = h("div", "notice" + (kind === "warn" ? " warn" : ""));
    n.appendChild(svg(kind === "warn" ? "warn" : "info"));
    n.appendChild(h("p", null, text));
    if (button) {
      var b = h("button", null, button);
      b.type = "button";
      b.onclick = action;
      n.appendChild(b);
    }
    return n;
  }
  // Crystall's own mod is part of the app: a switch, nothing to download
  function crystallMod(prof) {
    var box = h("div", "vlist cmod"), row = h("div", "vrow mod"), ic = h("img", "ic"), vt = h("div", "vt"), on = prof.crystallMod === "on";
    ic.src = S.crystal; ic.alt = "";
    row.appendChild(ic);
    vt.appendChild(h("b", null, t("crystallMod")));
    vt.appendChild(h("small", null, t("crystallModText")));
    row.appendChild(vt);
    var b = h("button", "switch" + (on ? " on" : ""));
    b.type = "button";
    b.setAttribute("role", "switch");
    b.setAttribute("aria-checked", String(on));
    b.setAttribute("aria-label", t("crystallMod"));
    b.appendChild(h("i"));
    b.onclick = async function () {
      try {
        if (!(await call("crystallMod", { profile: prof.key, on: !on })).ok) return;
      } catch (e) { return toast(e.message || String(e), "warn"); }
      prof.crystallMod = on ? "off" : "on";
      renderNotices();
      toast(t(on ? "crystallModOff" : "crystallModOn", { p: prof.name }), "ok");
    };
    row.appendChild(b);
    box.appendChild(row);
    return box;
  }
  function renderNotices() {
    var box = $("notices"), prof = currentProfile(), info = profileInfo(), type = S.mine ? "mod" : S.type;
    box.textContent = "";
    if (type === "mod" && prof && prof.crystallMod) box.appendChild(crystallMod(prof));
    if (!S.mine && S.source === "curseforge" && !S.cfKey) return;
    if (type === "mod" && prof && S.swap) box.appendChild(notice(S.swap, "info"));
    else if (type === "mod" && prof && info.loader && S.wrong.length) {
      box.appendChild(notice(t("wrongLoader", { k: S.wrong.length, p: prof.name, l: S.wrong.map(function (e) { return e.title; }).join(", ") }),
        "warn", t("swap", { l: LOADER_NAME[info.loader] }), swapWrongLoader));
    }
    if (type === "mod" && prof && !info.loader) box.appendChild(notice(t("vanillaMods", { p: prof.name }), "warn"));
    if (S.mine) return;
    if (S.type === "shader") {
      var mods = S.files.mods || [];
      var hasIris = !!info.loader && mods.some(function (f) { return /^(iris|oculus)/i.test(f); });
      var old = /^1\.(\d+)(\.|$)/.exec(info.mc || "");
      if (prof && /-OptiFine_/i.test(prof.version || "")) hasIris = true;
      // Before 1.16 there is no Iris, and the makers of OptiFine want everyone to fetch it from them
      if (!hasIris && old && +old[1] >= 7 && +old[1] < 17 && !(info.loader === "fabric" && +old[1] === 16)) box.appendChild(notice(t("shaderOptiFine", { v: info.mc }), "info", t("getOptiFine"), function () {
        call("optifine", { minecraft: info.mc }).catch(function () {});
      }));
      else if (!hasIris) box.appendChild(notice(t("shaderHint"), "info", info.loader === "fabric" || info.loader === "quilt" ? t("findIris") : null, function () {
        S.query = "iris"; $("q").value = "iris"; setType("mod");
      }));
    }
    if (S.type === "datapack") box.appendChild(notice(t("datapackInfo"), "info"));
    if (S.type === "world") box.appendChild(notice(t("worldInfo"), "info"));
    if (S.type === "modpack") box.appendChild(notice(S.source === "curseforge" ? t("cfModpacks") : t("modpackInfo"), S.source === "curseforge" ? "warn" : "info"));
  }

  // ---------------- CurseForge key ----------------
  function showKeyForm(error) {
    var e = $("empty");
    e.textContent = "";
    e.hidden = false;
    var c = h("div", "keycard");
    c.style.textAlign = "left";
    c.appendChild(h("h3", null, t("cfKeyTitle")));
    c.appendChild(h("p", null, t("cfKeyText")));
    var ol = h("ol");
    ["cfKeyStep1", "cfKeyStep2", "cfKeyStep3"].forEach(function (k) { ol.appendChild(h("li", null, t(k))); });
    c.appendChild(ol);
    var row = h("div", "keyrow");
    var input = h("input");
    input.type = "text"; input.placeholder = "$2a$10$…";
    input.setAttribute("autocomplete", "off"); input.setAttribute("autocapitalize", "off");
    input.setAttribute("autocorrect", "off"); input.setAttribute("spellcheck", "false");
    var save = h("button", "btn primary", t("cfKeySave"));
    save.type = "button";
    row.appendChild(input); row.appendChild(save);
    c.appendChild(row);
    var err = h("p", "err", error || "");
    var link = h("button", "link", t("cfKeyOpen"));
    link.type = "button";
    link.onclick = function () { openURL("https://console.curseforge.com/"); };
    c.appendChild(link);
    c.appendChild(err);
    e.appendChild(c);
    async function submit() {
      var key = input.value.trim();
      if (!key) return;
      save.disabled = true; err.textContent = t("cfKeyChecking");
      try {
        await request("curseforge", CF + "/games/" + CF_GAME, { testKey: key });
        await call("setKey", { key: key });
        S.cfKey = true;
        err.textContent = "";
        toast(t("cfKeySaved"), "ok");
        search(true);
      } catch (x) {
        err.textContent = x.status === 401 || x.status === 403 ? t("cfKeyBad") : (x.message || String(x));
        save.disabled = false;
      }
    }
    save.onclick = submit;
    input.onkeydown = function (ev) { if (ev.key === "Enter") submit(); };
  }

  async function keySheet() {
    var choice = await sheet({
      title: t("cfKeyChange"),
      rows: [{ value: "change", title: t("cfKeyChange") }, { value: "remove", title: t("cfKeyRemove") }]
    });
    if (choice === "change") { S.cfKey = false; search(true); }
    if (choice === "remove") {
      try { await call("setKey", { key: "" }); } catch (e) {}
      S.cfKey = false; search(true);
    }
  }

  // ---------------- detail ----------------
  function openDetail(it, tab) {
    S.detail = { item: it, tab: tab || "about", all: !S.compat, versions: null, body: null };
    $("backLabel").textContent = t("back");
    $("dTitleBar").textContent = it.title;
    $("detail").hidden = false;
    $("detail").scrollTop = 0;
    document.body.classList.add("locked");
    renderDetail();
    loadDetailBody(it);
    loadDetailVersions();
  }
  function closeDetail() {
    if (S.mine) loadMine(true);
    S.detail = null;
    $("detail").hidden = true;
    $("dwrap").textContent = "";
    document.body.classList.remove("locked");
  }

  function renderDetail() {
    var d = S.detail, it = d.item, w = $("dwrap");
    w.textContent = "";
    var hero = h("div", "hero");
    hero.appendChild(iconEl(it, "ic"));
    var ht = h("div");
    ht.appendChild(h("h1", null, it.title));
    if (it.author) ht.appendChild(h("div", "by", t("by", { a: it.author })));
    if (it.summary) ht.appendChild(h("p", "sum", it.summary));
    var stats = h("div", "stats");
    stats.appendChild(metaItem("download", t("downloads", { n: compact(it.downloads) })));
    if (it.follows) stats.appendChild(metaItem("heart", t("followers", { n: compact(it.follows) })));
    if (it.updated) stats.appendChild(metaItem("clock", t("updatedAgo", { d: ago(it.updated) })));
    (it.cats || []).slice(0, 4).forEach(function (c) { stats.appendChild(metaItem("tag", String(c).replace(/-/g, " "))); });
    ht.appendChild(stats);
    hero.appendChild(ht);
    w.appendChild(hero);

    w.appendChild(h("div", "actions")).id = "dActions";
    w.appendChild(h("p", "hint")).id = "dHint";
    renderDetailActions();

    var tabs = h("div", "seg dtabs");
    [["about", t("about")], ["versions", t("versions")], ["gallery", t("gallery")]].forEach(function (x) {
      if (x[0] === "gallery" && !(it.gallery && it.gallery.length)) return;
      var b = h("button", d.tab === x[0] ? "on" : "", x[1]);
      b.type = "button";
      b.onclick = function () { d.tab = x[0]; renderDetail(); };
      tabs.appendChild(b);
    });
    w.appendChild(tabs);

    var panel = h("div", "panel");
    w.appendChild(panel);
    if (d.tab === "about") renderAbout(panel);
    else if (d.tab === "versions") renderVersions(panel);
    else renderGallery(panel);
  }

  function renderDetailActions() {
    var d = S.detail;
    if (!d) return;
    var box = $("dActions"), hint = $("dHint");
    if (!box) return;
    var it = d.item;
    box.textContent = "";
    hint.textContent = ""; hint.className = "hint";
    var main = h("button", "get");
    main.type = "button";
    main.setAttribute("data-key", keyOf(it));
    main.setAttribute("data-i", "detail");
    paintButton(main, it);
    var inst = installedEntry(it);
    var latest = d.versions ? pickVersion(d.versions.filter(function (v) { return fits(v, it, profileInfo()); })) : null;
    var current = inst && d.versions ? d.versions.filter(function (v) { return v.id === inst.entry.version; })[0] : null;
    var canUpdate = inst && latest && latest.id && inst.entry.version && latest.id !== inst.entry.version && it.typeId !== "world" &&
      (!current || latest.date > current.date);
    if (canUpdate && !S.jobs[keyOf(it)]) {
      main.className = "get update";
      main.textContent = t("update");
      main.onclick = function () { install(it, latest); };
      hint.textContent = t("updateTo", { v: latest.name });
    } else {
      main.onclick = function () {
        if (S.jobs[keyOf(it)]) return;
        if (installedEntry(it) && it.typeId !== "modpack") return;
        install(it);
      };
      if (inst && inst.entry.versionName) hint.textContent = t("installedVersion", { v: inst.entry.versionName }) + (inst.entry.world ? " · " + inst.entry.world : "");
    }
    box.appendChild(main);
    var web = h("button", "btn", t("website"));
    web.type = "button";
    web.appendChild(svg("ext"));
    web.onclick = function () { openURL(it.url); };
    box.appendChild(web);
    if (inst && it.typeId === "mod") {
      var off = !!S.off[inst.key], sw = h("button", "btn", t(off ? "turnOn" : "turnOff"));
      sw.type = "button";
      sw.onclick = async function () {
        try { await call("switchMods", { profile: currentProfile().key, files: [inst.entry.file], on: off }); } catch (e) { toast(e.message || String(e), "warn"); }
        S.mods = null;
        await loadInstalled();
        renderDetailActions();
      };
      box.appendChild(sw);
    }
    if (inst && it.typeId !== "modpack") {
      var rm = h("button", "btn danger", t("remove"));
      rm.type = "button";
      rm.onclick = function () { removeInstalled(it); };
      box.appendChild(rm);
    }
    if (it.source === "curseforge" && it.blockedAll) { hint.textContent = t("blocked"); hint.className = "hint warn"; }
  }

  async function loadDetailBody(it) {
    var d = S.detail;
    try {
      var html = "";
      if (it.source === "modrinth") {
        var p = await loadProject("modrinth", it.id, it.typeId);
        if (p.gallery && p.gallery.length) it.gallery = p.gallery;
        if (!it.follows && p.follows) it.follows = p.follows;
        html = markdown(p.body || it.summary);
      } else {
        var r = await request("curseforge", CF + "/mods/" + encodeURIComponent(it.id) + "/description");
        html = typeof r.data === "string" ? r.data : "";
      }
      if (S.detail !== d) return;
      d.body = sanitize(html, it.source);
    } catch (e) {
      if (S.detail !== d) return;
      d.body = h("p", null, e.message || String(e));
    }
    if (d.tab === "about" || d.tab === "gallery") renderDetail();
  }

  async function loadDetailVersions() {
    var d = S.detail;
    d.versions = null;
    try {
      var list = await fetchVersions(d.item, !d.all);
      if (S.detail !== d) return;
      d.versions = list;
    } catch (e) {
      if (S.detail !== d) return;
      d.versions = [];
      d.versionError = e.message || String(e);
    }
    renderDetailActions();
    if (d.tab === "versions") renderDetail();
  }

  function renderAbout(panel) {
    var d = S.detail;
    if (!d.body) { var l = h("div", "loading"); l.appendChild(h("div", "spinner")); panel.appendChild(l); return; }
    var prose = h("div", "prose");
    prose.appendChild(d.body.cloneNode ? d.body.cloneNode(true) : d.body);
    panel.appendChild(prose);
  }

  function renderVersions(panel) {
    var d = S.detail, it = d.item, info = profileInfo();
    var tools = h("div", "vtools");
    var label = profileLabel(info);
    tools.appendChild(h("span", null, d.all || !label ? t("allVersions") : t("onlyCompat", { p: label })));
    if (label) {
      var tb = h("button", "btn", d.all ? t("compat", { p: label }) : t("showAll"));
      tb.type = "button";
      tb.onclick = function () { d.all = !d.all; loadDetailVersions(); renderDetail(); };
      tools.appendChild(tb);
    }
    panel.appendChild(tools);
    if (!d.versions) { var l = h("div", "loading"); l.appendChild(h("div", "spinner")); panel.appendChild(l); return; }
    if (!d.versions.length) {
      panel.appendChild(h("p", "hint", d.versionError || (d.all || !label ? t("noVersionsAll") : t("noVersions", { p: label }))));
      return;
    }
    var inst = installedEntry(it);
    var box = h("div", "vlist");
    d.versions.slice(0, d.limit || 60).forEach(function (v) {
      var row = h("div", "vrow");
      var tx = h("div", "vt");
      var b = h("b");
      b.appendChild(h("span", "kind " + v.kind, v.kind));
      b.appendChild(document.createTextNode(v.name));
      tx.appendChild(b);
      var bits = [];
      if (v.mcs.length) bits.push(v.mcs.length > 3 ? v.mcs.slice(-1)[0] + " – " + v.mcs[0] : v.mcs.join(", "));
      if (v.loaders.length) bits.push(v.loaders.map(function (x) { return LOADER_NAME[x] || x; }).join(", "));
      if (v.date) bits.push(day(v.date));
      if (v.file && v.file.size) bits.push(bytes(v.file.size));
      tx.appendChild(h("small", null, bits.join(" · ")));
      row.appendChild(tx);
      var btn = h("button", "get");
      btn.type = "button";
      if (inst && inst.entry.version === v.id) {
        btn.className = "get done"; btn.appendChild(svg("check")); btn.appendChild(document.createTextNode(t("installed")));
      } else if (v.blocked || !v.file || (it.typeId === "modpack" && it.source === "curseforge")) {
        btn.className = "get web"; btn.appendChild(document.createTextNode(t("website"))); btn.appendChild(svg("ext"));
        btn.onclick = function () { openURL(it.url); };
      } else {
        btn.textContent = t("install");
        btn.onclick = function () { install(it, v); };
        if (S.jobs[keyOf(it)]) btn.disabled = true;
      }
      row.appendChild(btn);
      box.appendChild(row);
    });
    panel.appendChild(box);
    if (d.versions.length > (d.limit || 60)) {
      var more = h("div", "more");
      var mb = h("button", "btn", t("showAll"));
      mb.type = "button";
      mb.onclick = function () { d.limit = d.versions.length; renderDetail(); };
      more.appendChild(mb);
      panel.appendChild(more);
    }
  }

  function renderGallery(panel) {
    var g = h("div", "gallery");
    (S.detail.item.gallery || []).forEach(function (x) {
      if (!x.thumb) return;
      var b = h("button");
      b.type = "button";
      var img = h("img");
      img.loading = "lazy"; img.alt = ""; img.referrerPolicy = "no-referrer"; img.src = x.thumb;
      b.appendChild(img);
      if (x.title) b.appendChild(h("span", null, x.title));
      b.onclick = function () { $("lightImg").src = x.url || x.thumb; $("lightbox").hidden = false; };
      g.appendChild(b);
    });
    panel.appendChild(g);
  }

  // ---------------- Markdown (Modrinth descriptions) ----------------
  function esc(s) { return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;"); }

  function inlineMd(src) {
    // Keep raw HTML tags as they are and format the text between them.
    var parts = String(src).split(/(<\/?[a-zA-Z][^<>]*>|<!--[\s\S]*?-->)/);
    for (var i = 0; i < parts.length; i += 2) parts[i] = mdText(parts[i]);
    return parts.join("");
  }
  function mdText(raw) {
    // Finished pieces (code, links, images) are parked as \0n\0 so later rules can't touch their URLs.
    var keep = [];
    function park(html) { keep.push(html); return "\u0000" + (keep.length - 1) + "\u0000"; }
    var s = raw.replace(/\u0000/g, "").replace(/`([^`]+)`/g, function (_, c) { return park("<code>" + esc(c) + "</code>"); });
    s = esc(s);
    s = s.replace(/!\[([^\]]*)\]\(\s*(?:&lt;)?([^)\s]+?)(?:&gt;)?(?:\s+&quot;.*?&quot;)?\s*\)/g, function (_, alt, url) {
      return park('<img src="' + url + '" alt="' + alt.replace(/\u0000\d+\u0000/g, "") + '">');
    });
    s = s.replace(/\[((?:[^\[\]]|\[[^\]]*\])+)\]\(\s*(?:&lt;)?([^)\s]+?)(?:&gt;)?(?:\s+&quot;.*?&quot;)?\s*\)/g, function (_, text, url) {
      return park('<a href="' + url + '">') + text + park("</a>");
    });
    s = s.replace(/&lt;(https?:\/\/[^\s&]+)&gt;/g, function (_, u) { return park('<a href="' + u + '">' + u + "</a>"); });
    s = s.replace(/(^|[\s(])(https?:\/\/[^\s<\u0000]+[^\s<.,:;'")\]\u0000])/g, function (_, pre, u) {
      var tail = "", q = u.indexOf("&quot;");
      if (q >= 0) { tail = u.slice(q); u = u.slice(0, q); }
      return pre + park('<a href="' + u + '">' + u + "</a>") + tail;
    });
    s = s.replace(/\*\*(?=\S)([\s\S]*?\S)\*\*/g, "<strong>$1</strong>").replace(/__(?=\S)([\s\S]*?\S)__/g, "<strong>$1</strong>");
    s = s.replace(/(^|[^*\w])\*(?=\S)([^*]*?\S)\*(?!\*)/g, "$1<em>$2</em>").replace(/(^|[^_\w])_(?=\S)([^_]*?\S)_(?![_\w])/g, "$1<em>$2</em>");
    s = s.replace(/~~(?=\S)([\s\S]*?\S)~~/g, "<del>$1</del>");
    s = s.replace(/ {2,}\n|\\\n/g, "<br>");
    for (var n = 0; n < 4 && s.indexOf("\u0000") >= 0; n++) s = s.replace(/\u0000(\d+)\u0000/g, function (_, k) { return keep[+k] || ""; });
    return s;
  }

  function markdown(src) {
    var lines = String(src || "").replace(/\r\n?/g, "\n").split("\n");
    var out = [], i = 0, m;
    function isBlockStart(l) {
      return /^\s{0,3}(#{1,6}\s|>|```|~~~|([-*_])(\s*\2){2,}\s*$)/.test(l) || /^\s*([-*+]|\d{1,9}[.)])\s+/.test(l) || /^\s*<\/?(div|p|center|details|summary|table|h[1-6]|ul|ol|blockquote|pre|hr|img|br|a)\b/i.test(l);
    }
    while (i < lines.length) {
      var line = lines[i];
      if ((m = /^\s*(```|~~~)/.exec(line))) {
        var fence = m[1], code = [];
        i++;
        while (i < lines.length && lines[i].trim().indexOf(fence) !== 0) code.push(lines[i++]);
        i++;
        out.push("<pre><code>" + esc(code.join("\n")) + "</code></pre>");
        continue;
      }
      if (!line.trim()) { i++; continue; }
      if ((m = /^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/.exec(line))) {
        out.push("<h" + m[1].length + ">" + inlineMd(m[2]) + "</h" + m[1].length + ">");
        i++; continue;
      }
      if (/^\s{0,3}([-*_])(\s*\1){2,}\s*$/.test(line)) { out.push("<hr>"); i++; continue; }
      if (/^\s{0,3}>/.test(line)) {
        var q = [];
        while (i < lines.length && /^\s{0,3}>/.test(lines[i])) q.push(lines[i++].replace(/^\s{0,3}>\s?/, ""));
        out.push("<blockquote>" + markdown(q.join("\n")) + "</blockquote>");
        continue;
      }
      if (line.indexOf("|") >= 0 && i + 1 < lines.length && /^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)+\|?\s*$/.test(lines[i + 1])) {
        var cells = function (l) { return l.trim().replace(/^\||\|$/g, "").split("|").map(function (c) { return c.trim(); }); };
        var head = cells(line);
        var tbl = "<table><thead><tr>" + head.map(function (c) { return "<th>" + inlineMd(c) + "</th>"; }).join("") + "</tr></thead><tbody>";
        i += 2;
        while (i < lines.length && lines[i].indexOf("|") >= 0 && lines[i].trim()) {
          tbl += "<tr>" + cells(lines[i]).map(function (c) { return "<td>" + inlineMd(c) + "</td>"; }).join("") + "</tr>";
          i++;
        }
        out.push(tbl + "</tbody></table>");
        continue;
      }
      if ((m = /^(\s*)([-*+]|\d{1,9}[.)])\s+/.exec(line))) {
        var ordered = /\d/.test(m[2]), base = m[1].length, items = [], cur = null;
        while (i < lines.length) {
          var l = lines[i], lm = /^(\s*)([-*+]|\d{1,9}[.)])\s+(.*)$/.exec(l);
          if (lm && lm[1].length <= base + 1) { cur = [lm[3]]; items.push(cur); i++; continue; }
          if (!l.trim()) {
            if (i + 1 < lines.length && /^\s+\S/.test(lines[i + 1]) && cur) { cur.push(""); i++; continue; }
            break;
          }
          if (cur && (/^\s+/.test(l) || !isBlockStart(l))) { cur.push(l.replace(/^\s{1,4}/, "")); i++; continue; }
          break;
        }
        out.push((ordered ? "<ol>" : "<ul>") + items.map(function (it) {
          var inner = it.join("\n");
          return "<li>" + (/\n\s*([-*+]|\d{1,9}[.)])\s+/.test(inner) || /\n\n/.test(inner) ? markdown(inner) : inlineMd(inner)) + "</li>";
        }).join("") + (ordered ? "</ol>" : "</ul>"));
        continue;
      }
      if (/^\s*<\/?[a-zA-Z][^>]*>/.test(line) || /^\s*<!--/.test(line)) {
        var html = [];
        while (i < lines.length && lines[i].trim()) html.push(lines[i++]);
        out.push(inlineMd(html.join("\n")));
        continue;
      }
      var para = [];
      while (i < lines.length && lines[i].trim() && (para.length === 0 || !isBlockStart(lines[i]))) para.push(lines[i++]);
      out.push("<p>" + inlineMd(para.join("\n")) + "</p>");
    }
    return out.join("\n");
  }

  // ---------------- HTML clean-up (all descriptions) ----------------
  var KEEP = {};
  ("A B STRONG I EM U S DEL STRIKE INS CODE PRE KBD SAMP P BR HR H1 H2 H3 H4 H5 H6 UL OL LI BLOCKQUOTE IMG TABLE THEAD TBODY TFOOT TR TH TD CAPTION " +
    "DIV SPAN CENTER DETAILS SUMMARY SUP SUB SMALL BIG FIGURE FIGCAPTION MARK ABBR DL DT DD SECTION ARTICLE HEADER FOOTER").split(" ").forEach(function (x) { KEEP[x] = 1; });
  var DROP = {};
  ("SCRIPT STYLE OBJECT EMBED FORM INPUT BUTTON TEXTAREA SELECT OPTION LINK META BASE NOSCRIPT TEMPLATE SVG MATH AUDIO VIDEO SOURCE TRACK " +
    "CANVAS FRAME FRAMESET APPLET TITLE HEAD PARAM PORTAL DIALOG").split(" ").forEach(function (x) { DROP[x] = 1; });

  function cleanLink(href, source) {
    if (!href) return "";
    href = String(href).trim();
    var m = /^(?:https?:\/\/(?:www\.)?curseforge\.com)?\/linkout\?remoteUrl=(.+)$/i.exec(href);
    if (m) { try { href = decodeURIComponent(decodeURIComponent(m[1])); } catch (e) { return ""; } }
    if (href.charAt(0) === "/" && href.charAt(1) !== "/") href = (source === "curseforge" ? "https://www.curseforge.com" : "https://modrinth.com") + href;
    return /^https?:\/\//i.test(href) ? href : "";
  }
  function youtubeId(src) {
    var m = /(?:youtube(?:-nocookie)?\.com\/embed\/|youtu\.be\/|youtube\.com\/watch\?v=)([\w-]{6,})/i.exec(src || "");
    return m ? m[1] : "";
  }

  function sanitize(html, source) {
    var doc = new DOMParser().parseFromString("<!DOCTYPE html><html><body>" + html + "</body></html>", "text/html");
    var frag = document.createDocumentFragment();
    walk(doc.body, frag, source, 0);
    return frag;
  }
  function walk(src, dst, source, depth) {
    if (depth > 60) return;
    var nodes = src.childNodes;
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i];
      if (n.nodeType === 3) { dst.appendChild(document.createTextNode(n.nodeValue)); continue; }
      if (n.nodeType !== 1) continue;
      var tag = n.tagName.toUpperCase();
      if (tag === "IFRAME") {
        var yt = youtubeId(n.getAttribute("src"));
        if (yt) {
          var v = document.createElement("a");
          v.className = "video";
          v.href = "https://www.youtube.com/watch?v=" + yt;
          v.appendChild(svg("play"));
          v.appendChild(document.createTextNode(t("video") + " (YouTube)"));
          var p = document.createElement("p");
          p.appendChild(v);
          dst.appendChild(p);
        }
        continue;
      }
      if (DROP[tag]) continue;
      if (!KEEP[tag]) { walk(n, dst, source, depth + 1); continue; }
      var e = document.createElement(tag === "CENTER" ? "div" : tag);
      if (tag === "CENTER") e.className = "center";
      var align = (n.getAttribute("align") || "").toLowerCase();
      var style = (n.getAttribute("style") || "").toLowerCase();
      if (align === "center" || /text-align\s*:\s*center/.test(style)) e.classList.add("al-center");
      else if (align === "right" || /text-align\s*:\s*right/.test(style)) e.classList.add("al-right");
      if (tag === "A") {
        var href = cleanLink(n.getAttribute("href"), source);
        if (href) e.setAttribute("href", href);
      } else if (tag === "IMG") {
        var srcUrl = httpsUrl(n.getAttribute("src") || n.getAttribute("data-src") || "");
        if (!srcUrl) continue;
        e.setAttribute("src", srcUrl);
        e.setAttribute("loading", "lazy");
        e.setAttribute("referrerpolicy", "no-referrer");
        e.setAttribute("alt", n.getAttribute("alt") || "");
        var wd = parseInt(n.getAttribute("width"), 10), hg = parseInt(n.getAttribute("height"), 10);
        if (wd > 0 && wd < 4000) e.setAttribute("width", wd);
        if (hg > 0 && hg < 4000 && wd > 0) e.setAttribute("height", hg);
      } else if (tag === "TD" || tag === "TH") {
        ["colspan", "rowspan"].forEach(function (a) { var x = parseInt(n.getAttribute(a), 10); if (x > 1 && x < 50) e.setAttribute(a, x); });
      } else if (tag === "OL") {
        var st = parseInt(n.getAttribute("start"), 10);
        if (st > 1) e.setAttribute("start", st);
      } else if (tag === "DETAILS" && n.hasAttribute("open")) {
        e.setAttribute("open", "");
      }
      walk(n, e, source, depth + 1);
      dst.appendChild(e);
    }
  }

  // ---------------- sheets, toasts ----------------
  function sheet(opts) {
    return new Promise(function (resolve) {
      var s = $("sheet");
      s.textContent = "";
      var c = h("div", "scard");
      if (opts.title) c.appendChild(h("h3", null, opts.title));
      if (opts.text) c.appendChild(h("p", "stext", opts.text));
      function done(v) { s.hidden = true; s.textContent = ""; s.onclick = null; resolve(v); }
      if (opts.rows) {
        var list = h("div", "slist");
        opts.rows.forEach(function (r) {
          var b = h("button", "srow");
          b.type = "button";
          if (r.icon) { var img = h("img"); img.alt = ""; img.src = r.icon; b.appendChild(img); }
          var sp = h("span");
          sp.appendChild(h("b", null, r.title));
          if (r.sub) sp.appendChild(h("small", null, r.sub));
          b.appendChild(sp);
          if (r.selected) b.appendChild(svg("check")).setAttribute("class", "check");
          b.onclick = function (ev) { ev.stopPropagation(); done(r.value); };
          list.appendChild(b);
        });
        c.appendChild(list);
      }
      var btns = h("div", "sbtns");
      (opts.buttons || [{ value: null, title: t("cancel") }]).forEach(function (bt) {
        var b = h("button", bt.cls || "", bt.title);
        b.type = "button";
        b.onclick = function (ev) { ev.stopPropagation(); done(bt.value); };
        btns.appendChild(b);
      });
      c.appendChild(btns);
      c.onclick = function (ev) { ev.stopPropagation(); };
      s.appendChild(c);
      s.onclick = function () { done(null); };
      s.hidden = false;
    });
  }
  function confirmSheet(title, text, ok, danger) {
    return sheet({ title: title, text: text, buttons: [{ value: false, title: t("cancel") }, { value: true, title: ok, cls: danger ? "danger" : "strong" }] })
      .then(function (v) { return v === true; });
  }
  async function pickWorld(prof) {
    var worlds = [];
    try { worlds = await call("worlds", { profile: prof.key }); } catch (e) { worlds = []; }
    if (!worlds || !worlds.length) { toast(t("noWorlds"), "warn"); return ""; }
    var v = await sheet({ title: t("pickWorld"), rows: worlds.map(function (w) { return { value: w.folder, title: w.name || w.folder, sub: w.played ? day(w.played) : "" }; }) });
    return v || "";
  }
  function toast(text, kind) {
    var box = $("toasts");
    var el = h("div", "toast " + (kind || ""));
    if (kind) el.appendChild(svg(kind === "ok" ? "check" : "warn"));
    el.appendChild(document.createTextNode(text));
    box.appendChild(el);
    while (box.children.length > 3) box.removeChild(box.firstChild);
    setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, kind === "warn" ? 5200 : 3600);
  }

  // ---------------- my mods: turn off, update, remove ----------------
  // What Modrinth says about a file, by its checksum: so mods that were put there by hand are known too
  var known = {}, projects = {};

  function modItem(m) {
    var k = known[m.sha1], e = m.key && S.installed[m.key];
    if (k && k.project) {
      var p = projects[k.project] || {};
      return { source: "modrinth", id: k.project, typeId: "mod", title: p.title || (e && e.title) || nameStem(m.file), icon: p.icon || (e && e.icon) || "" };
    }
    if (e && e.id) return { source: e.source || "modrinth", id: String(e.id), typeId: "mod", title: e.title || nameStem(m.file), icon: e.icon || "" };
    return { source: "", id: "", typeId: "mod", title: m.file.replace(/\.jar$/i, ""), icon: "" };
  }
  function newer(v, cur) { return !!(v && v.file && cur && v.id !== cur.id && v.date > cur.date); }

  async function loadMine(quiet) {
    var prof = currentProfile(), gen = ++S.mineGen, mods = [];
    if (!quiet) { S.mods = null; renderMine(); }
    if (prof) { try { mods = await call("modList", { profile: prof.key }); } catch (e) { mods = []; } }
    if (gen !== S.mineGen) return;
    (mods || []).forEach(function (m) { m.next = null; });
    S.mods = mods || [];
    S.checking = !!(prof && S.mods.length);
    S.checkError = "";
    renderMine();
    if (!S.checking) return;
    try { await checkMine(prof, S.mods, gen); } catch (e) { if (gen === S.mineGen) S.checkError = e && e.message ? e.message : String(e); }
    if (gen !== S.mineGen) return;
    S.checking = false;
    renderMine();
  }

  function post(path, body) { return request("modrinth", MR + path, { method: "POST", body: JSON.stringify(body) }); }
  async function checkMine(prof, mods, gen) {
    var hashes = mods.map(function (m) { return m.sha1; }).filter(Boolean), i, r, k;
    var ask = hashes.filter(function (x) { return !(x in known); });
    if (ask.length) {
      r = await post("/version_files", { hashes: ask, algorithm: "sha1" });
      ask.forEach(function (x) { known[x] = r[x] ? fromModrinthVersion(r[x]) : null; });
    }
    var ids = {};
    mods.forEach(function (m) { var v = known[m.sha1]; if (v && v.project && !projects[v.project]) ids[v.project] = 1; });
    ids = Object.keys(ids);
    for (i = 0; i < ids.length; i += 80) {
      (await request("modrinth", MR + "/projects?" + qs({ ids: JSON.stringify(ids.slice(i, i + 80)) })) || []).forEach(function (p) {
        projects[p.id] = { title: p.title || "", icon: httpsUrl(p.icon_url) };
      });
    }
    if (gen !== S.mineGen) return;
    renderMine();

    var info = prof.info, loaders = loaderList(info.loader), next = {};
    if (!loaders.length || !info.mc) return;
    var there = hashes.filter(function (x) { return known[x]; });
    if (there.length) {
      r = await post("/version_files/update", { hashes: there, algorithm: "sha1", loaders: loaders, game_versions: [info.mc] });
      for (k in r) next[k] = fromModrinthVersion(r[k]);
    }
    for (i = 0; i < mods.length; i++) {
      var m = mods[i], cur = known[m.sha1], e = m.key && S.installed[m.key];
      if (cur) {
        var v = next[m.sha1];
        // Not from a finished version to a test version
        if (newer(v, cur) && cur.kind === "release" && v.kind !== "release") v = await bestVersion(modItem(m));
        if (newer(v, cur) && (v.kind === "release" || cur.kind !== "release")) m.next = v;
      } else if (e && e.source === "curseforge" && S.cfKey) {
        try {
          var list = await fetchVersions(modItem(m), true), best = pickVersion(list);
          var was = list.filter(function (x) { return x.id === String(e.version); })[0];
          if (best && !best.blocked && newer(best, was)) m.next = best;
        } catch (e2) {}
      }
    }
    // A mod may need exactly one version of another, such as Iris of Sodium: that one is taken
    var pins = {};
    mods.forEach(function (m) { ((m.next || known[m.sha1] || {}).deps || []).forEach(function (d) { if (d.version) pins[d.project] = d.version; }); });
    for (i = 0; i < mods.length; i++) {
      var c = known[mods[i].sha1], pin = c && pins[c.project];
      if (!mods[i].next || !pin || pin === mods[i].next.id) continue;
      mods[i].next = null;
      if (pin === c.id) continue;
      try {
        var exact = fromModrinthVersion(await request("modrinth", MR + "/version/" + encodeURIComponent(pin)));
        if (exact.file && fits(exact, modItem(mods[i]), info)) mods[i].next = exact;
      } catch (e3) {}
    }
  }

  // The mods that do not work without one of these, and the ones that do not work without those
  function neededBy(list) {
    var out = list.slice(), more = true;
    while (more) {
      more = false;
      S.mods.forEach(function (m) {
        if (!m.on || out.indexOf(m) >= 0 || !known[m.sha1]) return;
        var needs = known[m.sha1].deps.some(function (d) { return out.some(function (o) { return known[o.sha1] && known[o.sha1].project === d.project; }); });
        if (needs) { out.push(m); more = true; }
      });
    }
    return out.slice(list.length);
  }
  function needs(list) {
    var out = list.slice();
    for (var i = 0; i < out.length; i++) {
      ((known[out[i].sha1] || {}).deps || []).forEach(function (d) {
        S.mods.forEach(function (m) { if (!m.on && out.indexOf(m) < 0 && known[m.sha1] && known[m.sha1].project === d.project) out.push(m); });
      });
    }
    return out.slice(list.length);
  }
  function titles(list) {
    var names = list.slice(0, 6).map(function (m) { return modItem(m).title; }).join(", ");
    return list.length > 6 ? names + " …" : names;
  }

  async function switchMods(list, on) {
    var prof = currentProfile(), also;
    if (!prof || S.updating) return;
    if (on) {
      also = needs(list);
      if (also.length) toast(t("alsoOn", { l: titles(also) }), "ok");
    } else {
      also = neededBy(list);
      if (also.length && !await confirmSheet(t("offTitle", { n: titles(list) }), t("offText", { l: titles(also) }), t("offAlso", { k: also.length + list.length }), false)) { renderMine(); return; }
    }
    list = list.concat(also).filter(function (m) { return m.on !== on; });
    try {
      await call("switchMods", { profile: prof.key, files: list.map(function (m) { return m.file; }), on: on });
      list.forEach(function (m) { m.on = on; });
    } catch (e) { toast(e && e.message ? e.message : String(e), "warn"); loadMine(true); }
    renderMine();
    loadInstalled();
  }

  async function removeMine(m) {
    var prof = currentProfile(), title = modItem(m).title;
    if (!prof || S.updating || !await confirmSheet(t("removeTitle", { n: title }), t("removeFile", { f: m.file }), t("remove"), true)) return;
    try { await call("removeMod", { profile: prof.key, file: m.file }); toast(t("removed", { n: title }), "ok"); }
    catch (e) { toast(e && e.message ? e.message : String(e), "warn"); }
    await loadInstalled();
    loadMine(true);
  }

  async function updateMods(list) {
    var prof = currentProfile(), done = 0, left = [], missing = [], seen = {};
    if (!prof || S.updating || !list.length) return;
    S.mods.forEach(function (m) { var it = modItem(m); if (it.id && m.on) seen[keyOf(it)] = true; });
    for (var i = 0; i < list.length; i++) {
      var m = list[i], it = modItem(m), key = keyOf(it), v = m.next;
      S.updating = t("updating", { i: i + 1, k: list.length, n: it.title });
      renderMine();
      try {
        var plan = [], deps = m.on ? await resolveDeps(it, v, prof.info, seen, 1) : [];
        deps.forEach(function (d) { if (d.missing) missing.push(d.item.title); else plan.push(d); });
        plan.push({ item: it, version: v, replaces: m.file });
        for (var j = 0; j < plan.length; j++) {
          var p = plan[j];
          await call("install", {
            job: key, profile: prof.key, type: "mod", world: "", file: p.version.file, replaces: p.replaces || "",
            meta: { key: keyOf(p.item), source: p.item.source, id: p.item.id, title: p.item.title, version: p.version.id, versionName: p.version.name, icon: p.item.icon || "" }
          });
        }
        done++;
      } catch (e) { left.push(it.title); }
    }
    S.updating = "";
    if (done) toast(t("updatedMods", { k: done }), "ok");
    if (left.length) toast(t("notUpdated", { l: left.join(", ") }), "warn");
    if (missing.length) toast(t("depsMissing", { l: missing.join(", ") }), "warn");
    await loadInstalled();
    loadMine(true);
  }

  function renderMine() {
    var list = $("list");
    if (!S.mine) return;
    $("empty").hidden = true;
    $("more").textContent = "";
    $("credit").textContent = "";
    list.textContent = "";
    list.className = "mine";
    if (!S.mods) { $("more").appendChild(h("div", "spinner")); return; }
    if (!S.mods.length) { showEmpty(t("noMods"), t("noModsText"), t("findMods"), function () { setType("mod"); }); return; }
    var q = S.query.toLowerCase(), off = S.mods.filter(function (m) { return !m.on; }), ready = S.mods.filter(function (m) { return m.next; });
    var shown = S.mods.filter(function (m) { return !q || modItem(m).title.toLowerCase().indexOf(q) >= 0 || m.file.toLowerCase().indexOf(q) >= 0; });
    shown.sort(function (a, b) { return (b.next ? 1 : 0) - (a.next ? 1 : 0) || modItem(a).title.localeCompare(modItem(b).title); });

    var bar = h("div", "mbar"), text = h("div", "mt");
    text.appendChild(h("b", null, t("modCount", { k: S.mods.length }) + (off.length ? " · " + t("offCount", { k: off.length }) : "")));
    text.appendChild(h("small", S.checkError ? "warn" : "", S.updating || (S.checking ? t("checking") : S.checkError ? S.checkError : ready.length ? t("canUpdate", { k: ready.length }) : profileInfo().loader ? t("upToDate") : "")));
    bar.appendChild(text);
    if (S.updating || S.checking) bar.appendChild(h("div", "spinner"));
    if (!S.updating) {
      var all = h("button", "btn", off.length ? t("allOn") : t("allOff"));
      all.type = "button";
      all.onclick = function () { switchMods(off.length ? off : S.mods.slice(), !!off.length); };
      bar.appendChild(all);
      if (ready.length) {
        var up = h("button", "btn primary", t("updateAll", { k: ready.length }));
        up.type = "button";
        up.onclick = function () { updateMods(ready); };
        bar.appendChild(up);
      }
    }
    list.appendChild(bar);

    var box = h("div", "vlist");
    shown.forEach(function (m) {
      var it = modItem(m), cur = known[m.sha1], row = h("div", "vrow mod" + (m.on ? "" : " off")), vt = h("div", "vt");
      row.appendChild(iconEl(it, "ic"));
      vt.appendChild(h("b", null, it.title));
      vt.appendChild(h("small", null, "\u2066" + (cur ? cur.number : m.file) + (m.next ? " → " + m.next.number : "") + " · " + bytes(m.size) + "\u2069"));
      if (it.id) vt.onclick = function () {
        loadProject(it.source, it.id, "mod").then(function (p) { openDetail(p, "versions"); }, function (e) { toast(e.message || String(e), "warn"); });
      };
      row.appendChild(vt);
      if (m.next && !S.updating) {
        var u = h("button", "get update", t("update"));
        u.type = "button";
        u.onclick = function () { updateMods([m]); };
        row.appendChild(u);
      }
      var rm = h("button", "bin");
      rm.type = "button";
      rm.setAttribute("aria-label", t("remove") + " " + it.title);
      rm.appendChild(svg("trash"));
      rm.onclick = function () { removeMine(m); };
      row.appendChild(rm);
      var sw = h("button", "switch" + (m.on ? " on" : ""));
      sw.type = "button";
      sw.setAttribute("role", "switch");
      sw.setAttribute("aria-checked", m.on ? "true" : "false");
      sw.setAttribute("aria-label", it.title);
      sw.disabled = !!S.updating;
      sw.appendChild(h("i"));
      sw.onclick = function () { switchMods([m], !m.on); };
      row.appendChild(sw);
      box.appendChild(row);
    });
    if (shown.length) list.appendChild(box); else showEmpty(t("noResults"), t("noResultsPlain"));
  }

  // ---------------- top bar ----------------
  function applyText() {
    document.documentElement.lang = S.lang; document.documentElement.dir = S.lang === "ar" ? "rtl" : "ltr";
    document.title = t("title");
    var nodes = document.querySelectorAll("[data-t]");
    for (var i = 0; i < nodes.length; i++) nodes[i].textContent = t(nodes[i].getAttribute("data-t"));
    var tabs = $("tabs");
    tabs.textContent = "";
    [{ id: "mine" }].concat(TYPES).forEach(function (ty) {
      var b = h("button", "");
      b.type = "button";
      b.setAttribute("data-type", ty.id);
      b.appendChild(svg(ty.id));
      b.appendChild(document.createTextNode(t("t_" + ty.id)));
      tabs.appendChild(b);
    });
    var sort = $("sort");
    sort.textContent = "";
    ["relevance", "downloads", "updated", "newest"].forEach(function (k) {
      var o = h("option", null, t("s_" + k));
      o.value = k;
      sort.appendChild(o);
    });
    sort.value = S.sort;
    paintTop();
  }
  function paintTop() {
    var src = document.querySelectorAll("#source button");
    for (var i = 0; i < src.length; i++) src[i].classList.toggle("on", src[i].getAttribute("data-src") === S.source);
    var tabs = document.querySelectorAll("#tabs button");
    for (var j = 0; j < tabs.length; j++) tabs[j].classList.toggle("on", tabs[j].getAttribute("data-type") === (S.mine ? "mine" : S.type));
    $("source").hidden = $("sortPill").hidden = S.mine;
    $("q").placeholder = t("search_" + (S.mine ? "mine" : S.type));
    $("qClear").hidden = !$("q").value;
    $("sortLabel").textContent = t("s_" + S.sort);
    var prof = currentProfile();
    $("tName").textContent = prof ? prof.name : "–";
    $("tMeta").textContent = prof ? (profileLabel(prof.info) || prof.version) : "";
    if (prof && prof.icon) $("tIcon").src = prof.icon;
    var label = profileLabel();
    var c = $("compat");
    c.textContent = "";
    c.className = "pill " + (S.compat && label ? "on" : "off");
    c.hidden = !label || S.mine || S.type === "modpack";
    if (S.compat && label) c.appendChild(svg("check"));
    c.appendChild(document.createTextNode(S.compat && label ? t("compat", { p: label }) : t("compatAny")));
    $("folder").hidden = !prof || (!S.mine && S.type === "modpack");
    $("folder").setAttribute("aria-label", t("openFolder"));
  }
  function setSource(src) {
    if (src === S.source) return;
    S.source = src; store("source", src);
    paintTop(); search(true);
  }
  function setType(type) {
    S.mine = type === "mine"; store("mine", S.mine);
    if (!S.mine) { S.type = type; store("type", type); }
    else if (S.query) { S.query = ""; $("q").value = ""; }
    paintTop(); search(true);
    window.scrollTo(0, 0);
  }
  function setCompat(on) {
    S.compat = on; store("compat", on);
    paintTop(); search(true);
  }
  async function chooseProfile() {
    if (!S.profiles.length) { toast(t("noProfile"), "warn"); return; }
    var v = await sheet({
      title: t("pickProfile"),
      rows: S.profiles.map(function (p) { return { value: p.key, title: p.name, sub: profileLabel(p.info) || p.version, icon: p.icon, selected: p.key === S.profile }; })
    });
    if (!v || v === S.profile) return;
    S.profile = v; store("profile", v);
    paintTop();
    S.mods = null;
    await loadInstalled();
    search(true);
  }

  // ---------------- startup ----------------
  async function init() {
    var data = {};
    try { data = await call("init"); } catch (e) { data = {}; }
    S.lang = String(data.lang || navigator.language || "en").slice(0, 2).toLowerCase();
    S.latest = data.latest || null;
    S.cfKey = !!data.cfKey;
    S.crystal = data.crystal || "";
    S.profiles = (data.profiles || []).map(function (p) { p.info = parseProfile(p); return p; });
    var remembered = load("profile", null);
    var has = function (k) { return S.profiles.some(function (p) { return p.key === k; }); };
    if (!S.profile || !has(S.profile)) S.profile = has(remembered) ? remembered : (has(data.selected) ? data.selected : (S.profiles[0] && S.profiles[0].key));
    applyText();
    await loadInstalled();
  }

  async function refresh() {
    var before = S.profile + "|" + JSON.stringify(profileInfo());
    await init();
    if (S.profile + "|" + JSON.stringify(profileInfo()) !== before) search(true);
    else if (S.mine) loadMine(true);
    if (S.detail) renderDetailActions();
  }

  function bind() {
    $("source").addEventListener("click", function (e) {
      var b = e.target.closest("button[data-src]");
      if (b) setSource(b.getAttribute("data-src"));
    });
    $("tabs").addEventListener("click", function (e) {
      var b = e.target.closest("button[data-type]");
      if (b && b.getAttribute("data-type") !== (S.mine ? "mine" : S.type)) { S.mods = null; setType(b.getAttribute("data-type")); }
    });
    $("target").addEventListener("click", chooseProfile);
    $("compat").addEventListener("click", function () { setCompat(!S.compat); });
    $("folder").addEventListener("click", function () {
      var prof = currentProfile();
      if (prof) call("openFolder", { profile: prof.key, type: S.mine ? "mod" : S.type }).catch(function () {});
    });
    $("sort").addEventListener("change", function () { S.sort = this.value; store("sort", S.sort); paintTop(); search(true); });
    var timer = null;
    $("q").addEventListener("input", function () {
      $("qClear").hidden = !this.value;
      clearTimeout(timer);
      var v = this.value;
      timer = setTimeout(function () { if (v.trim() !== S.query) { S.query = v.trim(); search(true); } }, 380);
    });
    $("q").addEventListener("keydown", function (e) { if (e.key === "Enter") this.blur(); });
    $("qClear").addEventListener("click", function (e) {
      e.preventDefault();
      $("q").value = ""; this.hidden = true;
      if (S.query) { S.query = ""; search(true); }
    });
    $("list").addEventListener("click", function (e) {
      var art = e.target.closest(".item");
      if (!art) return;
      var it = S.items[+art.getAttribute("data-i")];
      if (!it) return;
      var btn = e.target.closest(".get");
      if (btn) {
        e.stopPropagation();
        if (S.jobs[keyOf(it)]) return;
        if (it.typeId === "modpack" && it.source === "curseforge") { openURL(it.url); return; }
        if (installedEntry(it)) { openDetail(it, "versions"); return; }
        install(it);
        return;
      }
      openDetail(it);
    });
    $("back").addEventListener("click", closeDetail);
    $("detail").addEventListener("scroll", function () { $("dbar").classList.toggle("scrolled", this.scrollTop > 90); });
    $("detail").addEventListener("click", function (e) {
      var a = e.target.closest(".prose a[href]");
      if (a) { e.preventDefault(); openURL(a.getAttribute("href")); }
    });
    $("lightbox").addEventListener("click", function () { this.hidden = true; $("lightImg").removeAttribute("src"); });
    window.addEventListener("scroll", function () {
      if (S.loading || S.done || S.detail) return;
      if (window.innerHeight + window.scrollY > document.documentElement.scrollHeight - 700) search(false);
    }, { passive: true });
  }

  // ---------------- game controller ----------------
  // The app forwards controller buttons here (pad("up"), pad("a"), ...); it returns whether the
  // page used the button. Focus moves between whatever can be pressed in the top layer.
  var padFocus = null;
  function padLayer() {
    if (!$("lightbox").hidden) return $("lightbox");
    if (!$("sheet").hidden) return $("sheet");
    if (!$("detail").hidden) return $("detail");
    return document.body;
  }
  function padItems() {
    var layer = padLayer(), out = [];
    var nodes = layer.querySelectorAll("button, a[href], input, select, .item");
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      if (el.disabled || el.closest("[hidden]")) continue;
      if (layer === document.body && (el.closest("#detail") || el.closest("#sheet") || el.closest("#lightbox"))) continue;
      if (el.matches(".item button")) continue;   // the card itself takes the focus; X installs
      var r = el.getBoundingClientRect();
      if (r.width > 0 && r.height > 0) out.push(el);
    }
    return out;
  }
  function padSet(el) {
    if (padFocus) padFocus.classList.remove("pfocus");
    padFocus = el;
    if (!el) return;
    el.classList.add("pfocus");
    el.scrollIntoView({ block: el.classList.contains("item") ? "center" : "nearest", inline: "nearest", behavior: "smooth" });
  }
  function padMove(dir) {
    var items = padItems();
    if (!padFocus || items.indexOf(padFocus) < 0) { padSet(items[0] || null); return !!items[0]; }
    var a = padFocus.getBoundingClientRect(), best = null, bestScore = Infinity;
    items.forEach(function (el) {
      if (el === padFocus) return;
      var b = el.getBoundingClientRect(), main, side;
      if (dir === "right") { if (b.left < a.right - 2) return; main = b.left - a.right; side = Math.max(0, b.top - a.bottom, a.top - b.bottom); }
      else if (dir === "left") { if (b.right > a.left + 2) return; main = a.left - b.right; side = Math.max(0, b.top - a.bottom, a.top - b.bottom); }
      else if (dir === "down") { if (b.top < a.bottom - 2) return; main = b.top - a.bottom; side = Math.max(0, b.left - a.right, a.left - b.right); }
      else { if (b.bottom > a.top + 2) return; main = a.top - b.bottom; side = Math.max(0, b.left - a.right, a.left - b.right); }
      var score = main + side * 3 + (side > 0 ? 400 : 0);
      if (score < bestScore) { bestScore = score; best = el; }
    });
    if (best) padSet(best);
    return !!best;
  }
  function padStepSelect(sel, step) {
    var i = Math.max(0, Math.min(sel.options.length - 1, sel.selectedIndex + step));
    if (i === sel.selectedIndex) return;
    sel.selectedIndex = i;
    sel.dispatchEvent(new Event("change", { bubbles: true }));
  }
  // Typing with the controller: the app shows its own keyboard and sends the text here
  var padTyping = null;
  function padType(el) {
    padTyping = el;
    if (el.type === "search" || el.id === "q") padSet(null);
    return "type:" + (el.value || "");
  }
  function padText(value, enter) {
    var el = padTyping;
    if (!el) return;
    el.value = value;
    el.dispatchEvent(new Event("input", { bubbles: true }));
    if (enter) {
      el.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
      padTyping = null;
    }
  }
  function pad(button) {
    var el = padFocus && padItems().indexOf(padFocus) >= 0 ? padFocus : null;
    switch (button) {
      case "left": case "right":
        // Left and right change the sort order while it has the focus
        if (el && el.tagName === "SELECT") { padStepSelect(el, button === "right" ? 1 : -1); return true; }
        return padMove(button);
      case "up": case "down":
        return padMove(button);
      case "a":
        if (!el) return padMove("down");
        if (el.tagName === "SELECT") { padStepSelect(el, el.selectedIndex + 1 < el.options.length ? 1 : -el.selectedIndex); return true; }
        if (el.tagName === "INPUT") return padType(el);
        el.click();
        return true;
      case "x":
        // Install the focused card, like its Get button
        if (el && el.classList.contains("item")) { var get = el.querySelector(".get"); if (get) { get.click(); return true; } }
        return false;
      case "y":
        return padType($("q"));
      case "b":
        if (document.activeElement && document.activeElement.tagName === "INPUT") { document.activeElement.blur(); return true; }
        if (!$("lightbox").hidden) { $("lightbox").click(); padSet(null); return true; }
        if (!$("sheet").hidden) { $("sheet").click(); padSet(null); return true; }
        if (!$("detail").hidden) { closeDetail(); padSet(null); return true; }
        if (el) { padSet(null); return true; }
        return false;
    }
    return false;
  }
  document.addEventListener("touchstart", function () { padSet(null); }, { passive: true });

  window.CrystallBrowse = { progress: progress, refresh: refresh, pad: pad, padText: padText };

  S.source = load("source", "modrinth") === "curseforge" ? "curseforge" : "modrinth";
  var savedType = load("type", "mod");
  S.type = TYPES.some(function (x) { return x.id === savedType; }) ? savedType : "mod";
  var savedSort = load("sort", "relevance");
  S.sort = CF_SORT[savedSort] ? savedSort : "relevance";
  S.compat = load("compat", true) !== false;
  S.mine = load("mine", false) === true;
  bind();
  init().then(function () { search(true); });
})();
