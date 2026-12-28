//! The carrier:// pages and the error page.

use crate::nav::{escape, host, is_web};
use crate::store::{Link, Store};

const HEAD: &str = r#"<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src carrier:; style-src carrier:">
<link rel="stylesheet" href="carrier://asset/page.css">"#;

/// Body and content type for a carrier:// address.
pub fn serve(uri: &str, store: &Store) -> Option<(String, &'static str)> {
    let path = uri.strip_prefix("carrier://")?.split(['?', '#']).next()?.trim_end_matches('/');
    let html = match path {
        "asset/page.css" => return Some((include_str!("../assets/page.css").into(), "text/css")),
        "asset/home.js" => return Some((include_str!("../assets/home.js").into(), "text/javascript")),
        "home" => home(store),
        "private" => format!(
            "{HEAD}<title>Private</title></head><body class=home><main><p class=tag>PRIVATE</p><h1>Off the record</h1>
             <p>This window keeps no history, and its cookies are gone when you close it. Downloads and bookmarks stay.
             Sites and your network can still see your visits.</p></main></body></html>"
        ),
        "history" => list("History", &store.recent().unwrap_or_default(), "Pages you visit will be listed here."),
        "bookmarks" => list("Bookmarks", &store.bookmarks().unwrap_or_default(), "Press Ctrl+D on a page to keep it here."),
        _ => return None,
    };
    Some((html, "text/html"))
}

fn name(link: &Link) -> String {
    escape(if link.title.trim().is_empty() { &link.url } else { &link.title })
}

fn plates(title: &str, links: &[Link]) -> String {
    let items: String = links
        .iter()
        .filter(|l| is_web(&l.url))
        .map(|l| {
            format!("<a href=\"{}\"><b>{}</b><span>{}</span></a>", escape(&l.url), name(l), escape(host(&l.url).trim_start_matches("www.")))
        })
        .collect();
    if items.is_empty() { String::new() } else { format!("<h2>{title}</h2><nav>{items}</nav>") }
}

fn home(store: &Store) -> String {
    let kept = plates("Bookmarks", &store.bookmarks().unwrap_or_default());
    let top = plates("Most visited", &store.top().unwrap_or_default());
    let hint = if kept.is_empty() && top.is_empty() {
        "<p class=hint>Type an address or a search above. <kbd>Ctrl</kbd> <kbd>Shift</kbd> <kbd>P</kbd> lists every command.</p>"
    } else {
        ""
    };
    format!(
        "{HEAD}<title>Home</title></head><body class=home><canvas id=field></canvas>
         <main><time id=clock></time><p id=date></p>{hint}{kept}{top}</main>
         <script src=\"carrier://asset/home.js\"></script></body></html>"
    )
}

fn list(title: &str, links: &[Link], empty: &str) -> String {
    let rows: String = links
        .iter()
        .filter(|l| is_web(&l.url))
        .map(|l| format!("<li><a href=\"{0}\"><b>{1}</b><span>{0}</span></a></li>", escape(&l.url), name(l)))
        .collect();
    let body = if rows.is_empty() { format!("<p>{empty}</p>") } else { format!("<ul>{rows}</ul>") };
    format!("{HEAD}<title>{title}</title></head><body><main><h1>{title}</h1>{body}</main></body></html>")
}

pub fn error(title: &str, detail: &str, uri: &str, offer_plain: bool) -> String {
    let plain = uri
        .strip_prefix("https://")
        .filter(|_| offer_plain)
        .map(|rest| format!("<p><a href=\"http://{}\">Try again without encryption</a></p>", escape(rest)))
        .unwrap_or_default();
    format!(
        "<!DOCTYPE html><html><head><meta charset=utf-8><title>{0}</title>
         <meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'\">
         <style>{1}</style></head><body><main><p class=tag>NO CARRIER</p><h1>{0}</h1><p>{2}</p><p class=url>{3}</p>{4}</main></body></html>",
        escape(title),
        include_str!("../assets/page.css"),
        escape(detail),
        escape(uri),
        plain
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn page_titles_cannot_inject_markup() {
        let bad = Link { url: "https://x.test/\"><script>".into(), title: "<img src=x onerror=alert(1)>".into() };
        let page = list("History", &[bad], "");
        assert!(!page.contains("<script>") && !page.contains("<img"));
        let js = Link { url: "javascript:alert(1)".into(), title: "x".into() };
        assert!(!list("History", &[js], "").contains("javascript:"));
        assert!(!error("t", "<script>", "https://x/<script>", true).contains("<script>"));
    }
}
