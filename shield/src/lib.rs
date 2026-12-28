//! C interface to the filter engine. Strings are UTF-8 with a length; answers are freed with `shield_free_text`.

use adblock::{Engine, lists::{FilterSet, ParseOptions}, request::Request};
use std::collections::HashSet;
use std::ffi::{CString, c_char};
use std::panic::{AssertUnwindSafe, catch_unwind};

unsafe fn text<'a>(data: *const c_char, len: usize) -> &'a str {
    if data.is_null() || len == 0 {
        return "";
    }
    std::str::from_utf8(unsafe { std::slice::from_raw_parts(data.cast(), len) }).unwrap_or("")
}

fn answer(text: String) -> *mut c_char {
    CString::new(text.replace('\0', "")).unwrap_or_default().into_raw()
}

/// Builds an engine from filter lists joined by line breaks. Null if that fails.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn shield_new(lists: *const c_char, len: usize) -> *mut Engine {
    let lists = unsafe { text(lists, len) };
    catch_unwind(|| {
        let mut set = FilterSet::new(false);
        set.add_filter_list(lists.to_string(), ParseOptions::default());
        Box::into_raw(Box::new(Engine::new_with_filter_set(set)))
    })
    .unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn shield_free(engine: *mut Engine) {
    if !engine.is_null() {
        drop(unsafe { Box::from_raw(engine) });
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn shield_free_text(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}

/// Whether a request made by the page `source` should be blocked.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn shield_blocks(
    engine: *const Engine,
    url: *const c_char, url_len: usize,
    source: *const c_char, source_len: usize,
    kind: *const c_char, kind_len: usize,
) -> bool {
    let (url, source, kind) = unsafe { (text(url, url_len), text(source, source_len), text(kind, kind_len)) };
    let Some(engine) = (unsafe { engine.as_ref() }) else { return false };
    catch_unwind(AssertUnwindSafe(|| {
        Request::new(url, source, kind, "GET").is_ok_and(|r| engine.check_network_request(&r).should_block())
    }))
    .unwrap_or(false)
}

/// CSS that hides the ads of a page. `names` is empty for the rules of the site itself, or JSON
/// `{"classes": [...], "ids": [...]}` with what is on the page, for the rules that hold everywhere.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn shield_css(
    engine: *const Engine,
    url: *const c_char, url_len: usize,
    names: *const c_char, names_len: usize,
) -> *mut c_char {
    let (url, names) = unsafe { (text(url, url_len), text(names, names_len)) };
    let Some(engine) = (unsafe { engine.as_ref() }) else { return answer(String::new()) };
    answer(catch_unwind(AssertUnwindSafe(|| css(engine, url, names))).unwrap_or_default())
}

fn css(engine: &Engine, url: &str, names: &str) -> String {
    let site = engine.url_cosmetic_resources(url);
    let mut selectors: Vec<String> = if names.is_empty() {
        site.hide_selectors.into_iter().collect()
    } else if site.generichide {
        vec![]
    } else {
        let found: serde_json::Value = serde_json::from_str(names).unwrap_or_default();
        let list = |key: &str| -> HashSet<String> {
            found[key].as_array().into_iter().flatten().filter_map(|v| v.as_str().map(String::from)).collect()
        };
        engine.hidden_class_id_selectors(list("classes"), list("ids"), &site.exceptions)
    };
    selectors.sort();
    // One rule each: a selector the page engine does not know would otherwise take its neighbours with it.
    selectors.iter().filter(|s| !s.contains(['{', '}'])).map(|s| format!("{s}{{display:none!important}}\n")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn engine(list: &str) -> *mut Engine {
        unsafe { shield_new(list.as_ptr().cast(), list.len()) }
    }

    fn blocks(e: *mut Engine, url: &str, source: &str, kind: &str) -> bool {
        unsafe {
            shield_blocks(e, url.as_ptr().cast(), url.len(), source.as_ptr().cast(), source.len(), kind.as_ptr().cast(), kind.len())
        }
    }

    #[test]
    fn blocks_and_spares() {
        let e = engine("||ads.test^\n@@||ads.test/ok.js\n/track.js$third-party\n");
        assert!(blocks(e, "https://ads.test/a.js", "https://site.test/", "script"));
        assert!(!blocks(e, "https://ads.test/ok.js", "https://site.test/", "script"));
        assert!(blocks(e, "https://x.test/track.js", "https://site.test/", "script"));
        assert!(!blocks(e, "https://site.test/track.js", "https://site.test/", "script"));
        assert!(!blocks(std::ptr::null_mut(), "https://ads.test/a.js", "https://site.test/", "script"));
        assert!(!blocks(e, "not an address", "", ""));
        unsafe { shield_free(e) };
    }

    #[test]
    fn popups() {
        let e = engine("||pop.test^$popup\n||ads.test^\n@@||pop.test/login$popup\n");
        assert!(blocks(e, "https://pop.test/x", "https://site.test/", "popup"));
        assert!(!blocks(e, "https://pop.test/login", "https://site.test/", "popup"));
        assert!(!blocks(e, "https://ads.test/", "https://site.test/", "popup")); // a plain rule is not about pop-ups
        assert!(!blocks(e, "https://pop.test/x", "https://site.test/", "script"));
        unsafe { shield_free(e) };
    }

    #[test]
    fn hides() {
        let e = unsafe { &*engine("##.banner\nsite.test##.promo\nfree.test#@#.banner\n") };
        assert!(css(e, "https://site.test/", "").contains(".promo{display:none"));
        assert!(!css(e, "https://other.test/", "").contains(".promo"));
        let names = r#"{"classes":["banner","text"],"ids":[]}"#;
        assert_eq!(css(e, "https://site.test/", names), ".banner{display:none!important}\n");
        assert_eq!(css(e, "https://free.test/", names), "");
        assert_eq!(css(e, "https://site.test/", "broken"), "");
    }
}
