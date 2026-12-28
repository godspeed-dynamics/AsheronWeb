// What Claude's tools do inside a page. Runs in a world of its own: the page cannot see or change it.
(function (op, a) {
  "use strict";
  const S = globalThis.asheronHands ||= { next: 1, refs: new Map(), ids: new WeakMap() };
  const squash = s => String(s || "").replace(/[\s\u200b\u00ad]+/g, " ").trim();
  const cut = (s, n) => s.length > n ? s.slice(0, n - 1) + "…" : s;
  const tag = e => e.localName;
  const refOf = e => { let n = S.ids.get(e); if (!n) { n = S.next++; S.ids.set(e, n); S.refs.set(n, new WeakRef(e)); } return n; };
  const shown = e => e.checkVisibility ? e.checkVisibility({ opacityProperty: true, visibilityProperty: true }) : true;
  const ROLES = new Set(["button", "link", "checkbox", "radio", "switch", "tab", "menuitem", "menuitemcheckbox", "menuitemradio", "option", "combobox", "textbox", "searchbox", "slider", "spinbutton", "treeitem"]);
  const editable = e => e.isContentEditable && !(e.parentElement && e.parentElement.isContentEditable);
  const usable = e => {
    const t = tag(e);
    return t === "a" && e.hasAttribute("href") || t === "button" || t === "select" || t === "textarea" || t === "summary" || t === "input" && e.type !== "hidden"
      || ROLES.has(e.getAttribute("role")) || editable(e) || e.hasAttribute("onclick");
  };
  // Fields whose contents Claude neither reads nor writes.
  const secret = e => tag(e) === "input" && (e.type === "password" || /\b(cc-|one-time-code|current-password|new-password)/.test(e.autocomplete || "")
    || /passw|passcode|\bcvv\b|\bcvc\b|card.?(number|num|no\b)|cardnumber|\botp\b|\bpin\b|security.?code|\biban\b|\bssn\b/i.test([e.name, e.id, e.placeholder, e.getAttribute("aria-label")].join(" ")));
  const byIds = (e, ids) => squash(ids.split(/\s+/).map(i => e.getRootNode().getElementById?.(i)?.textContent || "").join(" "));
  const field = e => /^(input|textarea|select)$/.test(tag(e)) && !/^(button|submit|reset|image)$/.test(e.type) || editable(e);
  function name(e) {
    const own = e.getAttribute("aria-labelledby") && byIds(e, e.getAttribute("aria-labelledby")) || squash(e.getAttribute("aria-label"));
    if (own) return own;
    if (field(e)) return squash(e.labels && [...e.labels].map(l => l.innerText).join(" ")) || squash(e.getAttribute("placeholder") || e.title || e.name);
    if (tag(e) === "input") return squash(e.value || e.alt || e.title || (e.type === "submit" ? "Submit" : ""));
    return squash(e.innerText) || squash(e.title) || squash(e.querySelector("img[alt],svg title,[aria-label],[title]") && (q => q.alt || q.getAttribute("aria-label") || q.getAttribute("title") || q.textContent)(e.querySelector("img[alt],svg title,[aria-label],[title]")));
  }
  function kind(e) {
    const t = tag(e), r = e.getAttribute("role");
    if (t === "a") return "link"; if (t === "select") return "list"; if (t === "textarea" || editable(e)) return "text field";
    if (t === "input") return { checkbox: "checkbox", radio: "radio", submit: "button", button: "button", reset: "button", image: "button", range: "slider", file: "file field" }[e.type] || "text field";
    return r && ROLES.has(r) ? r : "button";
  }
  function about(e) {
    let s = "[" + refOf(e) + " " + kind(e);
    if (field(e)) {
      const n = cut(name(e), 120); if (n) s += " “" + n + "”";
      if (secret(e)) s += " (private, only the person can fill this in)";
      else if (e.type === "checkbox" || e.type === "radio") s += e.checked ? " checked" : " not checked";
      else if (tag(e) === "select") s += " chosen: “" + squash(e.selectedOptions[0]?.text) + "” options: " + cut([...e.options].map(o => squash(o.text)).join(" / "), 700);
      else { const v = cut(squash(editable(e) ? e.innerText : e.value), 300); if (v) s += " contains “" + v + "”"; }
    }
    if (e.getAttribute("aria-expanded")) s += e.getAttribute("aria-expanded") === "true" ? " open" : " closed";
    if (e.getAttribute("aria-selected") === "true" || e.getAttribute("aria-checked") === "true") s += " selected";
    if (e.disabled || e.getAttribute("aria-disabled") === "true") s += " disabled";
    return s + "]";
  }
  const SKIP = new Set(["script", "style", "noscript", "template", "svg", "canvas", "object", "embed", "head", "meta", "link", "datalist"]);
  const INLINE = new Set(["a", "abbr", "b", "bdi", "bdo", "cite", "code", "data", "em", "font", "i", "kbd", "label", "mark", "q", "s", "samp", "small", "span", "strong", "sub", "sup", "time", "u", "var", "wbr", "button", "input", "select", "textarea", "img"]);

  function read() {
    const out = []; let count = 0, frames = 0;
    const line = () => { if (out.length && out[out.length - 1] !== "\n") out.push("\n"); };
    const put = s => { if (s) out.push(s); };
    function walk(n) {
      if (++count > 60000) return;
      if (n.nodeType === 3) { const s = n.data.replace(/[\s\u200b\u00ad]+/g, " "); if (s !== " " || (out.length && !/\s$/.test(out[out.length - 1]))) put(s); return; }
      if (n.nodeType !== 1) return;
      const t = tag(n);
      if (SKIP.has(t)) return;
      if (t === "br") { line(); return; }
      if (t === "slot") { const l = n.assignedNodes(); (l.length ? l : [...n.childNodes]).forEach(walk); return; }
      const contents = getComputedStyle(n).display === "contents";
      if (!contents && !shown(n)) return;
      if (t === "iframe" || t === "frame") {
        let d = null; try { d = n.contentDocument; } catch (e) { /* another site */ }
        if (d && d.body) { line(); walk(d.body); line(); } else if (n.offsetWidth > 80 && n.offsetHeight > 40) { frames++; line(); put("(a frame of another site" + (n.title ? ": " + cut(squash(n.title), 80) : "") + ", which cannot be read or used)"); line(); }
        return;
      }
      if (t === "img") { const s = squash(n.alt); if (s) put(" (image: " + cut(s, 160) + ") "); return; }
      const block = !contents && !INLINE.has(t) && !/^inline/.test(getComputedStyle(n).display);
      if (t === "td" || t === "th") put(" | "); else if (block) line();
      if (/^h[1-6]$/.test(t)) put("#".repeat(+t[1]) + " "); else if (t === "li") put("- ");
      if (usable(n)) {
        put(about(n) + " ");
        if (field(n)) { put(" "); return; }
        const inner = n.querySelector("a[href],button,input,select,textarea,[role=button]");
        if (!inner) { put(cut(name(n), 300) + " "); if (block) line(); return; }
      }
      for (const c of (n.shadowRoot || n).childNodes) walk(c);
      if (block && t !== "td" && t !== "th") line();
    }
    if (document.body) walk(document.body);
    const text = out.join("").replace(/[ \t]+/g, " ").replace(/ ?\n ?/g, "\n").replace(/\n{2,}/g, "\n").trim();
    const from = Math.max(0, a.offset | 0), part = text.slice(from, from + a.size);
    return { text: part, from, end: from + part.length, total: text.length };
  }

  function find(ref) { const e = S.refs.get(ref)?.deref(); if (!e || !e.isConnected) return null; return e; }
  const buttonOf = e => { const f = e.form || e.closest?.("form"); return f && [...f.elements].find(b => b.type === "submit" || b.type === "image") || null; };
  function describe(e) {
    const link = e.closest("a[href]"), f = e.form || e.closest("form"), sends = /^(submit|image)$/.test(e.type) && f;
    const to = link ? link.href : sends || a.submit && f ? (b => b && b.hasAttribute("formaction") ? b.formAction : new URL(f.getAttribute("action") || "", document.baseURI).href)(sends ? e : buttonOf(e)) : "";
    return { url: location.href, host: location.host, label: cut(name(e), 160), kind: kind(e), to: String(to || ""), field: field(e), secret: secret(e), disabled: e.disabled === true,
      money: !!(f && [...f.elements].some(x => /\bcc-/.test(x.autocomplete || ""))), blank: !!(link && link.target && !/^_(self|top|parent)$/.test(link.target)),
      send: buttonOf(e) ? cut(name(buttonOf(e)), 160) : "", form: !!f, long: tag(e) === "textarea" || editable(e) };
  }
  const flash = e => { if (!a.calm) e.animate([{ outline: "3px solid " + a.colour, outlineOffset: "2px" }, { outline: "3px solid transparent", outlineOffset: "6px" }], 700); };
  const fire = (e, type, Kind, more) => e.dispatchEvent(new Kind(type, { bubbles: true, cancelable: true, composed: true, view: window, ...more }));

  if (op === "read") return JSON.stringify(read());
  if (op === "scroll") {
    let s = document.scrollingElement;
    if (!s || s.scrollHeight <= s.clientHeight + 4) s = [...document.querySelectorAll("body *")].filter(e => e.scrollHeight > e.clientHeight + 40 && e.clientHeight > 200 && /auto|scroll/.test(getComputedStyle(e).overflowY)).sort((x, y) => y.clientHeight * y.clientWidth - x.clientHeight * x.clientWidth)[0] || s;
    const step = s.clientHeight * 0.85, to = { up: s.scrollTop - step, down: s.scrollTop + step, top: 0, bottom: s.scrollHeight }[a.to];
    s.scrollTo({ top: to, behavior: "instant" });
    return JSON.stringify({ at: Math.round(100 * Math.min(1, (s.scrollTop + s.clientHeight) / s.scrollHeight)) });
  }
  const e = find(a.ref);
  if (!e) return JSON.stringify({ error: "Nothing on the page has this number any more. Read the page again." });
  if (op === "describe") return JSON.stringify(describe(e));

  // From here on something happens: only to what was looked at a moment ago, on the same site.
  if (location.host !== a.host) return JSON.stringify({ error: "The tab has gone to another site. Read the page again." });
  const now = describe(e);
  if (now.label !== a.label || now.to !== a.target) return JSON.stringify({ error: "This element has changed. Read the page again." });
  if (now.disabled) return JSON.stringify({ error: "This element is switched off right now." });
  e.scrollIntoView({ block: "center", inline: "nearest", behavior: "instant" });
  flash(e);
  if (op === "click") {
    if (now.kind === "file field") return JSON.stringify({ error: "Only the person can choose files." });
    const r = e.getBoundingClientRect(), at = { clientX: r.x + r.width / 2, clientY: r.y + r.height / 2, button: 0 };
    fire(e, "pointerover", PointerEvent, at); fire(e, "mouseover", MouseEvent, at);
    fire(e, "pointerdown", PointerEvent, { ...at, buttons: 1, isPrimary: true }); fire(e, "mousedown", MouseEvent, { ...at, buttons: 1 });
    if (e.focus) e.focus({ preventScroll: true });
    fire(e, "pointerup", PointerEvent, { ...at, isPrimary: true }); fire(e, "mouseup", MouseEvent, at);
    e.click ? e.click() : fire(e, "click", MouseEvent, at);
    return "{}";
  }
  if (op === "type") {
    if (now.secret) return JSON.stringify({ error: "Only the person can fill in this field. Ask them to do it." });
    if (now.kind !== "text field" && now.kind !== "slider" && !editable(e)) return JSON.stringify({ error: "This is not a text field." });
    if (e.readOnly) return JSON.stringify({ error: "This field cannot be changed." });
    e.focus({ preventScroll: true });
    if (editable(e)) {
      getSelection().selectAllChildren(e);
      if (!document.execCommand("insertText", false, a.text)) { e.textContent = a.text; fire(e, "input", InputEvent, { inputType: "insertText", data: a.text }); }
    } else {
      const proto = tag(e) === "textarea" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      Object.getOwnPropertyDescriptor(proto, "value").set.call(e, a.text);
      fire(e, "input", InputEvent, { inputType: "insertText", data: a.text }); fire(e, "change", Event);
      if (e.value !== a.text && e.type !== "range") return JSON.stringify({ error: "The field did not accept this. It now contains “" + e.value + "”." });
    }
    if (a.submit) {
      const key = { key: "Enter", code: "Enter", keyCode: 13, which: 13 };
      const go = fire(e, "keydown", KeyboardEvent, key); fire(e, "keypress", KeyboardEvent, key); fire(e, "keyup", KeyboardEvent, key);
      if (go && e.form && tag(e) !== "textarea") e.form.requestSubmit(buttonOf(e)?.type === "submit" ? buttonOf(e) : undefined);
    }
    return "{}";
  }
  if (op === "choose") {
    if (tag(e) !== "select") return JSON.stringify({ error: "This is not a selection list. Click it to open it instead." });
    const want = squash(a.option).toLowerCase(), all = [...e.options];
    const o = all.find(x => squash(x.text).toLowerCase() === want) || all.find(x => x.value.toLowerCase() === want) || all.find(x => squash(x.text).toLowerCase().includes(want));
    if (!o || o.disabled) return JSON.stringify({ error: "There is no such option. The options are: " + cut(all.map(x => squash(x.text)).join(" / "), 1500) });
    o.selected = true; fire(e, "input", Event); fire(e, "change", Event);
    return JSON.stringify({ chosen: squash(o.text) });
  }
  return JSON.stringify({ error: "Unknown action" });
})
