"use strict";
let from = 0, day = "", list;
function row(l) {
  const li = make("li", {}, make("time", { textContent: time(new Date(l.last * 1000)) }),
    make("a", { href: l.url }, make("b", { textContent: l.title || l.url }), make("span", { textContent: site(l.url) })),
    make("button", { textContent: "Remove", onclick: async () => { await send("forget", { item: l.url }); li.remove(); } }));
  return li;
}
async function load(fresh) {
  const q = $("q").value;
  if (fresh) { from = 0; }
  const links = await get(`history?q=${encodeURIComponent(q)}&from=${from}`);
  if (q !== $("q").value) return;
  if (fresh) { $("list").replaceChildren(); day = ""; }
  for (const l of links.filter(l => isWeb(l.url))) {
    const d = new Date(l.last * 1000).toLocaleDateString("en-US", { weekday: "long", month: "long", day: "numeric", year: "numeric" });
    if (d !== day) { day = d; list = make("ul", { className: "rows" }); $("list").append(make("h2", { textContent: d }), list); }
    list.append(row(l));
  }
  from += links.length;
  $("more").hidden = links.length < 200;
  if (!from) $("list").replaceChildren(make("p", { className: "dim", textContent: q ? "Nothing found." : "Pages you visit will be listed here." }));
}
$("q").addEventListener("input", () => load(true));
$("more").addEventListener("click", () => load(false));
$("clear").addEventListener("click", () => location.href = "asheron://settings/#clear");
load(true);
