# AsheronWeb

A web browser for AsheronOS. Qt WebEngine (Chromium) draws the pages; everything around them is written here, in C++ and QML.
The colours, font and calm mode come from the live AsheronOS theme and follow it while it changes. Without AsheronOS it has a black and red
look of its own. Made for and tried on Arch Linux with Hyprland.

It can have Claude in a side panel. That runs Claude Code, which you install yourself, and everybody signs in with their own Claude account.
AsheronWeb is not made, endorsed or supported by Anthropic. The browser works without Claude too.

## Install

On Arch Linux:

    sudo pacman -S --needed base-devel git cmake ninja rust qt6-webengine qt6-webchannel libsecret ttf-material-symbols-variable uv
    ./packaging/install.sh

It is built on your PC and installed in `~/.local`, for you alone. Saving passwords also needs a running keyring, such as `gnome-keyring` or KWallet.
Security fixes for web pages come with the `qt6-webengine` package, so keep
the system up to date. Settings > System shows up to which Chromium version they go.

## Keys

The same as in Chrome. Less known: `Ctrl+M` mutes a tab, `Alt+Enter` in the address bar opens a new tab, `?words` forces a search.
Its own: `Ctrl+Shift+E` searches the tabs, `Ctrl+Shift+S` puts two side by side, `Ctrl+Shift+P` is picture in picture, `F9` the reader.

## Passwords, translation, backup

- Passwords are in the system keyring (libsecret, schema `dev.asheron.Web.Login`), not in the browser's own files. A page gets one only after
  you choose it under the field, and only on the exact address it was saved for. Never saved in private windows or over plain http, except on
  your own network.
- `inject/helper.js` runs in every page in a world of its own, so the page cannot see or call it. `qml/WebTab.qml` checks where each message comes from.
- Translation sends the text of the page to Claude (Haiku, without tools). A button appears on pages in another language; nothing is sent until you press it.
- `inject/youtube.js` takes the ads out of YouTube's own data. When YouTube changes, this is the file to look at.
- The daily backup is JSON in `~/Documents/AsheronWeb backups`: bookmarks, settings, open tabs. No passwords, history, cookies or chats.
- Web apps are desktop entries `dev.asheron.Web.app*.desktop` in `~/.local/share/applications`. They share the sign-ins of the browser.

## Ask AI

`Ctrl+Shift+A` opens the AI panel. Also: "Ask AI" in the address bar's list, and in the menu on selected text.
It runs the installed Claude Code (`claude`), unchanged and with your own sign-in, so it counts towards your plan. Settings > Ask AI turns it off.

The first time, the panel helps you [install Claude Code](https://code.claude.com/docs/en/setup), sign in, or create a Claude account. Claude Code
needs a paid Claude plan, or a Console account where you pay for what you use; the free plan does not include it. Signing in happens on Claude's
own page. The sign-in is kept by Claude Code on your PC: AsheronWeb holds no account, password or key, and none come with it.

- Claude only has the tools in `claude/tools.json`: no files, no commands. Its Claude Code settings, plugins and memory are not loaded.
- The browser, not Claude, enforces the rules (`qml/Hands.qml`): it asks before a site is used, and again before buttons such as Buy, Send
  and Delete. It recognises those by their words, in English and some Dutch. "Allow all sites" never covers your own network.
- Password, code and card fields are neither read nor filled in. Pages of the browser itself and local files are out of reach.
- Chats are saved on this PC (what was said, not the pages Claude read), never from private windows. Settings > Ask AI turns that off or
  deletes them. A chat that is opened again goes to Claude as text; permissions for sites are asked anew.

## Search

Brave Search is the default. `asheron://search` is the browser's own engine, to choose in Settings: one page for the web, images, videos and news. `search/worker.py` uses the engines of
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
| `inject/` | Scripts for web pages. `readability.js` is Mozilla's Readability 0.6.0 (Apache-2.0), for the reader |
| `src/vault.cpp`, `src/translator.cpp`, `src/apps.cpp`, `src/backup.cpp` | Passwords, translation, web apps, backup |
| `qml/Mini.qml`, `qml/TabSearch.qml`, `qml/LoginPanel.qml` | Small window, tab search, logins under a field |
| `src/shield.cpp`, `shield/` | Ad blocking: EasyList and EasyPrivacy in Brave's Rust engine |
| `src/store.cpp` | History, bookmarks and session, in `~/.local/share/asheronweb/asheronweb.db` |
| `legacy-webkit/` | The first version (Rust, WebKitGTK), from when this was called Carrier; not used |

Tests: `build/test_core`, and `cargo test` in `shield/`. `asheronweb --profile FOLDER` keeps everything in FOLDER, for trying changes.
Messages go to the journal when AsheronWeb is not started from a terminal.

## Known limits

- No extensions: `setExtensionEnabled()` crashes in Qt WebEngine 6.140.1, for every extension. Worth trying again after an update.
- No sync, and no passkeys in the password manager. Login fields inside a frame of another site are not filled in. `Ctrl+P` saves a PDF; there is no print dialog.
- Pop-ups: a page can open one tab or window per click, and none without. Known pop-up ads are stopped even after a click, also when they
  come through a redirect in the first 10 seconds. An ad that no list knows still opens if you click for it.
- Ads that come from the same server as the video are not blocked, except on YouTube.

## Licence

Copyright (C) 2026 godspeed-dynamics. AsheronWeb is free software under the [GNU Affero General Public License, version 3](LICENSE), without any
warranty. `inject/readability.js` is Mozilla's, under the Apache License 2.0; its notice is in the file. Claude Code and SearXNG are separate
programs with terms of their own, and are not in this repository. Claude is a trademark of Anthropic.
