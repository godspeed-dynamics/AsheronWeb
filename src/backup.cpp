#include "backup.h"
#include "core.h"
#include "nav.h"
#include "store.h"
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>

using namespace Qt::StringLiterals;

static const QStringList SITES{u"zoom"_s, u"popups"_s, u"unshielded"_s, u"nopasswords"_s};

static QVariantMap read(const QString &path)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || f.size() > (64 << 20))
        return {};
    const QVariantMap m = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
    return m[u"asheronweb"_s].toInt() == 1 ? m : QVariantMap();
}

Backup::Backup(Core *core, Store *store, const QString &folder) : QObject(core), m_core(core), m_store(store), m_folder(folder)
{
    connect(&m_timer, &QTimer::timeout, this, [this] {
        m_timer.start(3600 * 1000);
        if (m_core->settings()[u"backup"_s].toBool())
            make(false);
    });
    m_timer.start(60 * 1000);
}

QString Backup::folder() const
{
    const QString chosen = m_core->settings()[u"backupFolder"_s].toString();
    return chosen.isEmpty() ? m_folder : chosen;
}

QVariantMap Backup::contents() const
{
    QVariantMap sites, settings = m_core->settings();
    settings.remove(u"backupFolder"_s); // belongs to this PC
    settings.remove(u"downloads"_s);
    for (const QString &key : SITES) {
        QVariantMap values;
        for (const QString &site : m_store->sites(key))
            values[site] = m_store->site(key, site);
        sites[key] = values;
    }
    return {{u"asheronweb"_s, 1}, {u"settings"_s, settings}, {u"bookmarks"_s, m_store->bookmarks()}, {u"sites"_s, sites}, {u"windows"_s, m_store->session()}};
}

QVariantList Backup::list() const
{
    QVariantList list;
    for (const QFileInfo &f : QDir(folder()).entryInfoList({u"asheronweb-*.json"_s}, QDir::Files, QDir::Name | QDir::Reversed)) {
        const QVariantMap m = read(f.filePath());
        int tabs = 0;
        for (const QVariant &w : m[u"windows"_s].toList())
            tabs += int(w.toMap()[u"tabs"_s].toList().size());
        if (!m.isEmpty())
            list << QVariantMap{{u"file"_s, f.fileName()}, {u"when"_s, m[u"made"_s]}, {u"bookmarks"_s, m[u"bookmarks"_s].toList().size()}, {u"tabs"_s, tabs}};
    }
    return list;
}

QString Backup::pathOf(const QString &file) const
{
    for (const QVariant &b : list())
        if (b.toMap()[u"file"_s] == file)
            return folder() + u'/' + file;
    return {};
}

bool Backup::make(bool always)
{
    const QVariantList before = list();
    QVariantMap now = contents();
    if (!always && !before.isEmpty()) {
        QVariantMap last = read(folder() + u'/' + before.first().toMap()[u"file"_s].toString());
        if (QDateTime::currentSecsSinceEpoch() - last.take(u"made"_s).toLongLong() < 23 * 3600
            || QJsonDocument::fromVariant(last).toJson() == QJsonDocument::fromVariant(now).toJson())
            return true;
    }
    now[u"made"_s] = QDateTime::currentSecsSinceEpoch();
    QDir().mkpath(folder());
    QSaveFile f(folder() + u"/asheronweb-"_s + QDateTime::currentDateTime().toString(u"yyyy-MM-dd-HHmmss"_s) + u".json"_s);
    if (!f.open(QIODevice::WriteOnly)) {
        qWarning() << "asheronweb: no backup:" << f.errorString();
        return false;
    }
    f.setPermissions(QFile::ReadOwner | QFile::WriteOwner);
    if (f.write(QJsonDocument::fromVariant(now).toJson()) < 0 || !f.commit())
        return false;
    for (const QVariant &old : before.mid(9)) // only our own readable files are in the list
        QFile::remove(folder() + u'/' + old.toMap()[u"file"_s].toString());
    return true;
}

QVariantList Backup::restore(const QString &path, bool *good)
{
    const QVariantMap m = path.isEmpty() ? QVariantMap() : read(path);
    *good = !m.isEmpty();
    const QVariantMap settings = m[u"settings"_s].toMap(), sites = m[u"sites"_s].toMap();
    for (auto i = settings.begin(); i != settings.end(); ++i)
        m_core->set(i.key(), i.value()); // checks each one
    for (const QVariant &b : m[u"bookmarks"_s].toList()) {
        const QUrl url(b.toMap()[u"url"_s].toString());
        if (nav::isWeb(url) && !m_store->isBookmarked(url))
            m_store->addBookmark(url, b.toMap()[u"title"_s].toString());
    }
    for (const QString &key : SITES) {
        const QVariantMap values = sites[key].toMap();
        for (auto i = values.begin(); i != values.end(); ++i)
            m_store->setSite(key, i.key(), i.value());
    }
    return m[u"windows"_s].toList();
}
