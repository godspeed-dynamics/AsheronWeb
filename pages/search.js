"use strict";
const asked = new URLSearchParams(location.search), q = (asked.get("q") || "").trim();
const KINDS = { general: "Web", images: "Images", videos: "Videos", news: "News" };
const kind = KINDS[asked.get("kind")] ? asked.get("kind") : "general", pictures = kind === "images";
const and = l => l.length < 2 ? l.join("") : l.slice(0, -1).join(", ") + " and " + l[l.length - 1];
const box = document.querySelector("#search input"), seen = new Set();
let page = 0, list;

document.title = q ? `${q} - Asheron search` : "Asheron search";
box.value = q;
if (!q) box.focus();
if (q) for (const [k, name] of Object.entries(KINDS)) {
  const a = make("a", { href: `/?q=${encodeURIComponent(q)}${k === "general" ? "" : "&kind=" + k}`, textContent: name });
  if (k === kind) a.setAttribute("aria-current", "page");
  $("kinds").append(a);
}

function picture(r) {
  if (!r.picture) return null;
  const i = make("img", { loading: "lazy", alt: "" });
  i.onerror = () => i.remove();
  i.src = "/api/picture?u=" + encodeURIComponent(r.picture);
  return i;
}
function row(r) {
  const u = new URL(r.url), path = decodeURI(u.pathname).replace(/\/$/, "").split("/").filter(Boolean).join(" › ");
  const details = [r.length, r.date, r.about].filter(Boolean).join(" · ");
  if (pictures) return make("a", { href: r.url, className: "pic", title: r.title }, picture(r), make("b", { textContent: r.title }), make("span", { textContent: [site(r.url), r.size].filter(Boolean).join(" · ") }));
  return make("article", {}, make("div", {},
    make("a", { href: r.url }, make("span", {}, make("em", { textContent: site(r.url) }), path ? " › " + path : ""), make("h3", { textContent: r.title })),
    r.text ? make("p", { textContent: r.text }) : null, details ? make("small", { textContent: details }) : null), picture(r));
}
function elsewhere() {
  const e = encodeURIComponent(q), at = { general: ["https://search.brave.com/search?q=", "https://www.google.com/search?q="], images: ["https://search.brave.com/images?q=", "https://www.google.com/search?udm=2&q="],
    videos: ["https://search.brave.com/videos?q=", "https://www.google.com/search?udm=7&q="], news: ["https://search.brave.com/news?q=", "https://www.google.com/search?tbm=nws&q="] }[kind];
  return make("p", {}, "Search for this on ", make("a", { href: at[0] + e, textContent: "Brave" }), " or ", make("a", { href: at[1] + e, textContent: "Google" }));
}
function trouble(title, text, ...buttons) { $("found").append(make("section", { className: "none" }, make("h2", { textContent: title }), make("p", { textContent: text }), ...buttons)); }

async function load() {
  const next = page + 1;
  $("more").disabled = true;
  if (next === 1) $("found").replaceChildren(make("div", { className: "signal", role: "status", ariaLabel: "Searching" }, ...Array.from({ length: 24 }, () => make("i"))));
  let a;
  try { a = await get(`search?q=${encodeURIComponent(q)}&kind=${kind}&page=${next}`); } catch { a = { error: "stopped" }; }
  if (next === 1) $("found").replaceChildren();
  $("more").disabled = false;
  const fresh = (a.results || []).filter(r => !seen.has(r.url) && isWeb(r.url));
  if (fresh.length) {
    page = next;
    if (!list) $("found").append(list = make("div", { className: pictures ? "pics" : "results" }));
    for (const r of fresh) { seen.add(r.url); try { list.append(row(r)); } catch { } }
  } else if (next === 1) {
    if (a.error === "missing") trouble("Search is not set up yet", "The search part of AsheronWeb has to be fetched once. This takes about a minute.", make("button", { className: "main", textContent: "Set it up", onclick: async e => { e.target.disabled = true; e.target.textContent = "Setting up"; if (await send("searchupdate")) location.reload(); else { e.target.disabled = false; e.target.textContent = "Try again"; } } }));
    else if (a.error || (a.failed || []).length === (a.asked || []).length) trouble("No search engine answered", "Check your connection, or try again in a few minutes.", make("button", { textContent: "Try again", onclick: load }));
    else trouble("Nothing found", "Try other or fewer words.");
  }
  $("more").hidden = !fresh.length || page > 9;
  const good = (a.asked || []).filter(n => !(a.failed || []).includes(n));
  if (next === 1 || fresh.length) $("foot").replaceChildren(...[good.length ? make("p", { textContent: `Results from ${and(good)}.${a.failed.length ? ` ${and(a.failed)} did not answer.` : ""}` }) : null, elsewhere()].filter(Boolean));
  else if (page) $("foot").prepend(make("p", { textContent: "No more results." }));
}
$("more").addEventListener("click", load);
if (q) load();
