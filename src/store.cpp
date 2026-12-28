#include "store.h"
#include "nav.h"
#include <QDebug>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QUuid>

using namespace Qt::StringLiterals;

Store::Store(const QString &file, QObject *parent)
    : QObject(parent), m_name(QUuid::createUuid().toString()), m_db(QSqlDatabase::addDatabase(u"QSQLITE"_s, m_name))
{
    m_db.setDatabaseName(file);
    if (!m_db.open())
        qCritical() << "asheronweb: cannot open" << file << m_db.lastError().text();
    for (const char *sql : {
             "PRAGMA journal_mode = WAL", "PRAGMA synchronous = NORMAL", "PRAGMA secure_delete = ON",
             "CREATE TABLE IF NOT EXISTS history (url TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '',"
             " visits INTEGER NOT NULL DEFAULT 1, last INTEGER NOT NULL)",
             "CREATE INDEX IF NOT EXISTS history_last ON history (last)",
             "CREATE TABLE IF NOT EXISTS bookmarks (url TEXT PRIMARY KEY, title TEXT NOT NULL)",
             "CREATE TABLE IF NOT EXISTS sites (key TEXT, item TEXT, value TEXT NOT NULL, PRIMARY KEY (key, item))",
             "CREATE TABLE IF NOT EXISTS chats (id TEXT PRIMARY KEY, title TEXT NOT NULL, changed INTEGER NOT NULL, lines TEXT NOT NULL)",
             "CREATE TABLE IF NOT EXISTS state (key TEXT PRIMARY KEY, value TEXT NOT NULL)"})
        run(QString::fromLatin1(sql));
    readBookmarks();
}

Store::~Store()
{
    m_db.close();
    m_db = {};
    QSqlDatabase::removeDatabase(m_name);
}

QSqlQuery Store::run(const QString &sql, const QVariantList &values) const
{
    QSqlQuery q(m_db);
    q.setForwardOnly(true);
    bool ok = q.prepare(sql);
    for (const QVariant &v : values)
        q.addBindValue(v);
    ok = ok && q.exec();
    if (!ok)
        qWarning() << "asheronweb: database:" << q.lastError().text();
    return q;
}

QVariantList Store::links(const QString &sql, const QVariantList &values) const
{
    QVariantList list;
    QSqlQuery q = run(sql, values);
    while (q.next()) {
        QVariantMap link{{u"url"_s, q.value(0).toString()}, {u"title"_s, q.value(1).toString()}};
        if (q.record().count() > 2)
            link[u"last"_s] = q.value(2).toLongLong();
        list << link;
    }
    return list;
}

void Store::visit(const QUrl &url, const QString &title)
{
    if (nav::isWeb(url))
        run(u"INSERT INTO history (url, title, last) VALUES (?, ?, unixepoch()) ON CONFLICT (url) DO UPDATE SET"
            " visits = visits + 1, last = unixepoch(), title = CASE excluded.title WHEN '' THEN title ELSE excluded.title END"_s,
            {url.toString(QUrl::FullyEncoded), title.isNull() ? u""_s : title});
}

void Store::setTitle(const QUrl &url, const QString &title)
{
    if (!title.isEmpty())
        run(u"UPDATE history SET title = ? WHERE url = ?"_s, {title, url.toString(QUrl::FullyEncoded)});
}

static QString like(QString word)
{
    word.replace(u'\\', u"\\\\"_s).replace(u'%', u"\\%"_s).replace(u'_', u"\\_"_s);
    return u'%' + word + u'%';
}

QVariantList Store::suggest(const QString &text, int limit) const
{
    QString where = u"1"_s;
    QVariantList values;
    for (const QString &word : text.simplified().split(u' ', Qt::SkipEmptyParts).mid(0, 6)) {
        where += u" AND (url || ' ' || title) LIKE ? ESCAPE '\\'"_s;
        values << like(word);
    }
    return links(u"SELECT url, title FROM (SELECT url, title, 1e9 AS score FROM bookmarks UNION ALL"
                 " SELECT url, title, visits * 100.0 / (1 + (unixepoch() - last) / 86400.0) FROM history"
                 " WHERE url NOT IN (SELECT url FROM bookmarks)) WHERE "_s + where + u" ORDER BY score DESC LIMIT ?"_s,
                 values << limit);
}

QString Store::complete(const QString &start) const
{
    if (start.isEmpty() || start.contains(u'/') || start.contains(u' '))
        return {};
    QHash<QString, double> score;
    QSqlQuery q = run(u"SELECT url, visits * 100.0 / (1 + (unixepoch() - last) / 86400.0) FROM history WHERE url LIKE ? ESCAPE '\\'"
                      " UNION ALL SELECT url, 50 FROM bookmarks WHERE url LIKE ? ESCAPE '\\'"_s, {like(start), like(start)});
    while (q.next()) {
        const QUrl url(q.value(0).toString());
        const QString host = nav::host(url);
        if (host.startsWith(start, Qt::CaseInsensitive) && host != start && url.scheme() == u"https" && url.port() < 0)
            score[host] += q.value(1).toDouble();
    }
    QString best;
    for (auto i = score.cbegin(); i != score.cend(); ++i)
        if (best.isEmpty() || i.value() > score[best] || (i.value() == score[best] && i.key() < best))
            best = i.key();
    return best.mid(start.size());
}

QVariantList Store::history(const QString &filter, int limit, int offset) const
{
    return links(u"SELECT url, title, last FROM history WHERE (url || ' ' || title) LIKE ? ESCAPE '\\'"
                 " ORDER BY last DESC, rowid DESC LIMIT ? OFFSET ?"_s, {like(filter), limit, offset});
}

