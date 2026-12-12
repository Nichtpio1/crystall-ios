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
    // A small bounce when it lands on something new (on the outer box, so the turning goes on)
    "#crRing.pop { animation: crPop .3s cubic-bezier(.3, 1.6, .5, 1); }",
    "#crRing.spin.pop { animation: crGlow 2.8s ease-in-out infinite, crPop .3s cubic-bezier(.3, 1.6, .5, 1); }",
    "@keyframes crPop { from { scale: 1.07; } to { scale: 1; } }",
    "@media (prefers-reduced-motion: reduce) { #crRing.spin i, #crRing.spin, #crRing.pop { animation: none; } }",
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
      ring.classList.remove("pop");
      void ring.offsetWidth;
      ring.classList.add("pop");
      if (first) pos = want;
    }
    // Glide to the new item; follow scrolling right away
    var reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!pos || reduce) pos = want;
    else {
      var k = 0.32;
      pos = { x: pos.x + (want.x - pos.x) * k, y: pos.y + (want.y - pos.y) * k, w: pos.w + (want.w - pos.w) * k, h: pos.h + (want.h - pos.h) * k };
      if (Math.abs(pos.x - want.x) + Math.abs(pos.y - want.y) + Math.abs(pos.w - want.w) + Math.abs(pos.h - want.h) < 1) pos = want;
    }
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
