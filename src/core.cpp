#include "core.h"
#include "portable.h"
#include <QVersionNumber>
#include "apps.h"
#include "backup.h"
#include "finder.h"
#include "vault.h"
#include "nav.h"
#include "pages.h"
#include "shield.h"
#include "store.h"
#include "theme.h"
#include <QClipboard>
#include <QCryptographicHash>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDebug>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkReply>
#include <QProcess>
#include <QQmlEngine>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QMimeData>
#include <QUrlQuery>
#include <QUuid>
#include <QJSEngine>
#include <QWebEngineCookieStore>
#include <QWebEnginePermission>

using namespace Qt::StringLiterals;

static const QString DESKTOP_FILE = u"dev.asheron.Web.desktop"_s;

const QString Core::OWN_SEARCH = u"asheron://search/?q=%s"_s;

static QVariantMap defaults()
{
    return {
        {u"search"_s, u"https://search.brave.com/search?q=%s"_s},
        {u"home"_s, u"asheron://home"_s},
        {u"restore"_s, true},        // open last time's tabs
        {u"bookmarkBar"_s, true},
        {u"homeButton"_s, false},
        {u"suggestions"_s, false},   // send what is typed to the search engine for suggestions
        {u"shield"_s, true},
        {u"popups"_s, true},         // block windows nobody asked for
        {u"youtube"_s, true},        // take the ads out of YouTube
        {u"passwords"_s, true},      // offer to save and fill in logins
        {u"translateTo"_s, QLocale::languageToString(QLocale::system().language() == QLocale::C ? QLocale::English : QLocale::system().language())},
        {u"backup"_s, true},
        {u"updates"_s, true},        // look for a newer ready-made download; a normal install never does
        {u"backupFolder"_s, QString()}, // empty = Documents/AsheronWeb backups
        {u"sleepTabs"_s, true},      // free the memory of tabs not used for a while
        {u"forceDark"_s, false},
        {u"claude"_s, true},         // the Claude panel
        {u"claudeModel"_s, u"opus"_s},
        {u"claudeKeep"_s, true},     // chats, except in private windows
        {u"downloads"_s, QString()}, // empty = the system's download folder
    };
}

const QList<QPair<QString, QString>> &Core::searchEngines()
{
    static const QList<QPair<QString, QString>> list{
        {u"Brave Search"_s, u"https://search.brave.com/search?q=%s"_s},
        {u"Asheron"_s, OWN_SEARCH},
        {u"DuckDuckGo"_s, u"https://duckduckgo.com/?q=%s"_s},
        {u"Google"_s, u"https://www.google.com/search?q=%s"_s},
        {u"Bing"_s, u"https://www.bing.com/search?q=%s"_s},
        {u"Startpage"_s, u"https://www.startpage.com/sp/search?query=%s"_s},
    };
    return list;
}

Core::Core(const Folders &folders, Store *store, Shield *shield, Theme *theme, QObject *parent)
    : QObject(parent), m_folders(folders), m_store(store), m_shield(shield), m_theme(theme), m_finder(new Finder(folders.cache, this)),
      m_apps(new Apps(folders.menu, folders.data, folders.profile, this)), m_backup(nullptr), m_vault(new Vault(folders.profile, this)), m_settings(defaults())
{
    m_backup = new Backup(this, store, folders.backups);
    QFile file(folders.config + u"/config.json"_s);
    if (file.open(QIODevice::ReadOnly)) {
        const QVariantMap saved = QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
        for (auto i = saved.cbegin(); i != saved.cend(); ++i)
            if (m_settings.contains(i.key()) && m_settings[i.key()].typeId() == i.value().typeId())
                m_settings[i.key()] = i.value();
    }
    m_shield->setEnabled(m_settings[u"shield"_s].toBool());

    m_profile = new QQuickWebEngineProfile(u"asheronweb"_s, this);
    m_profile->setPersistentStoragePath(folders.data + u"/web"_s);
    m_profile->setCachePath(folders.cache + u"/web"_s);
    m_profile->setHttpCacheType(QQuickWebEngineProfile::DiskHttpCache);
    m_profile->setHttpCacheMaximumSize(512 << 20);
    m_profile->setPersistentCookiesPolicy(QQuickWebEngineProfile::AllowPersistentCookies);
    m_profile->setPersistentPermissionsPolicy(QQuickWebEngineProfile::PersistentPermissionsPolicy::StoreOnDisk);
    m_profile->setPushServiceEnabled(false);
    prepare(m_profile, false);
}

