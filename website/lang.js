// The language of the website: English in the pages, German and Arabic in lang/de.json and lang/ar.json, found by the English text.
(() => {
  const all = { en: 'English', de: 'Deutsch', ar: 'العربية' }, root = document.documentElement, asked = new URLSearchParams(location.search).get('lang');
  let lang = null, words = {};
  try { if (all[asked]) localStorage.setItem('lang', asked); lang = localStorage.getItem('lang'); } catch {}
  if (all[asked]) lang = asked;
  if (!all[lang]) lang = (navigator.languages || [navigator.language || 'en']).map(l => l.slice(0, 2)).find(l => all[l]) || 'en';
  root.lang = lang;
  if (lang === 'ar') root.dir = 'rtl';
  const key = s => s.replace(/\s+/g, ' ').trim();
  /** The text in this language, with {names} filled in. */
  const t = (text, more = {}) => key(words[key(text)] || text).replace(/\{(\w+)\}/g, (all, name) => name in more ? more[name] : all);
  const missing = new Set();
  const turn = place => {
    for (const e of place.querySelectorAll('title,h1,h2,h3,p,li,a,summary,small,span,button,figcaption,option,label,legend,th,td,b')) {
      if (e.closest('[data-as-is],code') || !e.innerHTML) continue;
      const have = words[key(e.innerHTML)];
      if (have) e.innerHTML = have;
      else if (!e.children.length && /[a-z]{3}/i.test(e.textContent)) missing.add(key(e.innerHTML));
    }
    for (const e of place.querySelectorAll('[placeholder],[aria-label]')) for (const a of ['placeholder', 'aria-label']) if (words[e.getAttribute(a)]) e.setAttribute(a, words[e.getAttribute(a)]);
  };
  // English is there at once. Another language is a file: the page shows itself when it has arrived, or after a second without it
  const show = () => root.style.removeProperty('visibility');
  if (lang !== 'en') { root.style.visibility = 'hidden'; setTimeout(show, 1200); }
  const file = lang === 'en' ? Promise.resolve({}) : fetch(`lang/${lang}.json`, { cache: 'no-cache' }).then(r => r.ok ? r.json() : {}).catch(() => ({}));
  const page = new Promise(done => document.readyState === 'loading' ? addEventListener('DOMContentLoaded', done) : done());
  const ready = Promise.all([file, page]).then(([data]) => {
    words = data;
    if (lang !== 'en') turn(document);
    for (const place of document.querySelectorAll('[data-lang]')) for (const l in all) {
      const b = document.createElement('button');
      b.type = 'button'; b.textContent = all[l]; b.lang = l;
      if (l === lang) b.setAttribute('aria-current', 'true');
      b.onclick = () => {
        try { localStorage.setItem('lang', l); } catch {}
        const to = new URL(location.href);
        to.searchParams.delete('lang');
        try { if (localStorage.getItem('lang') !== l) throw 0; } catch { to.searchParams.set('lang', l); }
        if (to.href === location.href || to.hash) { history.replaceState(null, '', to); location.reload(); } else location.href = to;
      };
      place.append(b);
    }
    show();
  });
  window.Lang = { lang, t, ready, turn, missing, number: n => n.toLocaleString(lang === 'ar' ? 'ar-u-nu-latn' : lang), date: d => new Date(d).toLocaleDateString(lang === 'ar' ? 'ar-u-nu-latn' : lang, { day: 'numeric', month: 'long', year: 'numeric' }) };
})();
