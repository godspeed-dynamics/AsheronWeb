# AsheronWeb

A web browser for AsheronOS. Qt WebEngine (Chromium) draws the pages; everything around them is written here, in C++ and QML.
The colours, font and calm mode come from the live AsheronOS theme and follow it while it changes.

## Install

    ./packaging/install.sh

Needs `qt6-webengine`, `cmake`, `ninja` and `rust`. Security fixes for web pages come with the `qt6-webengine` package, so keep
the system up to date. Settings > System shows up to which Chromium version they go.

## Keys

The same as in Chrome. Less known: `Ctrl+M` mutes a tab, `Alt+Enter` in the address bar opens a new tab, `?words` forces a search.

## Claude

`Ctrl+Shift+A` opens the Claude panel. Also: "Ask Claude" in the address bar's list, and in the menu on selected text.
It runs the installed Claude Code (`claude`), unchanged and with your own sign-in, so it counts towards your plan. Settings > Claude turns it off.

- Claude only has the tools in `claude/tools.json`: no files, no commands. Its Claude Code settings, plugins and memory are not loaded.
- The browser, not Claude, enforces the rules (`qml/Hands.qml`): it asks before a site is used, and again before buttons such as Buy, Send
  and Delete. It recognises those by their words, in English and some Dutch. "Allow all sites" never covers your own network.
- Password, code and card fields are neither read nor filled in. Pages of the browser itself and local files are out of reach.
- Chats are saved on this PC (what was said, not the pages Claude read), never from private windows. Settings > Claude turns that off or
  deletes them. A chat that is opened again goes to Claude as text; permissions for sites are asked anew.

## Search

`asheron://search` is the default search engine: one page for the web, images, videos and news. `search/worker.py` uses the engines of
[SearXNG](https://github.com/searxng/searxng) (AGPL-3.0) as a library, so nothing listens on a port. `search/get.sh` puts it in
`~/.local/share/asheronweb-search`; `search/get.sh --latest`, or Settings > Search parts > Update, renews it when results stop coming.

- DuckDuckGo leads and Mojeek adds to it. Bing serves images, videos and news, and the web only when DuckDuckGo is silent, because it
  often gives programs junk. Google, Brave, Qwant and Startpage refuse programs; the page links to Brave and Google instead.
- The engines see the search and this PC's internet address, but no cookies. Searches are not saved in the history.

## Where things are

| Path | Holds |
| --- | --- |
| `qml/Main.qml`, `qml/BrowserWindow.qml` | Windows, tabs, keys, menus, session |
| `qml/WebTab.qml` | One page, with its error, certificate and crash screens |
| `qml/Omnibox.qml` | Address bar |
| `src/claude.cpp`, `claude/` | Talks to Claude Code; instructions, tools, and the script that works inside pages |
| `qml/ClaudePanel.qml`, `qml/Hands.qml` | The panel, and what carries out Claude's actions |
| `src/finder.cpp`, `search/`, `pages/search.*` | The search page and what is behind it |
| `src/theme.cpp` | Reads `~/.config/quickshell/win10/Theme.qml`, `AsheronOS/prefs.json` and the pack's font |
| `src/pages.cpp`, `pages/` | The `asheron://` pages. Only they can use `/api/`; web pages cannot open or load them |
| `src/shield.cpp`, `shield/` | Ad blocking: EasyList and EasyPrivacy in Brave's Rust engine |
| `src/store.cpp` | History, bookmarks and session, in `~/.local/share/asheronweb/asheronweb.db` |
| `legacy-webkit/` | The first version (Rust, WebKitGTK), from when this was called Carrier; not used |

Tests: `build/test_core`, and `cargo test` in `shield/`. `asheronweb --profile FOLDER` keeps everything in FOLDER, for trying changes.
Messages go to the journal when AsheronWeb is not started from a terminal.

## Known limits

- No extensions: `setExtensionEnabled()` crashes in Qt WebEngine 6.140.1, for every extension. Worth trying again after an update.
- No password manager and no sync. `Ctrl+P` saves a PDF; there is no print dialog.
- Pop-ups: a page can open one tab or window per click, and none without. Known pop-up ads are stopped even after a click, also when they
  come through a redirect in the first 10 seconds. An ad that no list knows still opens if you click for it.
- Ads that come from the same server as the video, as on YouTube, are not blocked.
