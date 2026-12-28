//! One browser window: tabs, address bar, commands.

use crate::{Shared, nav, pages};
use gtk4::{self as gtk, gdk, gio, glib, glib::clone, pango, prelude::*};
use std::{
    cell::{Cell, RefCell},
    path::{Path, PathBuf},
    rc::Rc,
    time::Duration,
};
use webkit6::{self as webkit, prelude::*};

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Cmd {
    NewTab, CloseTab, ReopenTab, NextTab, PrevTab, TabLeft, TabRight, Address, Commands,
    Back, Forward, Reload, HardReload, Stop, Home, Find, Bookmark, Bookmarks, History,
    ZoomIn, ZoomOut, ZoomReset, Fullscreen, Print, Inspector, Mute, Shield,
    NewWindow, PrivateWindow, ClearHistory, ClearSiteData, Quit,
}

const COMMANDS: &[(Cmd, &str, &str)] = &[
    (Cmd::NewTab, "New tab", "Ctrl+T"),
    (Cmd::CloseTab, "Close tab", "Ctrl+W"),
    (Cmd::ReopenTab, "Reopen closed tab", "Ctrl+Shift+T"),
    (Cmd::NextTab, "Next tab", "Ctrl+Tab"),
    (Cmd::PrevTab, "Previous tab", "Ctrl+Shift+Tab"),
    (Cmd::TabLeft, "Move tab left", "Ctrl+Shift+PageUp"),
    (Cmd::TabRight, "Move tab right", "Ctrl+Shift+PageDown"),
    (Cmd::Address, "Go to the address bar", "Ctrl+L"),
    (Cmd::Back, "Back", "Alt+Left"),
    (Cmd::Forward, "Forward", "Alt+Right"),
    (Cmd::Reload, "Reload", "Ctrl+R"),
    (Cmd::HardReload, "Reload without the cache", "Ctrl+Shift+R"),
    (Cmd::Home, "Home page", "Alt+Home"),
    (Cmd::Find, "Find in page", "Ctrl+F"),
    (Cmd::Bookmark, "Add or remove bookmark", "Ctrl+D"),
    (Cmd::Bookmarks, "Show bookmarks", "Ctrl+Shift+O"),
    (Cmd::History, "Show history", "Ctrl+H"),
    (Cmd::Shield, "Turn ad blocking on or off for this site", "Ctrl+Shift+B"),
    (Cmd::ZoomIn, "Zoom in", "Ctrl+Plus"),
    (Cmd::ZoomOut, "Zoom out", "Ctrl+Minus"),
    (Cmd::ZoomReset, "Normal size", "Ctrl+0"),
    (Cmd::Mute, "Mute or unmute tab", "Ctrl+M"),
    (Cmd::Fullscreen, "Full screen", "F11"),
    (Cmd::Print, "Print", "Ctrl+P"),
    (Cmd::Inspector, "Developer tools", "F12"),
    (Cmd::NewWindow, "New window", "Ctrl+N"),
    (Cmd::PrivateWindow, "New private window", "Ctrl+Shift+N"),
    (Cmd::ClearHistory, "Clear history", ""),
    (Cmd::ClearSiteData, "Clear cookies, cache and site data (signs you out)", ""),
    (Cmd::Quit, "Quit", "Ctrl+Q"),
];

fn shortcut(key: gdk::Key, state: gdk::ModifierType) -> Option<Cmd> {
    use gdk::{Key, ModifierType as M};
    let mods = state & (M::CONTROL_MASK | M::SHIFT_MASK | M::ALT_MASK | M::SUPER_MASK);
    let (ctrl, shift, alt) = (M::CONTROL_MASK, M::SHIFT_MASK, M::ALT_MASK);
    let both = ctrl | shift;
    Some(match (mods, key.to_lower()) {
        (m, Key::t) if m == ctrl => Cmd::NewTab,
        (m, Key::t) if m == both => Cmd::ReopenTab,
        (m, Key::w) if m == ctrl => Cmd::CloseTab,
        (m, Key::Tab | Key::Page_Down) if m == ctrl => Cmd::NextTab,
        (m, Key::Page_Up) if m == ctrl => Cmd::PrevTab,
        (m, Key::Tab | Key::ISO_Left_Tab) if m == both => Cmd::PrevTab,
        (m, Key::Page_Up) if m == both => Cmd::TabLeft,
        (m, Key::Page_Down) if m == both => Cmd::TabRight,
        (m, Key::l) if m == ctrl => Cmd::Address,
        (m, Key::p) if m == both => Cmd::Commands,
        (m, Key::Left) if m == alt => Cmd::Back,
        (m, Key::Right) if m == alt => Cmd::Forward,
        (m, Key::Home) if m == alt => Cmd::Home,
        (m, Key::r) if m == ctrl => Cmd::Reload,
        (m, Key::r) if m == both => Cmd::HardReload,
        (m, Key::F5) if m.is_empty() => Cmd::Reload,
        (m, Key::F5) if m == ctrl => Cmd::HardReload,
        (m, Key::f) if m == ctrl => Cmd::Find,
        (m, Key::d) if m == ctrl => Cmd::Bookmark,
        (m, Key::o) if m == both => Cmd::Bookmarks,
        (m, Key::h) if m == ctrl => Cmd::History,
        (m, Key::b) if m == both => Cmd::Shield,
        (m, Key::plus | Key::equal | Key::KP_Add) if m == ctrl || m == both => Cmd::ZoomIn,
        (m, Key::minus | Key::KP_Subtract) if m == ctrl => Cmd::ZoomOut,
        (m, Key::_0 | Key::KP_0) if m == ctrl => Cmd::ZoomReset,
        (m, Key::m) if m == ctrl => Cmd::Mute,
        (m, Key::p) if m == ctrl => Cmd::Print,
        (m, Key::n) if m == ctrl => Cmd::NewWindow,
        (m, Key::n) if m == both => Cmd::PrivateWindow,
        (m, Key::q) if m == ctrl => Cmd::Quit,
        (m, Key::F11) if m.is_empty() => Cmd::Fullscreen,
        (m, Key::F12) if m.is_empty() => Cmd::Inspector,
        _ => return None,
    })
}

struct Tab {
    view: webkit::WebView,
    content: webkit::UserContentManager,
    shielded: Cell<Option<bool>>,
    /// Address of a restored tab that has not been opened yet.
    waiting: RefCell<Option<String>>,
    /// The next page to appear is our error page; and the one showing now is.
    failed: Cell<bool>,
    showing_error: Cell<bool>,
    plate: gtk::Box,
    icon: gtk::Image,
    label: gtk::Label,
}