Core::~Core()
{
    delete m_private; // before the scheme handlers and the shield they use
    delete m_profile;
}

void Core::prepare(QQuickWebEngineProfile *profile, bool isPrivate)
{
    // Sites that see "QtWebEngine" often serve a reduced page, although this is an ordinary Chromium.
    QString agent = profile->httpUserAgent();
    agent.remove(QRegularExpression(u"\\s?QtWebEngine/\\S+"_s));
    profile->setHttpUserAgent(agent);
    QStringList languages;
    for (const QString &l : QLocale::system().uiLanguages())
        if (l != u"C" && !languages.contains(l))
            languages << l;
    if (!languages.isEmpty())
        profile->setHttpAcceptLanguage(languages.mid(0, 4).join(u','));
    profile->setUrlRequestInterceptor(m_shield);
    profile->installUrlSchemeHandler("asheron", new Pages(this, isPrivate, profile));
}

QQuickWebEngineProfile *Core::privateProfile()
{
    if (!m_private) {
        m_private = new QQuickWebEngineProfile(this); // without a name it is off the record
        m_private->setPersistentPermissionsPolicy(QQuickWebEngineProfile::PersistentPermissionsPolicy::StoreInMemory);
        prepare(m_private, true);
        QQmlEngine::setObjectOwnership(m_private, QQmlEngine::CppOwnership);
    }
    return m_private;
}

void Core::closePrivate()
{
    if (m_private)
        m_private->deleteLater();
    m_private = nullptr;
}

QString Core::version()
{
    return QStringLiteral(ASHERONWEB_VERSION);
}

bool Core::set(const QString &key, const QVariant &value)
{
    const auto old = m_settings.constFind(key);
    if (old == m_settings.constEnd() || old->typeId() != value.typeId())
        return false;
    if (key == u"search" && value != OWN_SEARCH && !(nav::isWeb(QUrl(value.toString())) && value.toString().contains(u"%s"_s)))
        return false;
    if (key == u"claudeModel" && !QStringList{u"opus"_s, u"sonnet"_s, u"haiku"_s}.contains(value.toString()))
        return false;
    if (key == u"translateTo" && std::none_of(languages().begin(), languages().end(), [&](const auto &l) { return l.first == value.toString(); }))
        return false;
    if ((key == u"downloads" || key == u"backupFolder") && !value.toString().isEmpty() && !QFileInfo(value.toString()).isDir())
        return false;
    if (*old == value)
        return true;
    m_settings[key] = value;
    m_shield->setEnabled(m_settings[u"shield"_s].toBool());
    save();
    emit settingsChanged();
    return true;
}

void Core::save()
{
    QSaveFile file(m_folders.config + u"/config.json"_s);
    if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(QJsonObject::fromVariantMap(m_settings)).toJson()) < 0 || !file.commit())
        qWarning() << "asheronweb: settings not saved:" << file.errorString();
}

QUrl Core::resolve(const QString &typed) const { return nav::resolve(typed, m_settings[u"search"_s].toString()); }
QUrl Core::searchUrl(const QString &query) const { return nav::searchUrl(query, m_settings[u"search"_s].toString()); }
QString Core::host(const QUrl &url) const { return nav::host(url); }
bool Core::isWeb(const QUrl &url) const { return nav::isWeb(url); }

