// The controller focus ring for Crystall's web pages: a glowing gradient outline that slowly
// turns and glides from one item to the next. It follows whatever has the "focus" (Home) or
// "pfocus" (Mods & more) class. The app sets the colours with CrystallRing.style({...}).
(function () {
  "use strict";
  var css = [
    "@property --cr-a { syntax: '<angle>'; inherits: false; initial-value: 0deg; }",
    "#crRing { position: fixed; left: 0; top: 0; width: 0; height: 0; pointer-events: none; z-index: 2147483000; display: none;",
    "  filter: drop-shadow(0 0 6px var(--cr1)) drop-shadow(0 0 12px color-mix(in srgb, var(--cr3) 45%, transparent)); will-change: transform; }",
    "#crRing i { position: absolute; inset: 0; border-radius: inherit; padding: 3.5px; box-sizing: border-box;",
    "  background: conic-gradient(from var(--cr-a), var(--cr1), var(--cr2), var(--cr3), var(--cr1));",
    "  -webkit-mask: linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0); -webkit-mask-composite: xor;",
    "  mask: linear-gradient(#000 0 0) content-box exclude, linear-gradient(#000 0 0); }",
    "#crRing.spin i { animation: crSpin 3.2s linear infinite; }",
    "#crRing.spin { animation: crGlow 2.8s ease-in-out infinite; }",
    "@keyframes crSpin { to { --cr-a: 360deg; } }",
    "@keyframes crGlow { 50% { filter: drop-shadow(0 0 10px var(--cr1)) drop-shadow(0 0 18px color-mix(in srgb, var(--cr3) 55%, transparent)); } }",
    // On every move the ring pops in softly on the new item (no sliding)
    "#crRing.in { animation: crIn .18s ease-out; }",
    "#crRing.spin.in { animation: crGlow 2.8s ease-in-out infinite, crIn .18s ease-out; }",
    "@keyframes crIn { from { opacity: 0; scale: .96; } to { opacity: 1; scale: 1; } }",
    "@media (prefers-reduced-motion: reduce) { #crRing.spin i, #crRing.spin, #crRing.in { animation: none; } }",
    // The old outlines step aside for the ring
    ".focus, .pfocus { outline: none !important; }",
    "body.cr-on .focus, body.cr-on .pfocus { box-shadow: none !important; }"
  ].join("\n");
  var style = document.createElement("style");
  style.textContent = css;
  document.head.appendChild(style);

  var ring = document.createElement("div");
  ring.id = "crRing";
  ring.appendChild(document.createElement("i"));
  var root = document.documentElement;
  var colors = ["#b46cff", "#ff6ec7", "#5aa8ff"], animated = true;
  function applyColors() {
    root.style.setProperty("--cr1", colors[0]);
    root.style.setProperty("--cr2", colors[1]);
    root.style.setProperty("--cr3", colors[2]);
    ring.classList.toggle("spin", animated);
  }
  applyColors();
  function attach() {
    if (!ring.parentNode && document.body) {
      document.body.appendChild(ring);
      document.body.classList.add("cr-on");
    }
  }

  var target = null, pos = null, raf = 0;
  function radiusOf(el) {
    var r = parseFloat(getComputedStyle(el).borderTopLeftRadius) || 0;
    return r;
  }
  function frame() {
    raf = 0;
    attach();
    var el = document.querySelector(".focus, .pfocus");
    if (!el || !el.isConnected) { ring.style.display = "none"; target = null; pos = null; return; }
    var r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) { ring.style.display = "none"; raf = requestAnimationFrame(frame); return; }
    // Rows that fill a card get the ring just inside, everything else just outside
    var gap = el.classList.contains("row") ? -1 : 4;
    var want = { x: r.left - gap, y: r.top - gap, w: r.width + gap * 2, h: r.height + gap * 2 };
    var moved = el !== target;
    if (moved) {
      var first = !pos || ring.style.display === "none";
      target = el;
      ring.style.borderRadius = Math.max(6, radiusOf(el) + gap) + "px";
      if (first) pos = want;
      ring.classList.remove("in");
      void ring.offsetWidth;
      ring.classList.add("in");
    }
    // The ring jumps straight to the new item and follows scrolling exactly; only its colours move
    pos = want;
    ring.style.display = "block";
    ring.style.transform = "translate(" + pos.x + "px," + pos.y + "px)";
    ring.style.width = pos.w + "px";
    ring.style.height = pos.h + "px";
    raf = requestAnimationFrame(frame);
  }
  function wake() { if (!raf) raf = requestAnimationFrame(frame); }
  new MutationObserver(wake).observe(document.documentElement, { subtree: true, attributes: true, attributeFilter: ["class"] });
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", attach); else attach();

  window.CrystallRing = {
    style: function (s) {
      if (!s) return;
      if (Array.isArray(s.colors) && s.colors.length >= 3) colors = s.colors.slice(0, 3);
      if (typeof s.animated === "boolean") animated = s.animated;
      applyColors();
      wake();
    }
  };
})();
