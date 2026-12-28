//! Carrier: a small keyboard-driven web browser on WebKitGTK.

mod browser;
mod nav;
mod pages;
mod shield;
mod store;

use browser::Browser;
use gtk4::{self as gtk, gio, glib, prelude::*};
use serde::Deserialize;
use std::{cell::RefCell, path::PathBuf, rc::Rc};

const APP_ID: &str = "dev.carrier.Browser";
const HELP: &str = "carrier [--private] [--profile FOLDER] [ADDRESS or SEARCH ...]

  --private         open a window that keeps no history or cookies
  --profile FOLDER  keep everything in FOLDER, apart from your usual profile";

#[derive(Deserialize)]
#[serde(default)]
pub struct Config {
    /// Search address; %s is replaced with the search.
    pub search: String,
    /// First page of a new tab.
    pub home: String,
    /// Open last time's tabs again.
    pub restore: bool,
}

impl Default for Config {
    fn default() -> Self {
        Self { search: "https://duckduckgo.com/?q=%s".into(), home: "carrier://home".into(), restore: true }
    }
}

/// What every window shares.
pub struct Shared {
    pub config: Config,
    pub store: Rc<store::Store>,
    pub shield: Rc<shield::Shield>,
    pub context: webkit6::WebContext,
    pub session: webkit6::NetworkSession,
    pub windows: RefCell<Vec<Rc<Browser>>>,
}

fn private_dir(path: PathBuf) -> PathBuf {
    use std::os::unix::fs::DirBuilderExt;
    if let Err(e) = std::fs::DirBuilder::new().recursive(true).mode(0o700).create(&path) {
        eprintln!("carrier: cannot create {}: {e}", path.display());
        std::process::exit(1);
    }
    path
}

fn add_css(css: &str, priority: u32) {
    let provider = gtk::CssProvider::new();
    provider.load_from_string(css);
    if let Some(display) = gtk::gdk::Display::default() {
        gtk::style_context_add_provider_for_display(&display, &provider, priority);
    }
}

fn start(profile: Option<PathBuf>) -> Rc<Shared> {
    let (data, cache, config) = match profile {
        Some(p) => (p.join("data"), p.join("cache"), p.join("config")),
        None => (
            glib::user_data_dir().join("carrier"),
            glib::user_cache_dir().join("carrier"),
            glib::user_config_dir().join("carrier"),
        ),
    };
    let (data, cache) = (private_dir(data), private_dir(cache));

    add_css(include_str!("../assets/style.css"), gtk::STYLE_PROVIDER_PRIORITY_USER + 1);
    if let Ok(css) = std::fs::read_to_string(config.join("style.css")) {
        add_css(&css, gtk::STYLE_PROVIDER_PRIORITY_USER + 2);
    }
    if let Some(settings) = gtk::Settings::default() {
        settings.set_gtk_interface_color_scheme(gtk::InterfaceColorScheme::Dark);
    }
    let config = match std::fs::read_to_string(config.join("config.json")) {
        Ok(text) => serde_json::from_str(&text).unwrap_or_else(|e| {
            eprintln!("carrier: config.json is not valid, using the defaults: {e}");
            Config::default()
        }),
        Err(_) => Config::default(),
    };

    let store = Rc::new(store::Store::open(&data.join("carrier.db")).unwrap_or_else(|e| {
        eprintln!("carrier: cannot open the history file: {e}");
        std::process::exit(1);
    }));

    let session = webkit6::NetworkSession::new(
        Some(&data.join("web").to_string_lossy()),
        Some(&cache.join("web").to_string_lossy()),
    );
    session.set_itp_enabled(true);
    if let Some(cookies) = session.cookie_manager() {
        cookies.set_persistent_storage(&data.join("cookies.db").to_string_lossy(), webkit6::CookiePersistentStorage::Sqlite);
    }
    if let Some(manager) = session.website_data_manager() {
        manager.set_favicons_enabled(true);
    }

    let context = webkit6::WebContext::new();
    // Websites may not link to, embed or read our own pages.
    if let Some(security) = context.security_manager() {
        security.register_uri_scheme_as_display_isolated("carrier");
    }
    let pages = store.clone();
    context.register_uri_scheme("carrier", move |request| {
        let uri = request.uri().unwrap_or_default();
        let (body, kind) = pages::serve(&uri, &pages).unwrap_or_else(|| {
            (pages::error("No such page", "Carrier has no page with this name.", &uri, false), "text/html")
        });
        let length = body.len() as i64;
        let stream = gio::MemoryInputStream::from_bytes(&glib::Bytes::from_owned(body));
        request.finish(&stream, length, Some(kind));
    });

    let shared = Rc::new(Shared {
        config,
        store,
        shield: Rc::new(shield::Shield::new(private_dir(data.join("filters")))),
        context,
        session,
        windows: Default::default(),
    });
    let weak = Rc::downgrade(&shared);
    shared.shield.start(move || {
        if let Some(shared) = weak.upgrade() {
            shared.windows.borrow().iter().for_each(|w| w.refresh_shields());
        }
    });
    shared
}

fn main() -> glib::ExitCode {
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a == "--help" || a == "-h") {
        println!("{HELP}");
        return glib::ExitCode::SUCCESS;
    }
    let profile = args.iter().position(|a| a == "--profile").map(|i| {
        let Some(folder) = args.get(i + 1) else {
            eprintln!("carrier: --profile needs a folder");
            std::process::exit(2);
        };
        std::path::absolute(folder).unwrap_or_else(|_| folder.into())
    });

    let mut flags = gio::ApplicationFlags::HANDLES_COMMAND_LINE;
    if profile.is_some() {
        flags |= gio::ApplicationFlags::NON_UNIQUE;
    }
    let app = gtk::Application::new(Some(APP_ID), flags);
    let shared: Rc<RefCell<Option<Rc<Shared>>>> = Default::default();
    let slot = shared.clone();
    app.connect_startup(move |_| {
        slot.replace(Some(start(profile.clone())));
    });
    app.connect_command_line(move |app, line| {
        let Some(shared) = shared.borrow().clone() else { return glib::ExitCode::FAILURE };
        let mut private = false;
        let mut addresses = vec![];
        let mut words = line.arguments().into_iter().skip(1).map(|a| a.to_string_lossy().into_owned());
        while let Some(word) = words.next() {
            match word.as_str() {
                "--private" => private = true,
                "--profile" => drop(words.next()),
                _ => {
                    let file = line.create_file_for_arg(&word);
                    let is_file = !word.contains("://") && file.path().is_some_and(|p| p.exists());
                    addresses.push(if is_file { file.uri().into() } else { nav::resolve(&word, &shared.config.search) });
                }
            }
        }
        let open = shared.windows.borrow().iter().rev().find(|w| w.private == private).cloned();
        match open {
            Some(window) if !addresses.is_empty() => {
                addresses.iter().for_each(|a| window.open(a));
                window.present();
            }
            _ => Browser::launch(app, &shared, private, addresses),
        }
        glib::ExitCode::SUCCESS
    });
    app.run()
}
