// The browser's helper inside every web page: finds login fields, and carries out reader, translation and small-window requests.
// It runs in a world of its own: the page can neither see it nor talk to the browser through it.
(() => {
  "use strict";
  if (self !== top || globalThis.asheron || !/^https?:$/.test(location.protocol)) return;
  let tell = null, early = [];
  const say = (kind, more) => { const m = JSON.stringify({ kind, origin: location.origin, ...more }); tell ? tell(m) : early.push(m); };
  new QWebChannel(qt.webChannelTransport, c => { tell = m => c.objects.asheron.hear(m); early.forEach(tell); early = []; });
  const seen = e => e.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && e.getBoundingClientRect().width > 20;
  const sheet = css => { const s = new CSSStyleSheet(); s.replaceSync(css); return s; };
  const wear = s => document.adoptedStyleSheets = [...document.adoptedStyleSheets, s], shed = s => document.adoptedStyleSheets = document.adoptedStyleSheets.filter(x => x !== s);

  // ---- logins
  const inputs = root => [...root.querySelectorAll("input")].filter(e => !e.disabled && seen(e));
  const secret = e => e.localName === "input" && e.type === "password";
  const wordy = e => e.localName === "input" && /^(text|email|tel|)$/.test(e.type);
  const userish = e => wordy(e) && (/\b(username|email|webauthn)\b/.test(e.autocomplete) || e.type === "email" || /user|login|e-?mail|identifier|account/i.test(e.name + " " + e.id));
  const home = e => e.form || e.getRootNode();
  const nameFor = p => { const l = inputs(home(p)), before = l.slice(0, l.indexOf(p)).filter(wordy); return before.find(e => /\busername\b/.test(e.autocomplete)) || before.reverse().find(userish) || before[0] || null; };
  const fresh = p => { const l = inputs(home(p)).filter(secret); return p.autocomplete === "new-password" || p.autocomplete !== "current-password" && l.length > 1; };
  function login(e) {
    if (secret(e)) return { pass: e, user: nameFor(e) };
    if (!wordy(e)) return null;
    const p = inputs(home(e)).find(secret);
    if (p) return nameFor(p) === e ? { pass: p, user: e } : null;
    return /\busername\b/.test(e.autocomplete) || userish(e) && inputs(home(e)).filter(wordy).length === 1 && !/search|newsletter/i.test(e.name + (e.form?.action || "")) ? { pass: null, user: e } : null;
  }
  let at = null, known = "";
  function focused(e) {
    at = e && e.localName === "input" ? login(e) : null;
    if (!at) return say("leave");
    const r = e.getBoundingClientRect();
    say("field", { x: r.left, y: r.bottom, w: r.width, fresh: !!at.pass && fresh(at.pass) });
  }
  addEventListener("focusin", e => focused(e.composedPath()[0]), true);
  addEventListener("focusout", () => say("leave"), true);
  addEventListener("scroll", () => at && say("leave"), { capture: true, passive: true });
  addEventListener("input", e => { if (!e.isTrusted) return; const t = e.composedPath()[0]; if (at && (t === at.user || t === at.pass)) say("leave"); if (t.localName === "input" && userish(t)) known = t.value.trim(); }, true);

  let last = "", watching = 0;
  function sent() {
    const all = [...document.querySelectorAll("input[type=password]")].filter(p => p.value && seen(p));
    if (!all.length) { if (known) say("name", { user: known }); return; }
    const p = all.length > 1 ? all.find(fresh) && all.filter(p => p.autocomplete !== "current-password").pop() || all[0] : all[0];
    const user = nameFor(all[0])?.value.trim() || known, key = user + "\n" + p.value;
    if (key === last) return;
    last = key; say("sent", { user, pass: p.value });
    let n = 0; clearInterval(watching);
    watching = setInterval(() => { if (!inputs(document).some(secret)) { clearInterval(watching); say("gone"); } else if (++n > 15) clearInterval(watching); }, 700);
  }
  addEventListener("submit", sent, true);
  addEventListener("click", e => { const t = e.composedPath()[0]; if (e.isTrusted && t.closest?.("button,input[type=submit],input[type=button],[role=button],a")) sent(); }, true);
  addEventListener("keydown", e => { if (e.isTrusted && e.key === "Enter") sent(); }, true);
  const put = (e, v) => { e.focus(); e.value = v; for (const n of ["input", "change"]) e.dispatchEvent(new Event(n, { bubbles: true, composed: true })); };
  function fill(origin, user, pass, all) {
    if (location.origin !== origin || !at) return false;
    const { user: u, pass: p } = at;
    if (u?.isConnected && user && !all) { put(u, user); known = user; }
    if (p?.isConnected && pass) for (const e of all ? inputs(home(p)).filter(x => secret(x) && x.autocomplete !== "current-password") : [p]) put(e, pass);
    say("leave");
    return true;
  }

  // ---- reader
  const KEEP = new Set("p h1 h2 h3 h4 h5 h6 ul ol li blockquote pre code em strong b i u s sub sup br hr figure figcaption table thead tbody tr td th dl dt dd mark time kbd".split(" "));
  const link = (v, ok) => { try { const u = new URL(v, document.baseURI); return ok.test(u.protocol) ? u.href : ""; } catch { return ""; } };
  function copy(from, to) {       // only what a text needs: no scripts, no styles, no frames
    for (const n of from.childNodes) {
      if (n.nodeType === 3) { to.append(n.data); continue; }
      if (n.nodeType !== 1) continue;
      const t = n.localName; let e;
      if (KEEP.has(t)) { e = document.createElement(t); for (const a of ["colspan", "rowspan"]) if (n.hasAttribute(a)) e.setAttribute(a, n.getAttribute(a)); }
      else if (t === "a") { e = document.createElement("a"); const h = link(n.getAttribute("href") || "", /^(https?|mailto):$/); if (h) e.href = h; }
      else if (t === "img") { const s = link(n.getAttribute("src") || "", /^(https?|data):$/); if (s) { e = document.createElement("img"); e.src = s; e.alt = n.alt || ""; e.loading = "lazy"; to.append(e); } continue; }
      else if (/^(script|style|iframe|object|embed|form|input|button|select|textarea|noscript|svg|video|audio|canvas|link|meta|template)$/.test(t)) continue;
      else e = /^(span|picture|font|small|abbr|cite|q|time)$/.test(t) ? to : document.createElement("div");
      copy(n, e); if (e !== to) to.append(e);
    }
  }
  let reading = null;
  const noScroll = sheet("html{overflow:hidden!important}");
  function reader(look) {         // look: { css } to open, null to close
    if (reading) { reading.host.remove(); shed(noScroll); reading = null; }
    if (!look) return false;
    const found = new Readability(document.cloneNode(true), { serializer: e => e, charThreshold: 300 }).parse();
    if (!found || (found.textContent || "").trim().length < 300) return false;
    const host = document.createElement("div"), root = host.attachShadow({ mode: "closed" }), page = document.createElement("div"), text = document.createElement("article");
    root.adoptedStyleSheets = [sheet(look.css)];
    const h = document.createElement("h1"); h.textContent = found.title || document.title;
    const by = document.createElement("p"); by.className = "by";
    by.textContent = [found.byline, found.siteName || location.hostname, Math.max(1, Math.round(found.textContent.split(/\s+/).length / 230)) + " min read"].filter(Boolean).join(" · ");
    text.append(h, by); copy(found.content, text);
    page.className = "page"; page.tabIndex = -1; page.append(text); root.append(page);
    document.documentElement.append(host); wear(noScroll); page.focus();
    reading = { host, root: text };
    return true;
  }

  // ---- translation
  let texts = [];
  function read() {
    original();
    const root = reading ? reading.root : document.body, w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), list = [];
    let size = 0, more = false;
    for (let n; n = w.nextNode();) {
      const p = n.parentElement, t = n.data.trim();
      if (!/\p{L}{2}/u.test(t) || !p || p.closest("script,style,noscript,textarea,code,pre,[translate=no],.notranslate,[contenteditable=true]") || !p.checkVisibility()) continue;
      const r = p.getBoundingClientRect();
      list.push({ n, from: n.data, t, front: r.bottom > 0 && r.top < innerHeight });
    }
    list.sort((a, b) => b.front - a.front);   // what is on the screen first
    texts = list.filter(x => (size += x.t.length) < 80000 || !(more = true));
    return JSON.stringify({ texts: texts.map(x => x.t), more });
  }
  function write(list) { for (const { i, t } of list) { const x = texts[i]; if (x?.n.isConnected && t) x.n.data = x.from.match(/^\s*/)[0] + t + x.from.match(/\s*$/)[0]; } }
  function original() { for (const x of texts) if (x.n.isConnected) x.n.data = x.from; texts = []; }

  // ---- small window: the film alone fills the page. The top layer lifts it over everything without the page's help; the rest is hidden, as a page can have its own things in that layer.
  let film = null;
  const alone = sheet("body,body *{visibility:hidden!important}[asheron-film]{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;margin:0!important;padding:0!important;border:0!important;transform:none!important;object-fit:contain!important;background:#000!important;opacity:1!important;visibility:visible!important}html{overflow:hidden!important}");
  const area = e => { const r = e.getBoundingClientRect(); return r.width * r.height; };
  function mini(on) {
    if (film) { const f = film; film = null; f.e.removeAttribute("asheron-film"); try { f.e.hidePopover(); } catch { } f.popover === null ? f.e.removeAttribute("popover") : f.e.setAttribute("popover", f.popover); shed(alone); }
    if (!on) return null;
    const films = [...document.querySelectorAll("video")].filter(v => v.readyState > 0 && area(v) > 5000).sort((a, b) => a.paused - b.paused || area(b) - area(a));
    const e = films[0] || [...document.querySelectorAll("iframe")].filter(f => /youtube|vimeo|dailymotion|twitch|player|embed|video/i.test(f.src) && area(f) > 30000).sort((a, b) => area(b) - area(a))[0];
    if (!e) return null;
    const w = e.videoWidth || e.clientWidth, h = e.videoHeight || e.clientHeight;
    film = { e, popover: e.getAttribute("popover") };
    e.setAttribute("popover", "manual"); e.setAttribute("asheron-film", ""); wear(alone); e.showPopover();
    return JSON.stringify({ w, h, frame: e.localName === "iframe", paused: e.paused === true });
  }
  function control(what) { const v = film?.e; if (!v || v.localName !== "video") return null; if (what === "play") v.paused ? v.play() : v.pause(); else if (what === "pause") v.pause(); else if (what) v.currentTime += what; return JSON.stringify({ paused: v.paused, part: v.duration > 0 && isFinite(v.duration) ? v.currentTime / v.duration : 0 }); }

  // ---- pictures for the icon of a web app, largest first
  const icons = () => JSON.stringify([...document.querySelectorAll("link[rel~=icon],link[rel=apple-touch-icon],link[rel=apple-touch-icon-precomposed]")].map(l => ({ u: l.href, s: Math.max(parseInt(l.getAttribute("sizes")) || 0, /apple/.test(l.rel) ? 180 : 16) })).sort((a, b) => b.s - a.s).map(x => x.u).filter(u => u.startsWith("https:")).slice(0, 4).concat(document.querySelector("link[rel=manifest]")?.href || []));

  globalThis.asheron = { fill, reader, read, write, original, mini, control, icons };
  const start = () => {
    say("ready", { password: inputs(document).some(secret), lang: document.documentElement.lang || "", long: [...document.querySelectorAll("p")].slice(0, 400).reduce((n, p) => n + (p.textContent.trim().length > 80 ? p.textContent.length : 0), 0) > 1800 });
    const f = document.activeElement; if (f && f !== document.body && !at) focused(f);
  };
  setTimeout(start, 900);
})();
