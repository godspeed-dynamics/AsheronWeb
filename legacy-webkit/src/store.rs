//! History, bookmarks, open tabs and per-site switches, in one local SQLite file.

use rusqlite::{Connection, OptionalExtension, Result, params};
use std::path::Path;

pub struct Store(Connection);

pub struct Link {
    pub url: String,
    pub title: String,
}

impl Store {
    pub fn open(path: &Path) -> Result<Self> {
        Self::setup(Connection::open(path)?)
    }

    fn setup(db: Connection) -> Result<Self> {
        db.execute_batch(
            "PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA secure_delete = ON;
             CREATE TABLE IF NOT EXISTS history (url TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '',
                 visits INTEGER NOT NULL DEFAULT 1, last INTEGER NOT NULL);
             CREATE INDEX IF NOT EXISTS history_last ON history (last);
             CREATE TABLE IF NOT EXISTS bookmarks (url TEXT PRIMARY KEY, title TEXT NOT NULL);
             CREATE TABLE IF NOT EXISTS unshielded (host TEXT PRIMARY KEY);
             CREATE TABLE IF NOT EXISTS state (key TEXT PRIMARY KEY, value TEXT NOT NULL);",
        )?;
        Ok(Self(db))
    }

    pub fn visit(&self, url: &str) -> Result<()> {
        self.0.execute(
            "INSERT INTO history (url, last) VALUES (?1, unixepoch())
             ON CONFLICT (url) DO UPDATE SET visits = visits + 1, last = unixepoch()",
            [url],
        )?;
        Ok(())
    }

    pub fn set_title(&self, url: &str, title: &str) -> Result<()> {
        self.0.execute("UPDATE history SET title = ?2 WHERE url = ?1", [url, title])?;
        Ok(())
    }

    fn links(&self, sql: &str, args: impl rusqlite::Params) -> Result<Vec<Link>> {
        let mut query = self.0.prepare_cached(sql)?;
        query.query_map(args, |r| Ok(Link { url: r.get(0)?, title: r.get(1)? }))?.collect()
    }

    /// Bookmarks first, then the pages used most and most recently.
    pub fn suggest(&self, text: &str, limit: usize) -> Result<Vec<Link>> {
        let mut words: Vec<String> = text
            .split_whitespace()
            .take(4)
            .map(|w| format!("%{}%", w.replace('\\', "\\\\").replace('%', "\\%").replace('_', "\\_")))
            .collect();
        words.resize(4, "%".into());
        self.links(
            "SELECT url, title FROM (
                SELECT url, title, 1e9 AS score FROM bookmarks
                UNION ALL
                SELECT url, title, visits * 100.0 / (1 + (unixepoch() - last) / 86400.0) FROM history
                    WHERE url NOT IN (SELECT url FROM bookmarks))
             WHERE (url || ' ' || title) LIKE ?1 ESCAPE '\\' AND (url || ' ' || title) LIKE ?2 ESCAPE '\\'
               AND (url || ' ' || title) LIKE ?3 ESCAPE '\\' AND (url || ' ' || title) LIKE ?4 ESCAPE '\\'
             ORDER BY score DESC LIMIT ?5",
            params![words[0], words[1], words[2], words[3], limit as i64],
        )
    }

    pub fn recent(&self) -> Result<Vec<Link>> {
        self.links("SELECT url, title FROM history ORDER BY last DESC LIMIT 500", [])
    }

    pub fn top(&self) -> Result<Vec<Link>> {
        self.links(
            "SELECT url, title FROM history WHERE visits > 1 AND title <> ''
               AND url NOT IN (SELECT url FROM bookmarks) ORDER BY visits DESC, last DESC LIMIT 8",
            [],
        )
    }

    pub fn bookmarks(&self) -> Result<Vec<Link>> {
        self.links("SELECT url, title FROM bookmarks ORDER BY rowid", [])
    }

    pub fn is_bookmarked(&self, url: &str) -> bool {
        self.0.query_row("SELECT 1 FROM bookmarks WHERE url = ?1", [url], |_| Ok(())).is_ok()
    }

    /// Returns whether the page is bookmarked afterwards.
    pub fn toggle_bookmark(&self, url: &str, title: &str) -> Result<bool> {
        if self.0.execute("DELETE FROM bookmarks WHERE url = ?1", [url])? > 0 {
            return Ok(false);
        }
        self.0.execute("INSERT INTO bookmarks (url, title) VALUES (?1, ?2)", [url, title])?;
        Ok(true)
    }

    pub fn clear_history(&self) -> Result<()> {
        self.0.execute("DELETE FROM history", [])?;
        self.0.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")
    }

    pub fn shielded(&self, host: &str) -> bool {
        self.0.query_row("SELECT 1 FROM unshielded WHERE host = ?1", [host], |_| Ok(())).is_err()
    }

    pub fn toggle_shield(&self, host: &str) -> Result<()> {
        if self.0.execute("DELETE FROM unshielded WHERE host = ?1", [host])? == 0 {
            self.0.execute("INSERT INTO unshielded (host) VALUES (?1)", [host])?;
        }
        Ok(())
    }

    pub fn save_session(&self, urls: &[String], current: usize) -> Result<()> {
        let value = serde_json::to_string(&(urls, current)).unwrap_or_default();
        self.0.execute("INSERT OR REPLACE INTO state VALUES ('session', ?1)", [value])?;
        Ok(())
    }

    pub fn session(&self) -> (Vec<String>, usize) {
        self.0
            .query_row("SELECT value FROM state WHERE key = 'session'", [], |r| r.get::<_, String>(0))
            .optional()
            .ok()
            .flatten()
            .and_then(|v| serde_json::from_str(&v).ok())
            .unwrap_or_default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn store() -> Store {
        Store::setup(Connection::open_in_memory().unwrap()).unwrap()
    }

    #[test]
    fn suggestions_match_every_word_literally() {
        let s = store();
        for url in ["https://a.test/100%", "https://b.test/rust-book", "https://c.test/rust"] {
            s.visit(url).unwrap();
        }
        s.visit("https://c.test/rust").unwrap();
        s.set_title("https://b.test/rust-book", "The Book").unwrap();
        let find = |t: &str| s.suggest(t, 9).unwrap().into_iter().map(|l| l.url).collect::<Vec<_>>();
        assert_eq!(find("%"), ["https://a.test/100%"]);
        assert_eq!(find("rust the"), ["https://b.test/rust-book"]);
        assert_eq!(find("rust"), ["https://c.test/rust", "https://b.test/rust-book"]);
        s.toggle_bookmark("https://b.test/rust-book", "The Book").unwrap();
        assert_eq!(find("rust"), ["https://b.test/rust-book", "https://c.test/rust"]);
    }

    #[test]
    fn toggles_and_session() {
        let s = store();
        assert!(s.toggle_bookmark("u", "t").unwrap() && s.is_bookmarked("u"));
        assert!(!s.toggle_bookmark("u", "t").unwrap() && !s.is_bookmarked("u"));
        assert!(s.shielded("h"));
        s.toggle_shield("h").unwrap();
        assert!(!s.shielded("h"));
        assert_eq!(s.session(), (vec![], 0));
        s.save_session(&["a".into(), "b".into()], 1).unwrap();
        assert_eq!(s.session(), (vec!["a".into(), "b".into()], 1));
        s.visit("x").unwrap();
        s.clear_history().unwrap();
        assert!(s.recent().unwrap().is_empty());
    }
}
