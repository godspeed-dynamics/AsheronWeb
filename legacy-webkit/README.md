# Carrier

A small keyboard-driven web browser. WebKitGTK draws the pages; everything around them is written here, in Rust.

## Install

    sudo pacman -S webkitgtk-6.0 gst-plugins-good gst-plugins-bad gst-libav
    ./packaging/install.sh

The `gst` packages are for video and sound. Security fixes for web pages come with the `webkitgtk-6.0`
package, so keep the system up to date.

## Keys

`Ctrl+Shift+P` lists every command with its key. The main ones:

| Key | Does |
| --- | --- |
| `Ctrl+L` | Address bar: an address, a search, or `?words` to force a search |
| `Ctrl+T` / `Ctrl+W` / `Ctrl+Shift+T` | New, close, reopen tab |
| `Ctrl+Tab`, `Ctrl+1` to `Ctrl+9` | Switch tabs |
| `Ctrl+F` / `Ctrl+D` / `Ctrl+H` | Find, bookmark, history |
| `Ctrl+Shift+B` | Ad blocking on or off for this site |
| `Ctrl+Shift+N` | Private window |

## Settings

`~/.config/carrier/config.json`, all optional:

    { "search": "https://duckduckgo.com/?q=%s", "home": "carrier://home", "restore": true }

`~/.config/carrier/style.css` is GTK CSS applied on top of `assets/style.css`.

## Where things are

| File | Holds |
| --- | --- |
| `src/browser.rs` | The window: tabs, address bar, commands, downloads |
| `src/nav.rs` | Address or search, and other URL rules |
| `src/shield.rs` | EasyList and EasyPrivacy, renewed every 4 days |
| `src/store.rs` | History, bookmarks and open tabs, in `~/.local/share/carrier` |
| `src/pages.rs`, `assets/` | The `carrier://` pages and the look |

`carrier --profile FOLDER` keeps everything in FOLDER, which is handy for trying changes. Tests: `cargo test`.

## Known limits

No browser extensions, no Netflix-style DRM, no password manager and no sync. Ads that come from the same
server as the video, as on YouTube, are not blocked.