impl Tab {
    fn uri(&self) -> String {
        self.waiting.borrow().clone().or_else(|| self.view.uri().map(|u| u.to_string())).unwrap_or_default()
    }
}

enum Pick {
    Run(Cmd),
    Go(String),
    Switch(webkit::WebView),
}

pub struct Browser {
    pub private: bool,
    app: gtk::Application,
    shared: Rc<Shared>,
    session: webkit::NetworkSession,
    settings: webkit::Settings,
    window: gtk::ApplicationWindow,
    chrome: gtk::Box,
    strip: gtk::Box,
    scroller: gtk::ScrolledWindow,
    stack: gtk::Stack,
    address: gtk::Entry,
    back: gtk::Button,
    forward: gtk::Button,
    reload: gtk::Button,
    shield: gtk::Button,
    star: gtk::Button,
    progress: gtk::ProgressBar,
    drop: gtk::ListBox,
    drop_scroll: gtk::ScrolledWindow,
    picks: RefCell<Vec<Pick>>,
    hover: gtk::Label,
    ask: gtk::Box,
    asking: RefCell<Option<(webkit::WebView, webkit::PermissionRequest)>>,
    find: gtk::Box,
    find_entry: gtk::Entry,
    find_count: gtk::Label,
    downloads: gtk::Box,
    running: RefCell<Vec<webkit::Download>>,
    tabs: RefCell<Vec<Rc<Tab>>>,
    current: Cell<usize>,
    closed: RefCell<Vec<String>>,
    /// Set while the address bar is filled in by us, not typed in.
    quiet: Cell<bool>,
    save_queued: Cell<bool>,
}

fn button(icon: &str, tip: &str) -> gtk::Button {
    let button = gtk::Button::from_icon_name(icon);
    button.set_tooltip_text(Some(tip));
    button.set_focus_on_click(false);
    button
}

impl Browser {
    pub fn launch(app: &gtk::Application, shared: &Rc<Shared>, private: bool, addresses: Vec<String>) {
        let session = if private { webkit::NetworkSession::new_ephemeral() } else { shared.session.clone() };
        if private {
            session.set_itp_enabled(true);
            if let Some(manager) = session.website_data_manager() {
                manager.set_favicons_enabled(true);
            }
        }
        let settings = webkit::Settings::new();
        settings.set_enable_developer_extras(true);
        settings.set_enable_back_forward_navigation_gestures(true);
        settings.set_enable_smooth_scrolling(true);
        settings.set_media_playback_requires_user_gesture(true);
        settings.set_enable_webrtc(true);
        settings.set_enable_media_stream(true);

        let window = gtk::ApplicationWindow::builder()
            .application(app)
            .title("Carrier")
            .icon_name(crate::APP_ID)
            .default_width(1280)
            .default_height(820)
            .build();
        window.add_css_class("carrier");
        window.set_decorated(std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_none());
        if private {
            window.add_css_class("private");
        }

        let horizontal = |spacing| gtk::Box::new(gtk::Orientation::Horizontal, spacing);
        let strip = horizontal(0);
        let scroller = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::External)
            .vscrollbar_policy(gtk::PolicyType::Never)
            .propagate_natural_width(true)
            .child(&strip)
            .build();
        let plus = button("list-add-symbolic", "New tab (Ctrl+T)");
        let tabs_row = horizontal(0);
        tabs_row.add_css_class("tabs");
        tabs_row.append(&scroller);
        tabs_row.append(&plus);

        let back = button("go-previous-symbolic", "Back (Alt+Left)");
        let forward = button("go-next-symbolic", "Forward (Alt+Right)");
        let reload = button("view-refresh-symbolic", "Reload (Ctrl+R)");
        let address = gtk::Entry::builder().hexpand(true).placeholder_text("Search or enter an address").build();
        let shield = button("security-high-symbolic", "Ad blocking");
        let star = button("starred-symbolic", "Bookmark (Ctrl+D)");
        shield.add_css_class("flag");
        star.add_css_class("flag");
        let bar = horizontal(4);
        bar.add_css_class("bar");
        for widget in [back.upcast_ref::<gtk::Widget>(), forward.upcast_ref(), reload.upcast_ref(), address.upcast_ref(), shield.upcast_ref(), star.upcast_ref()] {
            bar.append(widget);
        }
        let chrome = gtk::Box::new(gtk::Orientation::Vertical, 0);
        chrome.append(&tabs_row);
        chrome.append(&bar);

        let stack = gtk::Stack::builder().hexpand(true).vexpand(true).build();
        let progress = gtk::ProgressBar::builder().valign(gtk::Align::Start).visible(false).can_target(false).build();
        progress.add_css_class("load");
        let hover = gtk::Label::builder()
            .halign(gtk::Align::Start)
            .valign(gtk::Align::End)
            .ellipsize(pango::EllipsizeMode::End)
            .can_target(false)
            .visible(false)
            .build();
        hover.add_css_class("hover");
        let drop = gtk::ListBox::builder().selection_mode(gtk::SelectionMode::Single).build();
        let drop_scroll = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .propagate_natural_height(true)
            .max_content_height(440)
            .valign(gtk::Align::Start)
            .visible(false)
            .child(&drop)
            .build();
        drop_scroll.add_css_class("drop");
        let overlay = gtk::Overlay::new();
        overlay.set_child(Some(&stack));
        overlay.add_overlay(&progress);
        overlay.add_overlay(&hover);
        overlay.add_overlay(&drop_scroll);

        let ask = horizontal(0);
        let find = horizontal(4);
        let find_entry = gtk::Entry::builder().placeholder_text("Find in page").width_chars(32).build();
        let find_count = gtk::Label::new(None);
        let (find_prev, find_next) = (button("go-up-symbolic", "Previous (Shift+Enter)"), button("go-down-symbolic", "Next (Enter)"));
        let find_close = button("window-close-symbolic", "Close (Esc)");
        for widget in [find_entry.upcast_ref::<gtk::Widget>(), find_prev.upcast_ref(), find_next.upcast_ref(), find_count.upcast_ref(), find_close.upcast_ref()] {
            find.append(widget);
        }
        let downloads = horizontal(6);
        for (widget, class) in [(&ask, "ask"), (&find, "find"), (&downloads, "downloads")] {
            widget.add_css_class("strip");
            widget.add_css_class(class);
            widget.set_visible(false);
        }
        let root = gtk::Box::new(gtk::Orientation::Vertical, 0);
        root.append(&chrome);
        root.append(&ask);
        root.append(&overlay);
        root.append(&find);
        root.append(&downloads);
        window.set_child(Some(&root));

