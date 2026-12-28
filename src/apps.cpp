#include "apps.h"
#include "nav.h"
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QSaveFile>

using namespace Qt::StringLiterals;

Apps::Apps(const QString &menu, const QString &data, const QString &profile, QObject *parent)
    : QObject(parent), m_menu(menu), m_data(data + u"/apps"_s), m_profile(profile) {}

QString Apps::id(const QUrl &url)
{
    return u"dev.asheron.Web.app"_s + QString::fromLatin1(QCryptographicHash::hash(url.toEncoded(QUrl::RemoveFragment), QCryptographicHash::Sha1).toHex().left(10));
}

// Quoted for the Exec line: https://specifications.freedesktop.org/desktop-entry-spec/latest/exec-variables.html
static QString quoted(QString s)
{
    s.replace(u'\\', u"\\\\"_s).replace(u'"', u"\\\""_s).replace(u'`', u"\\`"_s).replace(u'$', u"\\$"_s);
    return u'"' + s.replace(u'\\', u"\\\\"_s).replace(u'%', u"%%"_s) + u'"';
}

QByteArray Apps::entry(const QUrl &url, const QString &name, const QString &icon, const QString &program, const QString &profile)
{
    const QString address = QString::fromLatin1(url.toEncoded());
    QString title = name.simplified().left(60);
    title.replace(u'\\', u"\\\\"_s);
    return (u"[Desktop Entry]\nType=Application\nName=%1\nComment=%2 in a window of its own\nExec=%3 %4--app %5\nIcon=%6\nStartupWMClass=%7\nCategories=Network;\nX-AsheronWeb-Address=%8\n"_s)
        .arg(title, nav::host(url), quoted(program), profile.isEmpty() ? QString() : u"--profile "_s + quoted(profile) + u' ', quoted(address), icon, id(url), address).toUtf8();
}

QVariantList Apps::list() const
{
    QVariantList list;
    for (const QString &file : QDir(m_menu).entryList({u"dev.asheron.Web.app*.desktop"_s}, QDir::Files, QDir::Name)) {
        QFile f(m_menu + u'/' + file);
        if (!f.open(QIODevice::ReadOnly))
            continue;
        QVariantMap app{{u"id"_s, file.chopped(8)}};
        for (const QByteArray &line : f.readAll().split('\n'))
            for (const auto &[key, as] : {std::pair{QByteArray("Name="), u"name"_s}, {QByteArray("X-AsheronWeb-Address="), u"url"_s}})
                if (line.startsWith(key))
                    app[as] = QString::fromUtf8(line.mid(key.size())).replace(u"\\\\"_s, u"\\"_s);
        list << app;
    }
    return list;
}

void Apps::picture(QStringList from, std::function<void(const QImage &)> then)
{
    if (from.isEmpty())
        return then({});
    const QUrl url(from.takeFirst());
    if (url.scheme() != u"https")
        return picture(from, then);
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"Mozilla/5.0"_s);
    request.setTransferTimeout(6000);
    QNetworkReply *reply = m_net.get(request);
    connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 have) { if (have > (4 << 20)) reply->abort(); });
    connect(reply, &QNetworkReply::finished, this, [=, this] {
        reply->deleteLater();
        const QByteArray data = reply->readAll();
        const QJsonObject manifest = QJsonDocument::fromJson(data).object();
        if (!manifest.isEmpty()) { // a web app manifest names better ones
            QString best;
            int most = 0;
            for (const QJsonValue &v : manifest[u"icons"_s].toArray()) {
                const int size = v[u"sizes"_s].toString().section(u'x', 0, 0).toInt();
                if (size > most && size <= 1024 && v[u"purpose"_s].toString(u"any"_s).contains(u"any")) { most = size; best = reply->url().resolved(QUrl(v[u"src"_s].toString())).toString(); }
            }
            return picture(best.isEmpty() ? from : QStringList{best} + from, then);
        }
        const QImage image = QImage::fromData(data);
        image.width() >= 48 ? then(image) : picture(from, then);
    });
}

void Apps::add(const QUrl &url, const QString &name, const QStringList &icons, std::function<void(bool)> then)
{
    if (!nav::isWeb(url) || url.scheme() == u"file" || name.trimmed().isEmpty())
        return then(false);
    QStringList order = icons;
    if (!order.isEmpty())
        order.move(order.size() - 1, 0); // the manifest comes last
    picture(order, [=, this](const QImage &image) {
        QString icon = u"dev.asheron.Web"_s;
        QDir().mkpath(m_data);
        QDir().mkpath(m_menu);
        const QString file = m_data + u'/' + id(url) + u".png"_s;
        if (!image.isNull() && image.scaled(256, 256, Qt::KeepAspectRatio, Qt::SmoothTransformation).save(file))
            icon = file;
        QSaveFile f(m_menu + u'/' + id(url) + u".desktop"_s);
        const QByteArray text = entry(url, name, icon, QCoreApplication::applicationFilePath(), m_profile);
        then(f.open(QIODevice::WriteOnly) && f.write(text) == text.size() && f.commit());
    });
}

bool Apps::remove(const QString &id)
{
    for (const QVariant &app : list())
        if (app.toMap()[u"id"_s] == id) {
            QFile::remove(m_data + u'/' + id + u".png"_s);
            return QFile::remove(m_menu + u'/' + id + u".desktop"_s);
        }
    return false;
}