QVariantList Store::top(int limit) const
{
    return links(u"SELECT url, title FROM history WHERE visits > 1 AND title <> '' AND url NOT IN (SELECT url FROM bookmarks)"
                 " ORDER BY visits DESC, last DESC LIMIT ?"_s, {limit});
}

void Store::forget(const QString &url)
{
    run(u"DELETE FROM history WHERE url = ?"_s, {url});
}

void Store::clearHistory(qint64 seconds)
{
    if (seconds > 0)
        run(u"DELETE FROM history WHERE last >= unixepoch() - ?"_s, {seconds});
    else
        run(u"DELETE FROM history"_s);
    run(u"PRAGMA wal_checkpoint(TRUNCATE)"_s);
}

void Store::readBookmarks()
{
    m_bookmarks = links(u"SELECT url, title FROM bookmarks ORDER BY rowid"_s);
    emit bookmarksChanged();
}

bool Store::isBookmarked(const QUrl &url) const
{
    return run(u"SELECT 1 FROM bookmarks WHERE url = ?"_s, {url.toString(QUrl::FullyEncoded)}).next();
}

void Store::addBookmark(const QUrl &url, const QString &title)
{
    if (url.isEmpty() || !(nav::isWeb(url) || url.isLocalFile()))
        return;
    const QString address = url.toString(QUrl::FullyEncoded);
    run(u"INSERT INTO bookmarks (url, title) VALUES (?, ?) ON CONFLICT (url) DO UPDATE SET title = excluded.title"_s,
        {address, title.isEmpty() ? address : title});
    readBookmarks();
}

void Store::removeBookmark(const QUrl &url)
{
    run(u"DELETE FROM bookmarks WHERE url = ?"_s, {url.toString(QUrl::FullyEncoded)});
    readBookmarks();
}

int Store::importBookmarks(const QByteArray &chromeJson)
{
    const QJsonObject roots = QJsonDocument::fromJson(chromeJson).object()[u"roots"].toObject();
    if (roots.isEmpty())
        return -1;
    int added = 0;
    auto walk = [&](auto &self, const QJsonObject &node) -> void {
        const QUrl url(node[u"url"].toString());
        if (node[u"type"] == u"url"_s && nav::isWeb(url))
            added += qMax(0, run(u"INSERT OR IGNORE INTO bookmarks (url, title) VALUES (?, ?)"_s,
                                 {url.toString(QUrl::FullyEncoded), node[u"name"].toString(url.host())}).numRowsAffected());
        for (const QJsonValue &child : node[u"children"].toArray())
            self(self, child.toObject());
    };
    m_db.transaction();
    for (const QString &root : {u"bookmark_bar"_s, u"other"_s, u"synced"_s})
        walk(walk, roots[root].toObject());
    m_db.commit();
    readBookmarks();
    return added;
}

QVariant Store::site(const QString &key, const QString &item) const
{
    QSqlQuery q = run(u"SELECT value FROM sites WHERE key = ? AND item = ?"_s, {key, item});
    return q.next() ? q.value(0) : QVariant();
}

void Store::setSite(const QString &key, const QString &item, const QVariant &value)
{
    if (value.isNull())
        run(u"DELETE FROM sites WHERE key = ? AND item = ?"_s, {key, item});
    else
        run(u"INSERT OR REPLACE INTO sites VALUES (?, ?, ?)"_s, {key, item, value.toString()});
}

QStringList Store::sites(const QString &key) const
{
    QStringList list;
    QSqlQuery q = run(u"SELECT item FROM sites WHERE key = ?"_s, {key});
    while (q.next())
        list << q.value(0).toString();
    return list;
}

void Store::saveChat(const QString &id, const QString &title, const QVariantList &lines)
{
    if (id.isEmpty() || lines.isEmpty())
        return;
    run(u"INSERT INTO chats VALUES (?, ?, unixepoch(), ?) ON CONFLICT (id) DO UPDATE SET changed = unixepoch(), lines = excluded.lines"_s,
        {id, title, QString::fromUtf8(QJsonDocument(QJsonArray::fromVariantList(lines)).toJson(QJsonDocument::Compact))});
    emit chatsChanged();
}

QVariantList Store::chats(int limit) const
{
    QVariantList list;
    QSqlQuery q = run(u"SELECT id, title, changed FROM chats ORDER BY changed DESC, rowid DESC LIMIT ?"_s, {limit});
    while (q.next())
        list << QVariantMap{{u"id"_s, q.value(0).toString()}, {u"title"_s, q.value(1).toString()}, {u"changed"_s, q.value(2).toLongLong()}};
    return list;
}

QVariantList Store::chat(const QString &id) const
{
    QSqlQuery q = run(u"SELECT lines FROM chats WHERE id = ?"_s, {id});
    return q.next() ? QJsonDocument::fromJson(q.value(0).toString().toUtf8()).array().toVariantList() : QVariantList();
}

void Store::forgetChat(const QString &id)
{
    id.isEmpty() ? run(u"DELETE FROM chats"_s) : run(u"DELETE FROM chats WHERE id = ?"_s, {id});
    run(u"PRAGMA wal_checkpoint(TRUNCATE)"_s); // also gone from the journal
    emit chatsChanged();
}

void Store::saveSession(const QVariantList &windows)
{
    run(u"INSERT OR REPLACE INTO state VALUES ('session', ?)"_s,
        {QString::fromUtf8(QJsonDocument(QJsonArray::fromVariantList(windows)).toJson(QJsonDocument::Compact))});
}

QVariantList Store::session() const
{
    QSqlQuery q = run(u"SELECT value FROM state WHERE key = 'session'"_s);
    return q.next() ? QJsonDocument::fromJson(q.value(0).toString().toUtf8()).array().toVariantList() : QVariantList();
}
