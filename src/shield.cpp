#include "shield.h"
#include "nav.h"
#include "store.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QFileInfo>
#include <QNetworkReply>
#include <QPointer>
#include <QSaveFile>
#include <QThreadPool>

using namespace Qt::StringLiterals;

extern "C" {
ShieldEngine *shield_new(const char *lists, size_t len);
void shield_free(ShieldEngine *);
void shield_free_text(char *);
bool shield_blocks(const ShieldEngine *, const char *url, size_t, const char *source, size_t, const char *kind, size_t);
char *shield_css(const ShieldEngine *, const char *url, size_t, const char *names, size_t);
}

static const struct { const char *name, *url; } LISTS[] = {
    {"easylist.txt", "https://easylist.to/easylist/easylist.txt"},
    {"easyprivacy.txt", "https://easylist.to/easylist/easyprivacy.txt"},
};

Shield::Shield(const QString &folder, Store *store, QObject *parent)
    : QWebEngineUrlRequestInterceptor(parent), m_folder(folder), m_store(store)
{
    const QStringList off = store->sites(u"unshielded"_s);
    m_off = QSet<QString>(off.begin(), off.end());
}

Shield::~Shield() = default;

void Shield::start(bool update)
{
    build();
    bool old = false;
    for (const auto &list : LISTS) {
        const QFileInfo file(m_folder + u'/' + QString::fromLatin1(list.name));
        old |= !file.exists() || file.lastModified().daysTo(QDateTime::currentDateTime()) >= 4;
    }
    if (old && update)
        download();
}

void Shield::build()
{
    QThreadPool::globalInstance()->start([folder = m_folder, self = QPointer<Shield>(this), app = QCoreApplication::instance()] {
        QByteArray text;
        for (const auto &list : LISTS) {
            QFile f(folder + u'/' + QString::fromLatin1(list.name));
            if (f.open(QIODevice::ReadOnly))
                text += f.readAll() + '\n';
        }
        if (text.isEmpty())
            return;
        std::shared_ptr<ShieldEngine> engine(shield_new(text.constData(), size_t(text.size())), shield_free);
        QMetaObject::invokeMethod(app, [self, engine] {
            if (self && engine) {
                self->m_engine = engine;
                emit self->readyChanged();
            }
        });
    });
}

void Shield::download()
{
    auto left = std::make_shared<int>(int(std::size(LISTS)));
    for (const auto &list : LISTS) {
        QNetworkRequest request{QUrl(QString::fromLatin1(list.url))};
        request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
        request.setTransferTimeout(60000);
        QNetworkReply *reply = m_net.get(request);
        connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 have) { if (have > (32 << 20)) reply->abort(); });
        connect(reply, &QNetworkReply::finished, this, [=, this, path = m_folder + u'/' + QString::fromLatin1(list.name)] {
            reply->deleteLater();
            const QByteArray text = reply->readAll();
            if (reply->error() == QNetworkReply::NoError && text.startsWith("[Adblock")) {
                QSaveFile f(path);
                if (f.open(QIODevice::WriteOnly) && f.write(text) == text.size())
                    f.commit();
            } else {
                qWarning() << "asheronweb: filter list not updated:" << path << reply->errorString();
            }
            if (--*left == 0)
                build();
        });
    }
}

static QByteArray kind(QWebEngineUrlRequestInfo::ResourceType type)
{
    using I = QWebEngineUrlRequestInfo;
    switch (type) {
    case I::ResourceTypeSubFrame: case I::ResourceTypeNavigationPreloadSubFrame: return "sub_frame";
    case I::ResourceTypeStylesheet: return "stylesheet";
    case I::ResourceTypeScript: case I::ResourceTypeWorker: case I::ResourceTypeSharedWorker: case I::ResourceTypeServiceWorker: return "script";
    case I::ResourceTypeImage: case I::ResourceTypeFavicon: return "image";
    case I::ResourceTypeFontResource: return "font";
    case I::ResourceTypeObject: case I::ResourceTypePluginResource: return "object";
    case I::ResourceTypeMedia: return "media";
    case I::ResourceTypeXhr: case I::ResourceTypeJson: return "xmlhttprequest";
    case I::ResourceTypePing: return "ping";
    case I::ResourceTypeCspReport: return "csp_report";
    case I::ResourceTypeWebSocket: return "websocket";
    default: return "other";
    }
}

void Shield::interceptRequest(QWebEngineUrlRequestInfo &info)
{
    if (!m_engine || info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeMainFrame
        || info.resourceType() == QWebEngineUrlRequestInfo::ResourceTypeNavigationPreloadMainFrame)
        return;
    const QUrl page = info.firstPartyUrl().isEmpty() ? info.initiator() : info.firstPartyUrl();
    const QString scheme = info.requestUrl().scheme();
    if (!nav::isWeb(page) || !on(page) || !(scheme.startsWith(u"http") || scheme.startsWith(u"ws")))
        return;
    const QByteArray url = info.requestUrl().toEncoded(), source = page.toEncoded(), type = kind(info.resourceType());
    if (shield_blocks(m_engine.get(), url.constData(), size_t(url.size()), source.constData(), size_t(source.size()), type.constData(), size_t(type.size()))) {
        info.block(true);
        emit blocked(nav::host(page));
    }
}

bool Shield::on(const QUrl &page) const
{
    return m_enabled && !m_off.contains(nav::host(page));
}

bool Shield::popup(const QUrl &to, const QUrl &page) const
{
    if (!m_engine || !nav::isWeb(to) || !nav::isWeb(page) || !on(page))
        return false;
    const QByteArray url = to.toEncoded(), source = page.toEncoded();
    return shield_blocks(m_engine.get(), url.constData(), size_t(url.size()), source.constData(), size_t(source.size()), "popup", 5);
}

void Shield::setSite(const QUrl &page, bool on)
{
    const QString host = nav::host(page);
    if (host.isEmpty())
        return;
    on ? void(m_off.remove(host)) : void(m_off.insert(host));
    m_store->setSite(u"unshielded"_s, host, on ? QVariant() : QVariant(1));
}

QString Shield::css(const QUrl &page, const QString &names) const
{
    if (!m_engine || !nav::isWeb(page) || !on(page))
        return {};
    const QByteArray url = page.toEncoded(), found = names.toUtf8();
    char *text = shield_css(m_engine.get(), url.constData(), size_t(url.size()), found.constData(), size_t(found.size()));
    const QString css = QString::fromUtf8(text);
    shield_free_text(text);
    return css;
}