QString Core::searchName() const
{
    const QString search = m_settings[u"search"_s].toString();
    for (const auto &[name, address] : searchEngines())
        if (address == search)
            return name;
    return nav::host(QUrl(search));
}

void Core::find(const QString &words, QJSValue then)
{
    m_finder->find(words, u"general"_s, 1, [this, then](const QVariantMap &found) mutable { then.call({qjsEngine(this)->toScriptValue(found)}); });
}

void Core::fetchSuggestions(const QString &text)
{
    if (m_asking)
        m_asking->abort();
    // Never what looks like an address: only searches go to the search engine before Enter is pressed.
    if (!m_settings[u"suggestions"_s].toBool() || text.size() < 2 || nav::resolve(text, u"https://x.invalid/?%s"_s).host() != u"x.invalid"
        || text.contains(u"://"_s))
        return;
    const bool google = searchName() == u"Google", brave = searchName() == u"Brave Search";
    QUrl url(google ? u"https://suggestqueries.google.com/complete/search"_s : brave ? u"https://search.brave.com/api/suggest"_s : u"https://duckduckgo.com/ac/"_s);
    QUrlQuery query{{u"q"_s, QString::fromLatin1(QUrl::toPercentEncoding(text))}};
    if (!brave)
        google ? query.addQueryItem(u"client"_s, u"firefox"_s) : query.addQueryItem(u"type"_s, u"list"_s);
    url.setQuery(query);
    QNetworkRequest request(url);
    request.setTransferTimeout(3000);
    m_asking = m_net.get(request);
    connect(m_asking, &QNetworkReply::finished, this, [this, text, reply = m_asking.data()] {
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError)
            return;
        QStringList found;
        for (const QJsonValue &v : QJsonDocument::fromJson(reply->read(1 << 18)).array().at(1).toArray())
            if (v.isString() && found.size() < 5 && v.toString().size() < 200)
                found << v.toString();
        emit suggestions(text, found);
    });
}

const QList<QPair<QString, QString>> &Core::languages()
{
    static const QList<QPair<QString, QString>> list{{u"English"_s, u"en"_s}, {u"Dutch"_s, u"nl"_s}, {u"German"_s, u"de"_s}, {u"French"_s, u"fr"_s}, {u"Spanish"_s, u"es"_s},
        {u"Italian"_s, u"it"_s}, {u"Portuguese"_s, u"pt"_s}, {u"Polish"_s, u"pl"_s}, {u"Swedish"_s, u"sv"_s}, {u"Danish"_s, u"da"_s}, {u"Turkish"_s, u"tr"_s}, {u"Ukrainian"_s, u"uk"_s},
        {u"Russian"_s, u"ru"_s}, {u"Arabic"_s, u"ar"_s}, {u"Hindi"_s, u"hi"_s}, {u"Japanese"_s, u"ja"_s}, {u"Korean"_s, u"ko"_s}, {u"Chinese"_s, u"zh"_s}};
    return list;
}

bool Core::foreign(const QString &code) const
{
    const QString own = m_settings[u"translateTo"_s].toString(), short_ = code.section(QRegularExpression(u"[-_]"_s), 0, 0).toLower();
    return short_.size() == 2 && std::none_of(languages().begin(), languages().end(), [&](const auto &l) { return l.first == own && l.second == short_; });
}

QString Core::origin(const QUrl &url) const
{
    if (!url.scheme().startsWith(u"http"))
        return {};
    const int usual = url.scheme() == u"https" ? 443 : 80;
    return url.scheme() + u"://"_s + url.host(QUrl::FullyEncoded) + (url.port() > 0 && url.port() != usual ? u':' + QString::number(url.port()) : QString());
}

QString Core::inject(const QString &name) const
{
    QFile file(u":/inject/"_s + name);
    return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
}

