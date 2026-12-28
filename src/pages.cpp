#include "pages.h"
#include "portable.h"
#include "apps.h"
#include "backup.h"
#include "core.h"
#include "finder.h"
#include "nav.h"
#include "shield.h"
#include "store.h"
#include "theme.h"
#include "vault.h"
#include <QBuffer>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPointer>
#include <QUrlQuery>
#include <QWebEngineUrlRequestJob>
#include <QWebEngineUrlScheme>
#include <qtwebenginecoreversion.h>

using namespace Qt::StringLiterals;

void Pages::registerScheme()
{
    QWebEngineUrlScheme scheme("asheron");
    scheme.setSyntax(QWebEngineUrlScheme::Syntax::Host);
    // Local: web pages can neither open nor load it.
    scheme.setFlags(QWebEngineUrlScheme::SecureScheme | QWebEngineUrlScheme::LocalScheme | QWebEngineUrlScheme::FetchApiAllowed);
    QWebEngineUrlScheme::registerScheme(scheme);
}

Pages::Pages(Core *core, bool isPrivate, QObject *parent) : QWebEngineUrlSchemeHandler(parent), m_core(core), m_private(isPrivate) {}

static void reply(QWebEngineUrlRequestJob *job, const QByteArray &type, const QByteArray &body)
{
    auto *buffer = new QBuffer(job);
    buffer->setData(body);
    buffer->open(QIODevice::ReadOnly);
    job->setAdditionalResponseHeaders({{"Cache-Control", "no-store"}, {"X-Content-Type-Options", "nosniff"}});
    job->reply(type, buffer);
}

void Pages::requestStarted(QWebEngineUrlRequestJob *job)
{
    const QUrl url = job->requestUrl();
    const QString page = url.host(), path = url.path();
    const bool own = job->initiator().scheme() == u"asheron";
    const QByteArray method = job->requestMethod();

    if (path.startsWith(u"/api/")) {
        if (!own)
            return job->fail(QWebEngineUrlRequestJob::RequestDenied);
        const QString what = path.mid(5);
        const auto later = [job = QPointer<QWebEngineUrlRequestJob>(job)](const QVariant &answer) {
            if (job)
                reply(job, "application/json", QJsonDocument(QJsonArray{QJsonValue::fromVariant(answer)}).toJson(QJsonDocument::Compact));
        };
        if (what == u"search" && method == "GET") {
            const QUrlQuery query(url);
            return m_core->finder()->find(query.queryItemValue(u"q"_s, QUrl::FullyDecoded), query.queryItemValue(u"kind"_s), qBound(1, query.queryItemValue(u"page"_s).toInt(), 20), later);
        }
        if (what == u"picture" && method == "GET")
            return m_core->finder()->picture(QUrlQuery(url).queryItemValue(u"u"_s, QUrl::FullyDecoded), [job = QPointer<QWebEngineUrlRequestJob>(job)](const QByteArray &type, const QByteArray &data) {
                if (job)
                    data.isEmpty() ? job->fail(QWebEngineUrlRequestJob::UrlNotFound) : reply(job, type, data);
            });
        if (what == u"searchupdate" && method == "POST")
            return m_core->finder()->update(later);
        if (what == u"passwords" && method == "GET")
            return m_core->vault()->list({}, [later](const QVariant &v) { later(QVariantMap{{u"keyring"_s, v.isValid()}, {u"list"_s, v.toList()}}); });
        QVariantMap with;
        if (method == "POST") {
            if (QIODevice *device = job->requestBody())
                if (device->isOpen() || device->open(QIODevice::ReadOnly))
                    with = QJsonDocument::fromJson(device->read(1 << 20)).toVariant().toMap();
            const QString origin = with[u"origin"_s].toString(), user = with[u"user"_s].toString();
            if (what == u"passwordforget")
                return m_core->vault()->forget(origin, user, later);
            if (what == u"passwordshow")
                return m_core->vault()->password(origin, user, [later](const QVariant &v) { later(v.toString()); });
            if (what == u"passwordcopy")
                return m_core->vault()->password(origin, user, [later, core = m_core](const QVariant &v) { core->copySecret(v.toString()); later(v.isValid()); });
        }
        QVariant answer;
        if (method == "GET") {
            answer = ask(what, url);
        } else if (method == "POST") {
            answer = act(what, with);
        }
        if (!answer.isValid())
            return job->fail(QWebEngineUrlRequestJob::RequestFailed);
        return reply(job, "application/json", QJsonDocument(QJsonArray{QJsonValue::fromVariant(answer)}).toJson(QJsonDocument::Compact));
    }
    if (method != "GET")
        return job->fail(QWebEngineUrlRequestJob::RequestDenied);
    if (path == u"/theme.css")
        return reply(job, "text/css", m_core->theme()->css());

    static const QHash<QString, QByteArray> types{{u"css"_s, "text/css"}, {u"js"_s, "text/javascript"}};
    const QString asset = path.mid(1), ending = asset.section(u'.', -1);
    QFile file(types.contains(ending) && !asset.contains(u'/') ? u":/pages/"_s + asset
               : path.size() <= 1 ? u":/pages/"_s + (page == u"home" && m_private ? u"private"_s : page) + u".html"_s : QString());
    if (file.fileName().isEmpty() || !file.open(QIODevice::ReadOnly))
        return job->fail(QWebEngineUrlRequestJob::UrlNotFound);
    reply(job, types.value(ending, "text/html"), file.readAll());
}