        let this = Rc::new(Self {
            private,
            app: app.clone(),
            shared: shared.clone(),
            session,
            settings,
            window,
            chrome,
            strip,
            scroller,
            stack,
            address,
            back,
            forward,
            reload,
            shield,
            star,
            progress,
            drop,
            drop_scroll,
            picks: Default::default(),
            hover,
            ask,
            asking: Default::default(),
            find,
            find_entry,
            find_count,
            downloads,
            running: Default::default(),
            tabs: Default::default(),
            current: Cell::new(0),
            closed: Default::default(),
            quiet: Cell::new(false),
            save_queued: Cell::new(false),
        });

        for (widget, cmd) in [
            (&plus, Cmd::NewTab),
            (&this.back, Cmd::Back),
            (&this.forward, Cmd::Forward),
            (&this.shield, Cmd::Shield),
            (&this.star, Cmd::Bookmark),
        ] {
            widget.connect_clicked(clone!(#[weak] this, move |_| this.run(cmd)));
        }
        this.reload.connect_clicked(clone!(#[weak] this, move |_| {
            let loading = this.tab().is_some_and(|t| t.view.is_loading());
            this.run(if loading { Cmd::Stop } else { Cmd::Reload });
        }));
        find_prev.connect_clicked(clone!(#[weak] this, move |_| this.find_step(false)));
        find_next.connect_clicked(clone!(#[weak] this, move |_| this.find_step(true)));
        find_close.connect_clicked(clone!(#[weak] this, move |_| this.close_find()));
        this.wire_keys();
        this.wire_address();
        this.wire_find();
        this.wire_downloads();

        this.window.connect_close_request(clone!(#[weak] this, #[upgrade_or] glib::Propagation::Proceed, move |_| {
            this.shut();
            glib::Propagation::Proceed
        }));

        // The saved tabs belong to the first normal window.
        let first = !private && !shared.windows.borrow().iter().any(|w| !w.private);
        shared.windows.borrow_mut().push(this.clone());
        if first && shared.config.restore {
            let (urls, current) = shared.store.session();
            for url in urls {
                let tab = this.add_tab(None, usize::MAX);
                tab.label.set_text(nav::host(&url).trim_start_matches("www."));
                tab.waiting.replace(Some(url));
            }
            let count = this.tabs.borrow().len();
            if count > 0 && addresses.is_empty() {
                this.select(current.min(count - 1));
            }
        }
        for address in &addresses {
            this.open(address);
        }
        if this.tabs.borrow().is_empty() {
            this.run(Cmd::NewTab);
        }
        this.window.present();
    }

    pub fn present(&self) {
        self.window.present();
    }

    /// Opens an address in a new tab, in front.
    pub fn open(self: &Rc<Self>, url: &str) {
        let tab = self.add_tab(None, usize::MAX);
        tab.view.load_uri(url);
        self.select_view(&tab.view);
        tab.view.grab_focus();
    }

    fn home(&self) -> &str {
        if self.private { "carrier://private" } else { &self.shared.config.home }
    }

    fn tab(&self) -> Option<Rc<Tab>> {
        self.tabs.borrow().get(self.current.get()).cloned()
    }

    fn position(&self, view: &webkit::WebView) -> Option<usize> {
        self.tabs.borrow().iter().position(|t| t.view == *view)
    }

    fn is_current(&self, view: &webkit::WebView) -> bool {
        self.tab().is_some_and(|t| t.view == *view)
    }

    // ---- tabs

    fn add_tab(self: &Rc<Self>, opener: Option<&webkit::WebView>, at: usize) -> Rc<Tab> {
        let content = webkit::UserContentManager::new();
        let builder = webkit::WebView::builder().settings(&self.settings).user_content_manager(&content);
        let view = match opener {
            Some(opener) => builder.related_view(opener).build(),
            None => builder.web_context(&self.shared.context).network_session(&self.session).build(),
        };
        view.set_background_color(&gdk::RGBA::new(0.031, 0.024, 0.027, 1.0));

        let icon = gtk::Image::builder().pixel_size(16).visible(false).build();
        let label = gtk::Label::builder()
            .label("New tab")
            .ellipsize(pango::EllipsizeMode::End)
            .width_chars(16)
            .max_width_chars(16)
            .xalign(0.0)
            .build();
        let close = button("window-close-symbolic", "Close (Ctrl+W)");
        let plate = gtk::Box::new(gtk::Orientation::Horizontal, 7);
        plate.add_css_class("tab");
        plate.append(&icon);
        plate.append(&label);
        plate.append(&close);
        close.connect_clicked(clone!(#[weak(rename_to = this)] self, #[weak] view, move |_| this.close_view(&view)));
        let click = gtk::GestureClick::builder().button(0).build();
        click.connect_released(clone!(#[weak(rename_to = this)] self, #[weak] view, move |click, _, _, _| {
            match click.current_button() {
                1 => this.select_view(&view),
                2 => this.close_view(&view),
                _ => {}
            }
        }));
        plate.add_controller(click);

        let tab = Rc::new(Tab { view, content, shielded: Default::default(), waiting: Default::default(), failed: Default::default(), showing_error: Default::default(), plate, icon, label });
        let at = at.min(self.tabs.borrow().len());
        let before = at.checked_sub(1).map(|i| self.tabs.borrow()[i].plate.clone());
        self.strip.insert_child_after(&tab.plate, before.as_ref());
        self.tabs.borrow_mut().insert(at, tab.clone());
        if at <= self.current.get() && self.tabs.borrow().len() > 1 {
            self.current.set(self.current.get() + 1);
        }
        self.stack.add_child(&tab.view);
        self.shield_tab(&tab, "");
        self.wire_view(&tab);
        tab
    }

    fn select_view(self: &Rc<Self>, view: &webkit::WebView) {
        if let Some(i) = self.position(view) {
            self.select(i);
        }
    }

    fn select(self: &Rc<Self>, index: usize) {
        self.current.set(index);
        let Some(tab) = self.tab() else { return };
        self.close_find();
        for (i, t) in self.tabs.borrow().iter().enumerate() {
            if i == index { t.plate.add_css_class("active") } else { t.plate.remove_css_class("active") }
        }
        self.stack.set_visible_child(&tab.view);
        let waiting = tab.waiting.take();
        if let Some(url) = waiting {
            tab.view.load_uri(&url);
        }
        self.hide_drop();
        self.hover.set_visible(false);
        self.show_address(true);
        self.update_bar();
        self.save_session();
        // Bring the plate into view once it has a size.
        glib::idle_add_local_once(clone!(#[weak(rename_to = this)] self, #[weak(rename_to = plate)] tab.plate, move || {
            if let Some(area) = plate.compute_bounds(&this.strip) {
                this.scroller.hadjustment().clamp_page(area.x() as f64, (area.x() + area.width()) as f64);
            }
        }));
    }

    fn close_view(self: &Rc<Self>, view: &webkit::WebView) {
        let Some(index) = self.position(view) else { return };
        let tab = self.tabs.borrow_mut().remove(index);
        self.drop_question(view);
        let uri = tab.uri();
        if nav::is_web(&uri) {
            self.closed.borrow_mut().push(uri);
        }
        self.strip.remove(&tab.plate);
        self.stack.remove(&tab.view);
        let (current, left) = (self.current.get(), self.tabs.borrow().len());
        if left == 0 {
            self.window.close();
        } else if index < current {
            self.current.set(current - 1);
            self.save_session();
        } else if index == current {
            self.select(current.min(left - 1));
        } else {
            self.save_session();
        }
    }

    fn move_tab(self: &Rc<Self>, step: isize) {
        let from = self.current.get();
        let Some(to) = from.checked_add_signed(step).filter(|&t| t < self.tabs.borrow().len()) else { return };
        self.tabs.borrow_mut().swap(from, to);
        let before = to.checked_sub(1).map(|i| self.tabs.borrow()[i].plate.clone());
        let plate = self.tabs.borrow()[to].plate.clone();
        self.strip.reorder_child_after(&plate, before.as_ref());
        self.current.set(to);
        self.save_session();
    }

    // ---- what a page does

    fn wire_view(self: &Rc<Self>, tab: &Rc<Tab>) {
        let view = &tab.view;
        view.connect_title_notify(clone!(#[weak(rename_to = this)] self, #[weak] tab, move |view| {
            let title = view.title().filter(|t| !t.is_empty());
            let uri = view.uri().unwrap_or_default();
            tab.label.set_text(title.as_deref().unwrap_or(&uri));
            tab.plate.set_tooltip_text(title.as_deref());
            if let (false, false, Some(title), true) = (this.private, tab.showing_error.get(), &title, nav::is_web(&uri)) {
                report(this.shared.store.set_title(&uri, title));
            }
            if this.is_current(view) {
                this.update_bar();
            }
        }));
        view.connect_favicon_notify(clone!(#[weak] tab, move |view| {
            let icon = view.favicon();
            tab.icon.set_visible(icon.is_some());
            tab.icon.set_paintable(icon.as_ref());
        }));
        view.connect_uri_notify(clone!(#[weak(rename_to = this)] self, move |view| {
            if this.is_current(view) {
                this.show_address(false);
                this.update_bar();
            }
            this.save_session();
        }));
        view.connect_estimated_load_progress_notify(clone!(#[weak(rename_to = this)] self, move |view| {
            if this.is_current(view) {
                this.progress.set_fraction(view.estimated_load_progress());
            }
        }));
        view.connect_is_loading_notify(clone!(#[weak(rename_to = this)] self, #[weak] tab, move |view| {
            if view.is_loading() { tab.plate.add_css_class("busy") } else { tab.plate.remove_css_class("busy") }
            if this.is_current(view) {
                this.update_bar();
            }
        }));
        view.connect_load_changed(clone!(#[weak(rename_to = this)] self, #[weak] tab, move |view, event| {
            let uri = view.uri().unwrap_or_default();
            match event {
                webkit::LoadEvent::Started | webkit::LoadEvent::Redirected => {
                    this.drop_question(view);
                    if this.is_current(view) {
                        this.hover.set_visible(false);
                    }
                    this.shield_tab(&tab, &nav::host(&uri));
                }
                webkit::LoadEvent::Committed => {
                    tab.showing_error.set(tab.failed.take());
                    let error = tab.showing_error.get();
                    let page = if !error && (nav::is_web(&uri) || uri.starts_with("file:")) { gdk::RGBA::WHITE } else { gdk::RGBA::new(0.031, 0.024, 0.027, 1.0) };
                    view.set_background_color(&page);
                    if !this.private && !error && nav::is_web(&uri) {
                        report(this.shared.store.visit(&uri));
                    }
                }
                _ => {}
            }
        }));
        view.connect_load_failed(clone!(#[weak] tab, #[upgrade_or] false, move |view, _, uri, error| {
            let ours = error.matches(webkit::NetworkError::Cancelled)
                || error.matches(webkit::PolicyError::FrameLoadInterruptedByPolicyChange)
                || error.matches(webkit::MediaError::Load);
            if !ours {
                tab.failed.set(true);
                view.load_alternate_html(&pages::error("This page did not load", error.message(), uri, !error.matches(gio::ResolverError::NotFound)), uri, None);
            }
            true
        }));
        view.connect_load_failed_with_tls_errors(clone!(#[weak] tab, #[upgrade_or] false, move |view, uri, _, _| {
            tab.failed.set(true);
            let detail = "The site's security certificate is not valid, so someone could be impersonating it. Carrier stopped before sending anything.";
            view.load_alternate_html(&pages::error("This connection is not secure", detail, uri, false), uri, None);
            true
        }));
        view.connect_web_process_terminated(clone!(#[weak] tab, move |view, reason| {
            if reason == webkit::WebProcessTerminationReason::TerminatedByApi {
                return;
            }
            let uri = view.uri().unwrap_or_default();
            tab.failed.set(true);
            view.load_alternate_html(&pages::error("This page crashed", "Reload to try it again.", &uri, false), &uri, None);
        }));
        view.connect_create(clone!(#[weak(rename_to = this)] self, #[upgrade_or] None, move |view, _| {
            let at = this.position(view).map_or(usize::MAX, |i| i + 1);
            let tab = this.add_tab(Some(view), at);
            this.select_view(&tab.view);
            Some(tab.view.clone().upcast())
        }));
        view.connect_close(clone!(#[weak(rename_to = this)] self, move |view| this.close_view(view)));
        view.connect_decide_policy(clone!(#[weak(rename_to = this)] self, #[upgrade_or] false, move |view, decision, kind| {
            match kind {
                webkit::PolicyDecisionType::NavigationAction => {
                    let Some(action) = decision.downcast_ref::<webkit::NavigationPolicyDecision>().and_then(|d| d.navigation_action()) else { return false };
                    let ctrl = action.modifiers() & gdk::ModifierType::CONTROL_MASK.bits() != 0;
                    let aside = action.mouse_button() == 2 || (ctrl && action.mouse_button() == 1);
                    let uri = action.request().and_then(|r| r.uri()).unwrap_or_default();
                    // Only web links: a site must not reach our own pages this way.
                    let allowed = nav::is_web(&uri) || view.uri().is_some_and(|u| u.starts_with("file:") && uri.starts_with("file:"));
                    if aside && action.navigation_type() == webkit::NavigationType::LinkClicked && allowed {
                        let at = this.position(view).map_or(usize::MAX, |i| i + 1);
                        this.add_tab(None, at).view.load_uri(&uri);
                        this.save_session();
                        decision.ignore();
                        return true;
                    }
                    false
                }
                webkit::PolicyDecisionType::Response => {
                    let unsupported = decision.downcast_ref::<webkit::ResponsePolicyDecision>().is_some_and(|d| !d.is_mime_type_supported());
                    if unsupported {
                        decision.download();
                    }
                    unsupported
                }
                _ => false,
            }
        }));
        view.connect_permission_request(clone!(#[weak(rename_to = this)] self, #[upgrade_or] false, move |view, request| {
            this.question(view, request);
            true
        }));
        view.connect_mouse_target_changed(clone!(#[weak(rename_to = this)] self, move |view, hit, _| {
            if this.is_current(view) {
                let link = hit.link_uri();
                this.hover.set_visible(link.is_some());
                this.hover.set_text(link.as_deref().unwrap_or(""));
            }
        }));
        view.connect_enter_fullscreen(clone!(#[weak(rename_to = this)] self, #[upgrade_or] false, move |_| {
            this.chrome.set_visible(false);
            this.downloads.set_visible(false);
            this.hover.set_visible(false);
            false
        }));
        view.connect_leave_fullscreen(clone!(#[weak(rename_to = this)] self, #[upgrade_or] false, move |_| {
            this.chrome.set_visible(true);
            this.downloads.set_visible(this.downloads.first_child().is_some());
            false
        }));
        let finder = view.find_controller();
        if let Some(finder) = finder {
            finder.connect_counted_matches(clone!(#[weak(rename_to = this)] self, move |_, n| {
                this.find_count.set_text(&match n {
                    0 => "No matches".into(),
                    1 => "1 match".into(),
                    n if n >= 1000 => "1000+ matches".into(),
                    n => format!("{n} matches"),
                });
            }));
        }
    }

    // ---- ad blocking

    fn shield_tab(&self, tab: &Tab, host: &str) {
        let on = self.shared.store.shielded(host);
        if tab.shielded.replace(Some(on)) != Some(on) {
            self.shared.shield.apply(&tab.content, on);
        }
    }

    /// Called when a filter list was loaded or renewed.
    pub fn refresh_shields(&self) {
        for tab in self.tabs.borrow().iter() {
            tab.shielded.set(None);
            self.shield_tab(tab, &nav::host(&tab.uri()));
        }
        self.update_bar();
    }

    // ---- permissions

    fn question(self: &Rc<Self>, view: &webkit::WebView, request: &webkit::PermissionRequest) {
        let what = if let Some(media) = request.downcast_ref::<webkit::UserMediaPermissionRequest>() {
            match (media.is_for_audio_device(), media.is_for_video_device()) {
                (true, true) => "use your camera and microphone",
                (_, true) => "use your camera",
                (true, _) => "use your microphone",
                _ => "record your screen",
            }
        } else if request.is::<webkit::GeolocationPermissionRequest>() {
            "know your location"
        } else if request.is::<webkit::NotificationPermissionRequest>() {
            "send you notifications"
        } else if request.is::<webkit::ClipboardPermissionRequest>() {
            "read your clipboard"
        } else if request.is::<webkit::PointerLockPermissionRequest>() {
            "take over your mouse pointer"
        } else if request.is::<webkit::MediaKeySystemPermissionRequest>() {
            "play protected media"
        } else if request.is::<webkit::WebsiteDataAccessPermissionRequest>() {
            "let an embedded site use its cookies here"
        } else {
            // Device lists and anything new: refuse until there is a clear question to ask.
            request.deny();
            return;
        };
        if !self.is_current(view) || self.asking.borrow().is_some() {
            request.deny();
            return;
        }
        while let Some(child) = self.ask.first_child() {
            self.ask.remove(&child);
        }
        let host = nav::host(&view.uri().unwrap_or_default());
        let label = gtk::Label::builder()
            .label(format!("{} wants to {what}.", if host.is_empty() { "This page" } else { &host }))
            .hexpand(true)
            .xalign(0.0)
            .ellipsize(pango::EllipsizeMode::Start)
            .build();
        self.ask.append(&label);
        for (name, allow) in [("Block", false), ("Allow", true)] {
            let choice = gtk::Button::with_label(name);
            choice.connect_clicked(clone!(#[weak(rename_to = this)] self, move |_| this.answer(allow)));
            self.ask.append(&choice);
        }
        self.asking.replace(Some((view.clone(), request.clone())));
        self.ask.set_visible(true);
    }

    fn answer(&self, allow: bool) {
        self.ask.set_visible(false);
        let asked = self.asking.take();
        if let Some((_, request)) = asked {
            if allow { request.allow() } else { request.deny() }
        }
    }

    /// The page that asked is going away.
    fn drop_question(&self, view: &webkit::WebView) {
        let theirs = self.asking.borrow().as_ref().is_some_and(|(v, _)| v == view);
        if theirs {
            self.answer(false);
        }
    }

    // ---- the bar

    fn update_bar(&self) {
        let Some(tab) = self.tab() else { return };
        let (view, uri) = (&tab.view, tab.uri());
        let host = nav::host(&uri);
        self.back.set_sensitive(view.can_go_back());
        self.forward.set_sensitive(view.can_go_forward());
        let loading = view.is_loading();
        self.reload.set_icon_name(if loading { "process-stop-symbolic" } else { "view-refresh-symbolic" });
        self.reload.set_tooltip_text(Some(if loading { "Stop (Esc)" } else { "Reload (Ctrl+R)" }));
        self.progress.set_visible(loading);
        self.progress.set_fraction(view.estimated_load_progress());

        let kept = self.shared.store.is_bookmarked(&uri);
        self.star.set_sensitive(nav::is_web(&uri));
        let on = self.shared.store.shielded(&host);
        let ready = self.shared.shield.ready();
        self.shield.set_sensitive(!host.is_empty());
        self.shield.set_tooltip_text(Some(match (on, ready) {
            (true, true) => "Ads and trackers are blocked here. Click to allow them.",
            (true, false) => "The blocking lists are still being downloaded.",
            _ => "Ads and trackers are allowed here. Click to block them.",
        }));
        for (widget, lit) in [(&self.star, kept), (&self.shield, on && ready && !host.is_empty())] {
            if lit { widget.add_css_class("on") } else { widget.remove_css_class("on") }
        }
        let title = view.title().filter(|t| !t.is_empty());
        self.window.set_title(Some(&match title {
            Some(title) => format!("{title} - Carrier"),
            None => "Carrier".into(),
        }));
    }

    fn typing(&self) -> bool {
        self.address.state_flags().contains(gtk::StateFlags::FOCUS_WITHIN)
    }

    fn show_address(&self, force: bool) {
        if self.typing() && !force {
            return;
        }
        let uri = self.tab().map(|t| t.uri()).unwrap_or_default();
        let blank = uri == self.home() || uri == "about:blank";
        self.set_address(if blank { "" } else { &uri });
    }

    fn set_address(&self, text: &str) {
        self.quiet.set(true);
        self.address.set_text(text);
        self.quiet.set(false);
    }

    fn wire_address(self: &Rc<Self>) {
        self.address.connect_changed(clone!(#[weak(rename_to = this)] self, move |entry| {
            if this.quiet.get() {
                return;
            }
            let text = entry.text();
            this.suggest(&text);
            // The start page answers every key with a pair of tones.
            if let (Some(tab), Some(last)) = (this.tab(), text.chars().last())
                && tab.uri() == "carrier://home"
            {
                let script = format!("window.tone && tone({})", last as u32);
                tab.view.evaluate_javascript(&script, None, None, gio::Cancellable::NONE, |_| {});
            }
        }));
        self.address.connect_activate(clone!(#[weak(rename_to = this)] self, move |entry| {
            if let Some(row) = this.drop.selected_row().filter(|_| this.drop_scroll.is_visible()) {
                this.pick(row.index() as usize);
            } else if !entry.text().trim().is_empty() && !entry.text().starts_with('>') {
                this.go(&nav::resolve(&entry.text(), &this.shared.config.search));
            }
        }));
        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(clone!(#[weak(rename_to = this)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, key, _, _| {
            let step = match key {
                gdk::Key::Down => 1,
                gdk::Key::Up => -1,
                _ => return glib::Propagation::Proceed,
            };
            let count = this.picks.borrow().len() as i32;
            if this.drop_scroll.is_visible() && count > 0 {
                let at = this.drop.selected_row().map_or(if step > 0 { -1 } else { count }, |r| r.index());
                let row = this.drop.row_at_index((at + step).rem_euclid(count));
                this.drop.select_row(row.as_ref());
                if let Some(area) = row.and_then(|r| r.compute_bounds(&this.drop)) {
                    this.drop_scroll.vadjustment().clamp_page(area.y() as f64, (area.y() + area.height()) as f64);
                }
            }
            glib::Propagation::Stop
        }));
        self.address.add_controller(keys);
        let focus = gtk::EventControllerFocus::new();
        focus.connect_leave(clone!(#[weak(rename_to = this)] self, move |_| {
            // A click on a suggestion takes the focus first; let it land.
            glib::timeout_add_local_once(Duration::from_millis(150), move || {
                if !this.typing() {
                    this.hide_drop();
                    this.show_address(false);
                }
            });
        }));
        self.address.add_controller(focus);
        self.drop.connect_row_activated(clone!(#[weak(rename_to = this)] self, move |_, row| this.pick(row.index() as usize)));
    }

    fn hide_drop(&self) {
        self.drop_scroll.set_visible(false);
        self.picks.borrow_mut().clear();
    }

    fn suggest(self: &Rc<Self>, text: &str) {
        let mut found: Vec<(Pick, String, String)> = vec![];
        let words: Vec<String> = text.trim_start_matches('>').split_whitespace().map(str::to_lowercase).collect();
        let matches = |s: &str| {
            let s = s.to_lowercase();
            words.iter().all(|w| s.contains(w))
        };
        let commands = text.starts_with('>');
        if commands {
            for &(cmd, name, keys) in COMMANDS {
                if matches(name) {
                    found.push((Pick::Run(cmd), name.into(), keys.into()));
                }
            }
        } else if !words.is_empty() {
            for (i, tab) in self.tabs.borrow().iter().enumerate() {
                let (uri, title) = (tab.uri(), tab.label.text());
                if i != self.current.get() && nav::is_web(&uri) && found.len() < 3 && matches(&format!("{uri} {title}")) {
                    found.push((Pick::Switch(tab.view.clone()), title.into(), "Open tab".into()));
                }
            }
            for link in self.shared.store.suggest(text, 8).unwrap_or_default() {
                let title = if link.title.is_empty() { link.url.clone() } else { link.title };
                found.push((Pick::Go(link.url.clone()), title, link.url));
            }
        }
        self.drop.remove_all();
        for (_, title, sub) in &found {
            let line = gtk::Box::new(gtk::Orientation::Horizontal, 18);
            let title = gtk::Label::builder().label(title).ellipsize(pango::EllipsizeMode::End).xalign(0.0).hexpand(true).build();
            let sub = gtk::Label::builder().label(sub).ellipsize(pango::EllipsizeMode::End).max_width_chars(60).build();
            sub.add_css_class("sub");
            line.append(&title);
            line.append(&sub);
            let row = gtk::ListBoxRow::builder().child(&line).focusable(false).build();
            self.drop.append(&row);
        }
        self.drop_scroll.set_visible(!found.is_empty());
        self.drop_scroll.vadjustment().set_value(0.0);
        self.picks.replace(found.into_iter().map(|f| f.0).collect());
        let first = if commands { self.drop.row_at_index(0) } else { None };
        self.drop.select_row(first.as_ref());
    }

    fn pick(self: &Rc<Self>, index: usize) {
        if index >= self.picks.borrow().len() {
            return;
        }
        let pick = self.picks.borrow_mut().swap_remove(index);
        self.hide_drop();
        match pick {
            Pick::Go(url) => self.go(&url),
            Pick::Switch(view) => {
                self.select_view(&view);
                view.grab_focus();
            }
            Pick::Run(cmd) => {
                self.show_address(true);
                if let Some(tab) = self.tab() {
                    tab.view.grab_focus();
                }
                self.run(cmd);
            }
        }
    }

    fn go(&self, url: &str) {
        self.hide_drop();
        if let Some(tab) = self.tab() {
            tab.view.grab_focus();
            tab.view.load_uri(url);
            self.set_address(url);
        }
    }

    // ---- find in page

    fn wire_find(self: &Rc<Self>) {
        self.find_entry.connect_changed(clone!(#[weak(rename_to = this)] self, move |entry| {
            let Some(finder) = this.tab().and_then(|t| t.view.find_controller()) else { return };
            let text = entry.text();
            if text.is_empty() {
                finder.search_finish();
                this.find_count.set_text("");
                return;
            }
            let options = (webkit::FindOptions::CASE_INSENSITIVE | webkit::FindOptions::WRAP_AROUND).bits();
            finder.count_matches(&text, options, 1000);
            finder.search(&text, options, 1000);
        }));
        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(clone!(#[weak(rename_to = this)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, key, _, state| {
            if !matches!(key, gdk::Key::Return | gdk::Key::KP_Enter) {
                return glib::Propagation::Proceed;
            }
            this.find_step(!state.contains(gdk::ModifierType::SHIFT_MASK));
            glib::Propagation::Stop
        }));
        self.find_entry.add_controller(keys);
    }

    fn find_step(&self, forward: bool) {
        if let Some(finder) = self.tab().and_then(|t| t.view.find_controller()) {
            if forward { finder.search_next() } else { finder.search_previous() }
        }
    }

    fn close_find(&self) {
        if !self.find.is_visible() {
            return;
        }
        self.find.set_visible(false);
        for tab in self.tabs.borrow().iter() {
            if let Some(finder) = tab.view.find_controller() {
                finder.search_finish();
            }
        }
        if let Some(tab) = self.tab() {
            tab.view.grab_focus();
        }
    }

    // ---- downloads

    fn wire_downloads(self: &Rc<Self>) {
        let handler = self.session.connect_download_started(clone!(#[weak(rename_to = this)] self, move |_, download| {
            // Normal windows share a session: the one that asked shows it, or else the first.
            let owner = download.web_view().filter(|v| this.shared.windows.borrow().iter().any(|w| w.position(v).is_some()));
            let mine = match owner {
                Some(view) => this.position(&view).is_some(),
                None => this.shared.windows.borrow().iter().find(|w| w.private == this.private).is_some_and(|w| Rc::ptr_eq(w, &this)),
            };
            if mine {
                this.download(download);
            }
        }));
        let session = self.session.clone();
        let handler = Cell::new(Some(handler));
        self.window.connect_destroy(move |_| {
            if let Some(id) = handler.take() {
                session.disconnect(id);
            }
        });
    }

    fn download(self: &Rc<Self>, download: &webkit::Download) {
        self.running.borrow_mut().push(download.clone());
        let label = gtk::Label::builder().label("Starting download").ellipsize(pango::EllipsizeMode::Middle).max_width_chars(44).build();
        let show = gtk::Button::builder().child(&label).tooltip_text("Show in folder").build();
        let close = button("window-close-symbolic", "Cancel or dismiss");
        let item = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        item.append(&show);
        item.append(&close);
        self.downloads.append(&item);
        self.downloads.set_visible(true);

        let name = Rc::new(RefCell::new(String::from("Download")));
        let failed = Rc::new(Cell::new(false));
        download.connect_decide_destination(clone!(#[strong] name, move |download, suggested| {
            let folder = glib::user_special_dir(glib::UserDirectory::Downloads).unwrap_or_else(|| glib::home_dir().join("Downloads"));
            if let Err(e) = std::fs::create_dir_all(&folder) {
                eprintln!("carrier: cannot create {}: {e}", folder.display());
            }
            let path = free_path(&folder, &nav::file_name(suggested));
            name.replace(path.file_name().unwrap_or_default().to_string_lossy().into_owned());
            download.set_destination(&path.to_string_lossy());
            true
        }));
        download.connect_received_data(clone!(#[weak] label, #[strong] name, move |download, _| {
            let known = download.response().is_some_and(|r| r.content_length() > 0);
            let done = if known {
                format!("{:.0}%", download.estimated_progress() * 100.0)
            } else {
                glib::format_size(download.received_data_length()).to_string()
            };
            let text = format!("{}  {done}", name.borrow());
            if label.text() != text {
                label.set_text(&text);
            }
        }));
        download.connect_failed(clone!(#[weak] label, #[strong] name, #[strong] failed, move |_, error| {
            failed.set(true);
            label.set_text(&format!("{}  {}", name.borrow(), if error.matches(webkit::DownloadError::CancelledByUser) { "cancelled" } else { "failed" }));
            label.set_tooltip_text(Some(error.message()));
        }));
        download.connect_finished(clone!(#[weak(rename_to = this)] self, #[weak] label, #[strong] name, #[strong] failed, move |download| {
            this.running.borrow_mut().retain(|d| d != download);
            if !failed.get() {
                label.set_text(&format!("{}  done", name.borrow()));
            }
        }));
        show.connect_clicked(clone!(#[weak(rename_to = this)] self, #[weak] download, move |_| {
            // The folder, never the file: opening a download should be a deliberate step.
            if let Some(path) = download.destination() {
                let launcher = gtk::FileLauncher::new(Some(&gio::File::for_path(path)));
                launcher.open_containing_folder(Some(&this.window), gio::Cancellable::NONE, |result| {
                    if let Err(e) = result {
                        eprintln!("carrier: cannot show the folder: {e}");
                    }
                });
            }
        }));
        close.connect_clicked(clone!(#[weak(rename_to = this)] self, #[weak] item, #[strong] download, move |_| {
            if this.running.borrow().contains(&download) {
                download.cancel();
            } else {
                this.downloads.remove(&item);
                this.downloads.set_visible(this.downloads.first_child().is_some());
            }
        }));
    }

    // ---- commands

    fn wire_keys(self: &Rc<Self>) {
        let keys = gtk::EventControllerKey::new();
        keys.set_propagation_phase(gtk::PropagationPhase::Capture);
        keys.connect_key_pressed(clone!(#[weak(rename_to = this)] self, #[upgrade_or] glib::Propagation::Proceed, move |_, key, _, state| {
            if key == gdk::Key::Escape {
                return if this.escape() { glib::Propagation::Stop } else { glib::Propagation::Proceed };
            }
            let mods = state & (gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::SHIFT_MASK | gdk::ModifierType::ALT_MASK);
            if let (gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::ALT_MASK, Some(n @ '1'..='9')) = (mods, key.to_unicode()) {
                let last = this.tabs.borrow().len() - 1;
                let n = n as usize - '1' as usize;
                this.select(if n == 8 { last } else { n.min(last) });
                return glib::Propagation::Stop;
            }
            match shortcut(key, state) {
                Some(cmd) => {
                    this.run(cmd);
                    glib::Propagation::Stop
                }
                None => glib::Propagation::Proceed,
            }
        }));
        self.window.add_controller(keys);
    }

    fn escape(&self) -> bool {
        if self.typing() {
            self.hide_drop();
            self.show_address(true);
            if let Some(tab) = self.tab() {
                tab.view.grab_focus();
            }
            true
        } else if self.find.is_visible() {
            self.close_find();
            true
        } else {
            // The page may want the key as well.
            if let Some(tab) = self.tab().filter(|t| t.view.is_loading()) {
                tab.view.stop_loading();
            }
            false
        }
    }

    pub fn run(self: &Rc<Self>, cmd: Cmd) {
        let Some(tab) = self.tab() else {
            if cmd == Cmd::NewTab {
                let tab = self.add_tab(None, 0);
                tab.view.load_uri(self.home());
                self.select(0);
                self.address.grab_focus();
            }
            return;
        };
        let (view, count) = (&tab.view, self.tabs.borrow().len());
        match cmd {
            Cmd::NewTab => {
                let tab = self.add_tab(None, usize::MAX);
                tab.view.load_uri(self.home());
                self.select_view(&tab.view);
                self.address.grab_focus();
            }
            Cmd::CloseTab => self.close_view(view),
            Cmd::ReopenTab => {
                let url = self.closed.borrow_mut().pop();
                if let Some(url) = url {
                    self.open(&url);
                }
            }
            Cmd::NextTab => self.select((self.current.get() + 1) % count),
            Cmd::PrevTab => self.select((self.current.get() + count - 1) % count),
            Cmd::TabLeft => self.move_tab(-1),
            Cmd::TabRight => self.move_tab(1),
            Cmd::Address => {
                self.show_address(true);
                self.address.grab_focus();
                self.address.select_region(0, -1);
            }
            Cmd::Commands => {
                self.address.grab_focus();
                self.set_address("");
                self.address.set_text(">");
                self.address.set_position(-1);
            }
            Cmd::Back => view.go_back(),
            Cmd::Forward => view.go_forward(),
            Cmd::Reload => view.reload(),
            Cmd::HardReload => view.reload_bypass_cache(),
            Cmd::Stop => view.stop_loading(),
            Cmd::Home => self.go(self.home()),
            Cmd::Find => {
                self.find.set_visible(true);
                self.find_entry.grab_focus();
                self.find_entry.select_region(0, -1);
                self.find_entry.emit_by_name::<()>("changed", &[]);
            }
            Cmd::Bookmark => {
                let uri = tab.uri();
                if nav::is_web(&uri) {
                    let title = view.title().filter(|t| !t.is_empty()).map_or(uri.clone(), |t| t.to_string());
                    report(self.shared.store.toggle_bookmark(&uri, &title).map(|_| ()));
                    self.update_bar();
                }
            }
            Cmd::Bookmarks => self.open("carrier://bookmarks"),
            Cmd::History => self.open("carrier://history"),
            Cmd::ZoomIn => view.set_zoom_level((view.zoom_level() * 1.1).min(5.0)),
            Cmd::ZoomOut => view.set_zoom_level((view.zoom_level() / 1.1).max(0.3)),
            Cmd::ZoomReset => view.set_zoom_level(1.0),
            Cmd::Fullscreen => self.window.set_fullscreened(!self.window.is_fullscreen()),
            Cmd::Print => drop(webkit::PrintOperation::new(view).run_dialog(Some(&self.window))),
            Cmd::Inspector => {
                if let Some(inspector) = view.inspector() {
                    inspector.show();
                }
            }
            Cmd::Mute => view.set_is_muted(!view.is_muted()),
            Cmd::Shield => {
                let host = nav::host(&tab.uri());
                if !host.is_empty() {
                    report(self.shared.store.toggle_shield(&host));
                    self.shared.windows.borrow().iter().for_each(|w| w.refresh_shields());
                    view.reload();
                }
            }
            Cmd::NewWindow => Self::launch(&self.app, &self.shared, false, vec![self.shared.config.home.clone()]),
            Cmd::PrivateWindow => Self::launch(&self.app, &self.shared, true, vec![]),
            Cmd::ClearHistory => {
                report(self.shared.store.clear_history());
                self.closed.borrow_mut().clear();
                if tab.uri().starts_with("carrier://") {
                    view.reload();
                }
            }
            Cmd::ClearSiteData => {
                if let Some(manager) = self.session.website_data_manager() {
                    manager.clear(webkit::WebsiteDataTypes::ALL, glib::TimeSpan::from_seconds(0), gio::Cancellable::NONE, |result| {
                        if let Err(e) = result {
                            eprintln!("carrier: site data was not cleared: {e}");
                        }
                    });
                }
            }
            Cmd::Quit => {
                let windows = self.shared.windows.borrow().clone();
                windows.iter().for_each(|w| w.window.close());
            }
        }
    }

    // ---- closing and saving

    fn save_now(&self) {
        if self.private {
            return;
        }
        // One window owns the saved tabs, or two would overwrite each other.
        let owner = self.shared.windows.borrow().iter().find(|w| !w.private).is_some_and(|w| std::ptr::eq(&**w, self));
        if !owner {
            return;
        }
        let (mut urls, mut current) = (vec![], 0);
        for (i, tab) in self.tabs.borrow().iter().enumerate() {
            let uri = tab.uri();
            if i == self.current.get() {
                current = urls.len();
            }
            if nav::is_web(&uri) || uri.starts_with("file:") {
                urls.push(uri);
            }
        }
        report(self.shared.store.save_session(&urls, current));
    }

    fn save_session(self: &Rc<Self>) {
        if self.save_queued.replace(true) {
            return;
        }
        glib::timeout_add_local_once(Duration::from_millis(800), clone!(#[weak(rename_to = this)] self, move || {
            // A closed window has already saved, and has no tabs left.
            if this.save_queued.replace(false) && !this.tabs.borrow().is_empty() {
                this.save_now();
            }
        }));
    }

    fn shut(&self) {
        self.save_now();
        self.answer(false);
        for download in self.running.take() {
            download.cancel();
        }
        for tab in self.tabs.take() {
            self.stack.remove(&tab.view);
        }
        self.shared.windows.borrow_mut().retain(|w| !std::ptr::eq(&**w, self));
    }
}

fn report(result: rusqlite::Result<()>) {
    if let Err(e) = result {
        eprintln!("carrier: could not save: {e}");
    }
}

fn free_path(folder: &Path, name: &str) -> PathBuf {
    let (stem, ending) = match name.rsplit_once('.') {
        Some((s, e)) if !s.is_empty() => (s, format!(".{e}")),
        _ => (name, String::new()),
    };
    (1..)
        .map(|n| if n == 1 { folder.join(name) } else { folder.join(format!("{stem} ({n}){ending}")) })
        .find(|p| !p.exists())
        .unwrap_or_else(|| folder.join(name))
}
