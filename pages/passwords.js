"use strict";
let all;
function draw() {
  const words = $("q").value.toLowerCase().split(/\s+/).filter(Boolean);
  const rows = all.list.filter(l => words.every(w => (l.origin + " " + l.user).toLowerCase().includes(w))).map(l => {
    const which = { origin: l.origin, user: l.user }, word = make("code");
    const show = make("button", { textContent: "Show", onclick: async () => { const open = word.textContent; word.textContent = open ? "" : await send("passwordshow", which); show.textContent = open ? "Show" : "Hide"; } });
    const copy = make("button", { textContent: "Copy", onclick: async () => { await send("passwordcopy", which); copy.textContent = "Copied"; setTimeout(() => copy.textContent = "Copy", 1500); } });
    let sure = false;
    const gone = make("button", { textContent: "Delete", onclick: async () => { if (!sure) { sure = true; gone.textContent = "Really delete"; setTimeout(() => { sure = false; gone.textContent = "Delete"; }, 3000); return; } await send("passwordforget", which); load(); } });
    return make("li", {}, make("a", { href: l.origin }, make("b", { textContent: site(l.origin) }), make("span", { textContent: l.user || "No user name" }), word), show, copy, gone);
  });
  $("list").replaceChildren(rows.length ? make("ul", { className: "rows always" }, ...rows) : make("p", { className: "dim", textContent: !all.keyring ? "The keyring of this PC does not answer, so passwords cannot be shown or saved."
    : all.list.length ? "Nothing found." : "No passwords yet. AsheronWeb asks to save one when you sign in somewhere. Settings can bring them in from Chrome." }));
}
async function load() { all = await get("passwords"); draw(); }
$("q").addEventListener("input", draw);
load();
