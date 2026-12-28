"use strict";
async function load() {
  const all = await get("bookmarks"), words = $("q").value.toLowerCase().split(/\s+/).filter(Boolean);
  const rows = all.filter(l => isWeb(l.url) && words.every(w => (l.title + " " + l.url).toLowerCase().includes(w))).map(l => {
    const li = make("li", {}, make("a", { href: l.url }, make("b", { textContent: l.title }), make("span", { textContent: site(l.url) })),
      make("button", { textContent: "Remove", onclick: async () => { await send("unbookmark", { item: l.url }); li.remove(); } }));
    return li;
  });
  $("list").replaceChildren(rows.length ? make("ul", { className: "rows" }, ...rows)
    : make("p", { className: "dim", textContent: all.length ? "Nothing found." : "Press Ctrl+D on a page to keep it here. Settings can bring in bookmarks from Chrome." }));
}
$("q").addEventListener("input", load);
load();
