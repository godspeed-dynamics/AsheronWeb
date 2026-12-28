"use strict";
const PERMISSIONS = ["", "Microphone", "Camera", "Camera and microphone", "Screen", "Screen and sound", "Pointer lock", "Notifications", "Location", "Clipboard", "Installed fonts"];
let said;
function say(text) { said?.remove(); said = make("div", { id: "said", textContent: text }); said.setAttribute("role", "status"); document.body.append(said); const s = said; setTimeout(() => s.remove(), 3500); }
const line = (title, about, ...controls) => make("div", { className: "set" }, make("div", {}, title, about ? make("small", { textContent: about }) : null), make("div", { className: "do" }, ...controls));
const button = (text, onclick, main) => make("button", { textContent: text, onclick, className: main ? "main" : "" });
const set = async (item, value) => { const ok = await send("set", { item, value }) !== null; if (!ok) say("That value cannot be used"); if (!ok || item === "search") draw(); };
const toggle = (s, key, title, about) => { const box = make("input", { type: "checkbox", className: "switch", checked: s.values[key], onchange: () => set(key, box.checked) }); box.setAttribute("aria-label", title); return line(title, about, box); };

async function draw() {
  const s = await get("settings"), v = s.values, main = make("main", { id: "main" }, make("h1", { textContent: "Settings" }));
  const part = (title, ...lines) => main.append(make("h2", { textContent: title }), ...lines.filter(Boolean));

  const engine = make("select", { ariaLabel: "Search engine", onchange: () => set("search", engine.value) }, ...s.engines.map(e => make("option", { value: e.address, textContent: e.name })));
  if (!s.engines.some(e => e.address === v.search)) engine.append(make("option", { value: v.search, textContent: site(v.search) }));
  engine.value = v.search;
  const home = make("input", { type: "text", value: v.home, ariaLabel: "Start page", onchange: () => set("home", home.value.trim() || "asheron://home") });
  part("General",
    s.isDefault ? line("AsheronWeb is your default browser", "Links from other programs open here.") : line("Default browser", "Open links from other programs in AsheronWeb.",
      button("Make default", async () => { say(await send("default") ? "AsheronWeb is now your default browser" : "The default browser could not be changed"); draw(); }, true)),
    line("Search engine", v.search === s.ownSearch ? "Asheron asks DuckDuckGo, Mojeek and Bing and shows what they find on a page of its own." : null, engine),
    ...(v.search === s.ownSearch ? [line("Search parts", s.searchVersion ? `SearXNG of ${s.searchVersion}. Update it when results stop coming.` : "Not set up yet.", button(s.searchVersion ? "Update" : "Set up", async e => {
      e.target.disabled = true; e.target.textContent = "Working"; say(await send("searchupdate") ? "Search is up to date" : "The update did not work. The old version stays."); draw(); }))] : []),
    line("Page for new tabs", "asheron://home is the start page with the clock.", home),
    toggle(s, "restore", "Continue where you left off", "Open the tabs of last time at start."),
    toggle(s, "homeButton", "Home button", null),
    toggle(s, "bookmarkBar", "Bookmarks bar", null),
    toggle(s, "suggestions", "Search suggestions", "Sends what you type in the address bar to the search engine while you type. Works with Brave, Google and DuckDuckGo."),
    toggle(s, "forceDark", "Dark mode for every site", "Also darkens sites that have no dark look of their own. Some pages may look wrong."));

  part("Privacy", toggle(s, "shield", "Block ads and trackers", s.shieldReady ? "Uses EasyList and EasyPrivacy, renewed every 4 days." : "The filter lists have not been loaded yet."),
    ...s.unshielded.map(h => line(h, "Ads are allowed here", button("Block again", async () => { await send("shield", { item: h }); draw(); }))),
    v.shield ? toggle(s, "youtube", "Take the ads out of YouTube", "YouTube changes often, so an ad may come back now and then. Works after a page is loaded again.") : null,
    toggle(s, "popups", "Block pop-ups", "Stops tabs and windows you did not click for, and known pop-up ads. You can allow them for a site when one is blocked."),
    ...s.popupSites.map(h => line(h, "Pop-ups are allowed here", button("Block again", async () => { await send("popup", { item: h }); draw(); }))),
    ...s.permissions.map(p => line(p.origin, `${PERMISSIONS[p.type] || "Permission"}: ${p.allowed ? "allowed" : "blocked"}`, button("Reset", async () => { await send("permission", { item: p.origin, type: p.type }); draw(); }))));
  const span = make("select", { ariaLabel: "How much history" }, ...[["Last hour", 3600], ["Last day", 86400], ["Last week", 604800], ["All history", 0]].map(([t, n]) => make("option", { value: n, textContent: t })));
  const clear = line("Clear history", null, span, button("Clear", async () => { await send("clear", { history: true, seconds: +span.value }); say("History cleared"); }));
  clear.id = "clear";
  main.append(clear,
    line("Clear cookies", "You will be signed out of every site.", button("Clear", async () => { await send("clear", { cookies: true }); say("Cookies cleared"); })),
    line("Clear cached files", null, button("Clear", async () => { await send("clear", { cache: true }); say("Cached files cleared"); })));

  part("Passwords", toggle(s, "passwords", "Save and fill in passwords", "They are kept in the keyring of this PC, which encrypts them. A site gets one only after you choose it."),
    line("Saved passwords", null, make("a", { href: "asheron://passwords", textContent: "Show the list" })),
    line("Bring in passwords", "From the CSV file that Chrome, Edge, Brave or Firefox can export.", button("Choose a file", () => send("choose", { item: "passwords" }))),
    ...s.neverSave.map(o => line(site(o), "Passwords are never saved here", button("Ask again", async () => { await send("savepasswords", { item: o }); draw(); }))));

  part("Downloads and bookmarks", line("Download folder", s.downloads, button("Change", () => send("choose", { item: "downloads" }))),
    ...s.import.map(i => line(`Bookmarks from ${i.name}`, "Copies them once. Folders are not kept.", button("Import", async () => {
      const n = await send("import", { item: i.file });
      say(n === null || n < 0 ? "The bookmarks could not be read" : n === 1 ? "1 bookmark added" : `${n} bookmarks added`);
    }))));

  const model = make("select", { ariaLabel: "Model", onchange: () => set("claudeModel", model.value) }, ...[["opus", "Opus"], ["sonnet", "Sonnet"], ["haiku", "Haiku"]].map(([value, textContent]) => make("option", { value, textContent })));
  model.value = v.claudeModel;
  part("Ask AI", toggle(s, "claude", "AI panel", "A panel that answers questions about pages and can use sites for you. It asks before it uses a site. Runs on Claude Code with your own sign-in and counts towards your plan. AsheronWeb is not made by Anthropic."),
    line("Model", "Opus is the most capable, Haiku the quickest and lightest on your plan.", model),
    toggle(s, "claudeKeep", "Keep chats", "Saves what you and Claude said on this PC, so you can go on later. Never in private windows."),
    s.chats ? line("Saved chats", s.chats === 1 ? "1 chat" : `${s.chats} chats`, button("Delete all", async () => { await send("forgetchats"); say("Chats deleted"); draw(); })) : null);

  const to = make("select", { ariaLabel: "Translate to", onchange: () => set("translateTo", to.value) }, ...s.languages.map(l => make("option", { value: l, textContent: l })));
  to.value = v.translateTo;
  main.append(line("Translate pages to", "The text of the page goes to Claude, and this counts towards your plan.", to));

  part("Web apps", ...(s.apps.length ? s.apps.map(a => line(a.name, site(a.url), button("Remove", async () => { await send("appremove", { item: a.id }); draw(); })))
    : [line("No web apps yet", "Open a site and choose Add to Start menu as app in the menu.")]));

  const day = t => new Date(t * 1000).toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric" }) + ", " + time(new Date(t * 1000));
  part("Backup", toggle(s, "backup", "Back up every day", "Bookmarks, settings and open tabs. Not passwords, history or chats. The newest ten are kept."),
    line("Backup folder", s.backupFolder, button("Change", () => send("choose", { item: "backups" })), button("Back up now", async () => { say(await send("backup") ? "Backup made" : "The backup could not be written"); draw(); })),
    ...s.backups.slice(0, 5).map(b => line(day(b.when), `${b.bookmarks} bookmarks, ${b.tabs} tabs`, button("Restore", () => send("restore", { item: b.file })))),
    line("Restore from a file", "Adds the bookmarks, sets the settings and opens the tabs. Nothing of yours is removed.", button("Choose a file", () => send("choose", { item: "restore" }))));

  part("System", toggle(s, "sleepTabs", "Let unused tabs sleep", "Frees the memory of tabs you have not looked at for 20 minutes. They load again when you open them."),
    s.portable ? toggle(s, "updates", "Tell me about new versions", "Asks GitHub once a day which version is the newest. Nothing about you is sent.") : null,
    line(`AsheronWeb ${s.version}`, s.engine, ...(s.update ? [make("a", { href: "https://github.com/godspeed-dynamics/AsheronWeb/releases/latest", textContent: `Get ${s.update}` })] : [])));
  const y = scrollY;
  $("main").replaceWith(main);
  scrollTo(0, y);
}
draw().then(() => { if (location.hash === "#clear") $("clear").scrollIntoView({ block: "center" }); });
addEventListener("focus", draw);