QVariant Pages::ask(const QString &what, const QUrl &url) const
{
    Store *store = m_core->store();
    const QUrlQuery query(url);
    if (what == u"home")
        return QVariantMap{{u"bookmarks"_s, store->bookmarks()}, {u"top"_s, m_private ? QVariantList() : store->top(8)}, {u"engine"_s, m_core->searchName()}};
    if (what == u"history")
        return store->history(query.queryItemValue(u"q"_s, QUrl::FullyDecoded), 200, qMax(0, query.queryItemValue(u"from"_s).toInt()));
    if (what == u"bookmarks")
        return store->bookmarks();
    if (what == u"settings") {
        QVariantList engines, languages;
        for (const auto &[name, code] : Core::languages())
            languages << name;
        for (const auto &[name, address] : Core::searchEngines())
            engines << QVariantMap{{u"name"_s, name}, {u"address"_s, address}};
        return QVariantMap{
            {u"values"_s, m_core->settings()}, {u"engines"_s, engines}, {u"downloads"_s, m_core->downloadFolder()},
            {u"permissions"_s, m_core->permissions()},
            {u"unshielded"_s, store->sites(u"unshielded"_s)}, {u"popupSites"_s, store->sites(u"popups"_s)}, {u"shieldReady"_s, m_core->shield()->ready()},
            {u"languages"_s, languages}, {u"apps"_s, m_core->apps()->list()}, {u"backups"_s, m_core->backup()->list()}, {u"backupFolder"_s, m_core->backup()->folder()},
            {u"neverSave"_s, store->sites(u"nopasswords"_s)}, {u"ownSearch"_s, Core::OWN_SEARCH}, {u"searchVersion"_s, Finder::installed().left(10)}, {u"chats"_s, store->chats().size()},
            {u"import"_s, Core::importable()}, {u"isDefault"_s, m_core->isDefaultBrowser()}, {u"version"_s, Core::version()}, {u"portable"_s, Portable::on()}, {u"update"_s, m_core->update()},
            {u"engine"_s, u"Qt WebEngine %1, Chromium %2 with security fixes up to %3"_s.arg(QString::fromLatin1(qWebEngineVersion()),
                QString::fromLatin1(qWebEngineChromiumVersion()), QString::fromLatin1(qWebEngineChromiumSecurityPatchVersion()))}};
    }
    return {};
}

QVariant Pages::act(const QString &what, const QVariantMap &with) const
{
    Store *store = m_core->store();
    const QString item = with[u"item"_s].toString();
    if (what == u"set")
        return m_core->set(item, with[u"value"_s]) ? QVariant(true) : QVariant();
    if (what == u"forget")
        store->forget(item);
    else if (what == u"forgetchats")
        store->forgetChat({});
    else if (what == u"unbookmark")
        store->removeBookmark(QUrl(item));
    else if (what == u"bookmark")
        store->addBookmark(QUrl(item), with[u"title"_s].toString());
    else if (what == u"clear") {
        if (with[u"history"_s].toBool()) {
            store->clearHistory(with[u"seconds"_s].toLongLong());
            m_core->clearIcons(); // they tell which sites were visited
        }
        if (with[u"cookies"_s].toBool())
            m_core->clearCookies();
        if (with[u"cache"_s].toBool())
            m_core->clearCache();
    } else if (what == u"import") {
        for (const QVariant &found : Core::importable()) { // only a file from our own list, never a path from the page
            QFile file(found.toMap()[u"file"_s].toString());
            if (file.fileName() == item && file.open(QIODevice::ReadOnly))
                return store->importBookmarks(file.readAll());
        }
        return {};
    } else if (what == u"default")
        return m_core->makeDefaultBrowser();
    else if (what == u"choose")
        emit m_core->choose(item);
    else if (what == u"savepasswords")
        store->setSite(u"nopasswords"_s, item, {});
    else if (what == u"appremove")
        return m_core->apps()->remove(item);
    else if (what == u"backup")
        return m_core->backup()->make(true);
    else if (what == u"restore")
        m_core->chosen(what, QUrl::fromLocalFile(m_core->backup()->pathOf(item)));
    else if (what == u"permission")
        m_core->resetPermission(item, with[u"type"_s].toInt());
    else if (what == u"shield")
        m_core->shield()->setSite(QUrl(u"https://"_s + item), true);
    else if (what == u"popup")
        store->setSite(u"popups"_s, item, {});
    else
        return {};
    return true;
}
