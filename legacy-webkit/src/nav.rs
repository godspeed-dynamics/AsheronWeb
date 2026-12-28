//! Turning what was typed into an address, and small URL helpers.

/// An address if the text looks like one, otherwise a search.
pub fn resolve(input: &str, search: &str) -> String {
    let text = input.trim();
    if let Some(query) = text.strip_prefix('?') {
        return search_url(query.trim(), search);
    }
    let lower = text.to_ascii_lowercase();
    if ["http://", "https://", "file://", "carrier://", "about:"].iter().any(|s| lower.starts_with(s)) {
        return text.to_string();
    }
    if text.starts_with('/') && std::path::Path::new(text).exists() {
        return gtk4::glib::filename_to_uri(text, None).map(|u| u.to_string()).unwrap_or_default();
    }
    if text.is_empty() || text.contains(char::is_whitespace) {
        return search_url(text, search);
    }
    let authority = text.split(['/', '?', '#']).next().unwrap_or("");
    let (name, port) = match authority.rsplit_once(':') {
        Some((n, p)) if !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()) => (n, true),
        Some(_) if !authority.starts_with('[') => return search_url(text, search),
        _ => (authority, false),
    };
    let local = name.eq_ignore_ascii_case("localhost")
        || name.parse::<std::net::Ipv4Addr>().is_ok()
        || name.starts_with('[');
    let dotted = name.contains('.')
        && !name.contains('@')
        && name.split('.').all(|part| !part.is_empty())
        && name.rsplit('.').next().is_some_and(|tld| tld.len() > 1 && !tld.bytes().all(|b| b.is_ascii_digit()));
    if local || (port && !name.is_empty() && !dotted) {
        format!("http://{text}")
    } else if dotted {
        format!("https://{text}")
    } else {
        search_url(text, search)
    }
}

fn search_url(query: &str, search: &str) -> String {
    search.replace("%s", &gtk4::glib::uri_escape_string(query, None::<&str>, true))
}

/// Host of a web address, in lower case; empty for anything else.
pub fn host(uri: &str) -> String {
    if !is_web(uri) {
        return String::new();
    }
    gtk4::glib::Uri::parse(uri, gtk4::glib::UriFlags::PARSE_RELAXED)
        .ok()
        .and_then(|u| u.host())
        .map(|h| h.to_lowercase())
        .unwrap_or_default()
}

pub fn is_web(uri: &str) -> bool {
    uri.starts_with("http://") || uri.starts_with("https://")
}

pub fn escape(text: &str) -> String {
    text.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;").replace('\'', "&#39;")
}

/// A name that is safe to create inside the download folder.
pub fn file_name(suggested: &str) -> String {
    let base = suggested.rsplit(['/', '\\']).next().unwrap_or("");
    let clean: String = base.chars().filter(|c| !c.is_control()).collect();
    let mut clean = clean.trim().trim_start_matches('.').to_string();
    while clean.len() > 200 {
        clean.pop();
    }
    if clean.is_empty() { "download".into() } else { clean }
}

#[cfg(test)]
mod tests {
    use super::*;
    const S: &str = "https://s.test/?q=%s";

    #[test]
    fn addresses() {
        for (typed, want) in [
            ("example.com", "https://example.com"),
            ("  example.com/a?b=c ", "https://example.com/a?b=c"),
            ("http://example.com", "http://example.com"),
            ("localhost:3000/x", "http://localhost:3000/x"),
            ("192.168.1.1", "http://192.168.1.1"),
            ("[::1]:80", "http://[::1]:80"),
            ("nas:8080", "http://nas:8080"),
            ("example.com:8443", "https://example.com:8443"),
            ("carrier://history", "carrier://history"),
        ] {
            assert_eq!(resolve(typed, S), want, "{typed}");
        }
    }

    #[test]
    fn searches() {
        for (typed, want) in [
            ("rust", "https://s.test/?q=rust"),
            ("what is rust.lang", "https://s.test/?q=what%20is%20rust.lang"),
            ("?example.com", "https://s.test/?q=example.com"),
            ("c++ & c", "https://s.test/?q=c%2B%2B%20%26%20c"),
            ("3.14", "https://s.test/?q=3.14"),
            ("javascript:alert(1)", "https://s.test/?q=javascript%3Aalert%281%29"),
            ("wait...", "https://s.test/?q=wait..."),
            ("me@example.com", "https://s.test/?q=me%40example.com"),
        ] {
            assert_eq!(resolve(typed, S), want, "{typed}");
        }
    }

    #[test]
    fn download_names_stay_in_the_folder() {
        assert_eq!(file_name("../../.bashrc"), "bashrc");
        assert_eq!(file_name("a\\b\\c.exe"), "c.exe");
        assert_eq!(file_name("/"), "download");
        assert_eq!(file_name(".."), "download");
        assert_eq!(file_name("report.pdf"), "report.pdf");
    }

    #[test]
    fn hosts() {
        assert_eq!(host("https://WWW.Example.com:80/x"), "www.example.com");
        assert_eq!(host("carrier://home"), "");
    }
}