void Core::floatMini() const
{
    if (qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE"))
        return;
    QStringList rules;
    for (const char *what : {"float on", "pin on", "move (monitor_w-window_w-24) (monitor_h-window_h-70)", "no_initial_focus on"})
        rules << u"keyword windowrule match:class ^(dev\\.asheron\\.Web)$, match:title ^(Picture in picture)$, "_s + QString::fromLatin1(what);
    QProcess p;
    p.start(u"hyprctl"_s, {u"--batch"_s, rules.join(u" ; "_s)});
    p.waitForFinished(1000);
}

void Core::lookForUpdate()
{
    if (!Portable::on() || !m_settings[u"updates"_s].toBool() || !qEnvironmentVariableIsEmpty("ASHERONWEB_OFFLINE"))
        return;
    QNetworkRequest request(QUrl(u"https://api.github.com/repos/godspeed-dynamics/AsheronWeb/releases/latest"_s));
    request.setHeader(QNetworkRequest::UserAgentHeader, u"AsheronWeb"_s);
    request.setTransferTimeout(15000);
    QNetworkReply *reply = m_net.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        reply->deleteLater();
        const QString tag = QJsonDocument::fromJson(reply->readAll())[u"tag_name"_s].toString();
        const QString found = newer(tag, version());
        if (!found.isEmpty() && found != m_update) {
            m_update = found;
            emit updateChanged();
        }
    });
}

QString Core::newer(const QString &tag, const QString &than)
{
    const QVersionNumber v = QVersionNumber::fromString(tag.startsWith(u'v') ? tag.mid(1) : tag);
    return v > QVersionNumber::fromString(than) ? v.toString() : QString();
}

void Core::dress(const QUrl &app) const { QGuiApplication::setDesktopFileName(app.isEmpty() ? u"dev.asheron.Web"_s : Apps::id(app)); }

void Core::addApp(const QUrl &url, const QString &name, const QStringList &icons)
{
    m_apps->add(url, name, icons, [this, name](bool good) { emit notice(good ? name + u" is in the Start menu now"_s : u"The app could not be added"_s); });
}

void Core::chosen(const QString &what, const QUrl &file)
{
    const QString path = file.toLocalFile();
    if (what == u"downloads" || what == u"backups") {
        if (set(what == u"backups" ? u"backupFolder"_s : what, path))
            emit notice((what == u"backups" ? u"Backups now go to "_s : u"Downloads now go to "_s) + path);
    } else if (what == u"restore") {
        bool good;
        const QVariantList windows = m_backup->restore(path, &good);
        emit notice(good ? u"The backup is restored"_s : u"This is not a backup of AsheronWeb"_s);
        if (good)
            emit restored(windows);
    } else if (what == u"passwords") {
        QFile f(path);
        const QByteArray csv = f.open(QIODevice::ReadOnly) && f.size() < (16 << 20) ? f.readAll() : QByteArray();
        m_vault->import(csv, [this](const QVariant &n) {
            emit notice(n.toInt() < 0 ? u"There are no passwords in this file"_s : u"%1 passwords saved. Delete the file now: anyone can read it."_s.arg(n.toInt()));
        });
    }
}

void Core::copySecret(const QString &text) const
{
    auto *data = new QMimeData;
    data->setText(text);
    data->setData(u"x-kde-passwordManagerHint"_s, "secret");
    QGuiApplication::clipboard()->setMimeData(data);
    QTimer::singleShot(60000, this, [text] { if (QGuiApplication::clipboard()->text() == text) QGuiApplication::clipboard()->clear(); });
}

QString Core::newId() const { return QUuid::createUuid().toString(QUuid::WithoutBraces); }

QString Core::iconFile(const QString &host) const
{
    const QString folder = m_folders.cache + u"/icons"_s;
    QDir().mkpath(folder);
    return folder + u'/' + QString::fromLatin1(QCryptographicHash::hash(host.toUtf8(), QCryptographicHash::Sha1).toHex()) + u".png"_s;
}

