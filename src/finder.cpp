#include "finder.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkCookieJar>
#include <QNetworkReply>
#include <QStandardPaths>
#include <QTimer>
#include <csignal>
#include <sys/prctl.h>

using namespace Qt::StringLiterals;

static QByteArray resource(const QString &name)
{
    QFile file(u":/search/"_s + name);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

static void leaveWithUs() { prctl(PR_SET_PDEATHSIG, SIGTERM); }

Finder::Finder(const QString &cache, QObject *parent) : QObject(parent), m_cache(cache + u"/search"_s) {}

Finder::~Finder()
{
    for (QProcess *p : {m_process.data(), m_update.data()})
        if (p) {
            p->disconnect(this);
            p->kill();
            p->waitForFinished(500);
        }
}

QString Finder::folder() { return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/asheronweb-search"_s; }

QString Finder::installed()
{
    const QFileInfo now(folder() + u"/current"_s);
    return QFileInfo::exists(now.filePath() + u"/ready"_s) ? QFileInfo(now.symLinkTarget()).fileName() : QString();
}

bool Finder::start()
{
    if (m_process)
        return true;
    if (installed().isEmpty())
        return false;
    // The real folder, not the link: an update may move the link while this runs.
    const QString base = QFileInfo(folder() + u"/current"_s).canonicalFilePath(), settings = m_cache + u"/settings.yml"_s;
    QDir().mkpath(m_cache);
    QFile file(settings);
    if (!file.open(QIODevice::WriteOnly) || file.write(resource(u"settings.yml"_s)) < 0)
        return false;
    file.close();
    auto *p = new QProcess(this);
    m_process = p;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(u"SEARXNG_SETTINGS_PATH"_s, settings);
    env.insert(u"TMPDIR"_s, m_cache);
    p->setProcessEnvironment(env);
    p->setWorkingDirectory(m_cache);
    p->setStandardErrorFile(QProcess::nullDevice());
    p->setChildProcessModifier(leaveWithUs);
    connect(p, &QProcess::readyReadStandardOutput, this, [this, p] {
        while (p == m_process && p->canReadLine()) {
            const QVariantMap answer = QJsonDocument::fromJson(p->readLine()).object().toVariantMap();
            const Open open = m_open.take(answer[u"id"_s].toInt());
            if (!open.then)
                continue;
            if (m_pictures.size() > 4000)
                m_pictures.clear();
            for (const QVariant &r : answer[u"results"_s].toList())
                m_pictures.insert(r.toMap()[u"picture"_s].toString());
            if (!answer[u"results"_s].toList().isEmpty())
                m_known.insert(open.key, new QVariantMap(answer));
            open.then(answer);
        }
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) { if (p == m_process && e == QProcess::FailedToStart) end(u"stopped"_s); });
    connect(p, &QProcess::finished, this, [this, p] { if (p == m_process) end(u"stopped"_s); });
    p->start(base + u"/python/bin/python"_s, {u"-I"_s, u"-c"_s, QString::fromUtf8(resource(u"worker.py"_s)), base + u"/searxng"_s});
    return true;
}

void Finder::end(const QString &why)
{
    if (QProcess *p = m_process) {
        m_process = nullptr;
        p->disconnect(this);
        p->kill();
        p->deleteLater();
    }
    const auto open = std::exchange(m_open, {});
    for (const Open &o : open)
        o.then({{u"error"_s, why}});
}

void Finder::find(const QString &words, const QString &kind, int page, Then then)
{
    const QString text = words.simplified().left(500), key = kind + u'\n' + QString::number(page) + u'\n' + text;
    if (text.isEmpty())
        return then({});
    if (const QVariantMap *known = m_known.object(key))
        return then(*known);
    if (!start())
        return then({{u"error"_s, u"missing"_s}});
    const int id = m_next++;
    m_open[id] = {key, std::move(then)};
    m_process->write(QJsonDocument(QJsonObject{{u"id"_s, id}, {u"q"_s, text}, {u"kind"_s, kind}, {u"page"_s, page}}).toJson(QJsonDocument::Compact) + '\n');
    QTimer::singleShot(15000, this, [this, id] {
        if (m_open.contains(id)) // it hangs: the next search starts a new one
            end(u"stopped"_s);
    });
}

void Finder::picture(const QString &address, std::function<void(const QByteArray &, const QByteArray &)> then)
{
    const QUrl url(address);
    if (url.scheme() != u"https" || !m_pictures.contains(address))
        return then({}, {});
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setHeader(QNetworkRequest::UserAgentHeader, u"Mozilla/5.0"_s);
    request.setTransferTimeout(8000);
    QNetworkReply *reply = m_net.get(request);
    connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 have) { if (have > (4 << 20)) reply->abort(); });
    connect(reply, &QNetworkReply::finished, this, [reply, then] {
        reply->deleteLater();
        const QByteArray type = reply->header(QNetworkRequest::ContentTypeHeader).toByteArray().split(';').first().trimmed().toLower();
        static const QList<QByteArray> known{"image/jpeg", "image/png", "image/webp", "image/gif", "image/avif"}; // no SVG: that can hold scripts
        const bool good = reply->error() == QNetworkReply::NoError && known.contains(type);
        good ? then(type, reply->readAll()) : then({}, {});
    });
}

void Finder::update(std::function<void(bool)> then)
{
    if (m_update)
        return then(false);
    auto *p = new QProcess(this);
    m_update = p;
    p->setProcessChannelMode(QProcess::MergedChannels);
    p->setChildProcessModifier(leaveWithUs);
    connect(p, &QProcess::finished, this, [this, p, then](int code, QProcess::ExitStatus how) {
        const bool good = code == 0 && how == QProcess::NormalExit;
        if (!good)
            qWarning() << "asheronweb: search not renewed:" << p->readAll().trimmed().right(400);
        m_update = nullptr;
        p->deleteLater();
        if (good) {
            m_known.clear();
            end(u"stopped"_s);
        }
        then(good);
    });
    connect(p, &QProcess::errorOccurred, this, [this, p, then](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart) {
            m_update = nullptr;
            p->deleteLater();
            then(false);
        }
    });
    p->start(u"/bin/sh"_s, {u"-c"_s, QString::fromUtf8(resource(u"get.sh"_s)), u"get.sh"_s, u"--latest"_s});
}
