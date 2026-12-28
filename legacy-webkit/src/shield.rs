//! Ad and tracker blocking: filter lists, compiled into WebKit's own content blocker.

use adblock::content_blocking::CbType;
use adblock::lists::{FilterSet, ParseOptions};
use gtk4::{gio, glib};
use std::{cell::RefCell, collections::BTreeMap, path::PathBuf, rc::Rc, time::Duration};
use webkit6::{UserContentFilter, UserContentFilterStore, UserContentManager};

const LISTS: [(&str, &str); 2] = [
    ("easylist", "https://easylist.to/easylist/easylist.txt"),
    ("easyprivacy", "https://easylist.to/easylist/easyprivacy.txt"),
];
const MAX_AGE: Duration = Duration::from_secs(4 * 24 * 3600);

pub struct Shield {
    store: UserContentFilterStore,
    dir: PathBuf,
    filters: RefCell<BTreeMap<String, UserContentFilter>>,
}

impl Shield {
    pub fn new(dir: PathBuf) -> Self {
        Self { store: UserContentFilterStore::new(&dir.to_string_lossy()), dir, filters: Default::default() }
    }

    pub fn ready(&self) -> bool {
        !self.filters.borrow().is_empty()
    }

    pub fn apply(&self, manager: &UserContentManager, on: bool) {
        manager.remove_all_filters();
        if on {
            self.filters.borrow().values().for_each(|f| manager.add_filter(f));
        }
    }

    /// Loads the saved lists, then downloads the ones that are missing or old.
    pub fn start(self: &Rc<Self>, changed: impl Fn() + 'static) {
        let changed = Rc::new(changed);
        for (id, url) in LISTS {
            let (this, changed) = (self.clone(), changed.clone());
            glib::spawn_future_local(async move {
                // The stamp names the compiled parts of this list; its age is the age of the list.
                let stamp = this.dir.join(format!("{id}.stamp"));
                let parts = std::fs::read_to_string(&stamp).unwrap_or_default();
                let mut have = !parts.is_empty();
                for part in parts.lines() {
                    match this.store.load_future(part).await {
                        Ok(filter) => drop(this.filters.borrow_mut().insert(part.into(), filter)),
                        Err(_) => have = false,
                    }
                }
                changed();
                let fresh = std::fs::metadata(&stamp)
                    .and_then(|m| m.modified())
                    .is_ok_and(|t| t.elapsed().is_ok_and(|age| age < MAX_AGE));
                if have && fresh {
                    return;
                }
                let result: Result<(), String> = async {
                    let compiled = gio::spawn_blocking(move || compile(&download(url)?))
                        .await
                        .map_err(|_| "the filter list could not be read".to_string())??;
                    let mut parts = vec![];
                    for (kind, json) in compiled {
                        let part = format!("{id}-{kind}");
                        let filter = this
                            .store
                            .save_future(&part, &glib::Bytes::from_owned(json))
                            .await
                            .map_err(|e| e.to_string())?;
                        this.filters.borrow_mut().insert(part.clone(), filter);
                        parts.push(part);
                    }
                    changed();
                    std::fs::write(&stamp, parts.join("\n")).map_err(|e| e.to_string())
                }
                .await;
                if let Err(e) = result {
                    eprintln!("carrier: {id} was not updated: {e}");
                }
            });
        }
    }
}

fn download(url: &str) -> Result<String, String> {
    let agent: ureq::Agent =
        ureq::Agent::config_builder().timeout_global(Some(Duration::from_secs(60))).https_only(true).build().into();
    let mut answer = agent.get(url).call().map_err(|e| e.to_string())?;
    let text = answer.body_mut().with_config().limit(32 << 20).read_to_string().map_err(|e| e.to_string())?;
    if text.starts_with("[Adblock") { Ok(text) } else { Err("the server did not send a filter list".into()) }
}

/// Blocking and hiding go into separate lists. As soon as any exception in a list matches a page,
/// WebKit drops that list's site-wide hiding rules, and the converter always adds an exception
/// that matches every page (it spares a site's own documents from being blocked).
fn compile(list: &str) -> Result<Vec<(&'static str, String)>, String> {
    let mut set = FilterSet::new(true);
    set.add_filter_list(list.to_string(), ParseOptions::default());
    let (rules, _) = set.into_content_blocking().map_err(|_| "the filter list could not be converted")?;
    let (hide, block): (Vec<_>, Vec<_>) = rules.into_iter().partition(|r| r.action.typ == CbType::CssDisplayNone);
    let exceptions = block.iter().filter(|r| r.action.typ == CbType::IgnorePreviousRules && r.trigger.url_filter != ".*");
    let hide: Vec<_> = hide.iter().chain(exceptions).collect();

    let mut parts = vec![];
    if block.iter().any(|r| r.action.typ == CbType::Block) {
        parts.push(("block", serde_json::to_string(&block).map_err(|e| e.to_string())?));
    }
    if hide.iter().any(|r| r.action.typ == CbType::CssDisplayNone) {
        parts.push(("hide", serde_json::to_string(&hide).map_err(|e| e.to_string())?));
    }
    if parts.is_empty() { Err("the filter list was empty".into()) } else { Ok(parts) }
}

#[cfg(test)]
mod tests {
    fn kinds(json: &str) -> Vec<String> {
        let rules: Vec<serde_json::Value> = serde_json::from_str(json).unwrap();
        rules.iter().map(|r| r["action"]["type"].as_str().unwrap().to_string()).collect()
    }

    #[test]
    fn blocking_and_hiding_are_separate() {
        let parts = super::compile("[Adblock Plus 2.0]\n||ads.test^\n##.banner\n@@||ok.test^\n").unwrap();
        assert_eq!((parts[0].0, parts[1].0, parts.len()), ("block", "hide", 2));
        assert_eq!(kinds(&parts[0].1), ["block", "ignore-previous-rules", "ignore-previous-rules"]);
        assert_eq!(kinds(&parts[1].1), ["css-display-none", "ignore-previous-rules"]);
        assert!(parts[1].1.contains("ok") && !parts[1].1.contains("\".*\",\"resource-type"));
    }

    #[test]
    fn a_list_without_hiding_rules_makes_one_part() {
        assert_eq!(super::compile("||ads.test^\n").unwrap().len(), 1);
        assert!(super::compile("! nothing\n").is_err());
    }
}