QString Core::keptIcon(const QString &host) const
{
    const QString file = host.isEmpty() ? QString() : iconFile(host);
    return QFileInfo::exists(file) ? QUrl::fromLocalFile(file).toString() : QString();
}

void Core::clearIcons() { QDir(m_folders.cache + u"/icons"_s).removeRecursively(); }

void Core::copy(const QString &text) const { QGuiApplication::clipboard()->setText(text); }

QString Core::downloadFolder() const
{
    const QString chosen = m_settings[u"downloads"_s].toString();
    return !chosen.isEmpty() && QFileInfo(chosen).isDir() ? chosen : QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
}

QString Core::freeName(const QString &folder, const QString &suggested) const
{
    QDir().mkpath(folder);
    return nav::freeName(folder, nav::fileName(suggested));
}

void Core::openFile(const QString &path) const { QDesktopServices::openUrl(QUrl::fromLocalFile(path)); }

void Core::showInFolder(const QString &path) const
{
    auto call = QDBusMessage::createMethodCall(u"org.freedesktop.FileManager1"_s, u"/org/freedesktop/FileManager1"_s,
                                               u"org.freedesktop.FileManager1"_s, u"ShowItems"_s);
    call << QStringList{QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded)} << QString();
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call));
    connect(watcher, &QDBusPendingCallWatcher::finished, watcher, [watcher, path] {
        if (watcher->isError())
            QDesktopServices::openUrl(QUrl::fromLocalFile(QFileInfo(path).path()));
        watcher->deleteLater();
    });
}

static QByteArray xdgSettings(const QStringList &args)
{
    QProcess p;
    p.start(u"xdg-settings"_s, args);
    return p.waitForFinished(4000) && p.exitCode() == 0 ? p.readAllStandardOutput().trimmed() + ' ' : QByteArray();
}

bool Core::isDefaultBrowser() const
{
    return xdgSettings({u"get"_s, u"default-web-browser"_s}).trimmed() == DESKTOP_FILE.toLatin1();
}

bool Core::makeDefaultBrowser() const
{
    return !xdgSettings({u"set"_s, u"default-web-browser"_s, DESKTOP_FILE}).isEmpty() && isDefaultBrowser();
}

QVariantList Core::importable()
{
    QVariantList list;
    const QString config = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    for (const auto &[name, folder] : {std::pair{u"Chrome"_s, u"google-chrome"_s}, {u"Chromium"_s, u"chromium"_s},
                                       {u"Brave"_s, u"BraveSoftware/Brave-Browser"_s}, {u"Edge"_s, u"microsoft-edge"_s}})
        for (const QString &user : QDir(config + u'/' + folder).entryList({u"Default"_s, u"Profile *"_s}, QDir::Dirs)) {
            const QString file = config + u'/' + folder + u'/' + user + u"/Bookmarks"_s;
            if (QFileInfo::exists(file))
                list << QVariantMap{{u"name"_s, user == u"Default" ? name : name + u" ("_s + user + u')'}, {u"file"_s, file}};
        }
    return list;
}

void Core::clearCookies() { m_profile->cookieStore()->deleteAllCookies(); }
void Core::clearCache() { m_profile->clearHttpCache(); }

QVariantList Core::permissions() const
{
    QVariantList list;
    for (const QWebEnginePermission &p : m_profile->listAllPermissions())
        if (p.state() == QWebEnginePermission::State::Granted || p.state() == QWebEnginePermission::State::Denied)
            list << QVariantMap{{u"origin"_s, p.origin().toString()}, {u"type"_s, int(p.permissionType())},
                                {u"allowed"_s, p.state() == QWebEnginePermission::State::Granted}};
    return list;
}

void Core::resetPermission(const QString &origin, int type)
{
    for (const QWebEnginePermission &p : m_profile->listAllPermissions())
        if (p.origin().toString() == origin && int(p.permissionType()) == type)
            p.reset();
}
