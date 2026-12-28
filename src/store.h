#pragma once
#include <QObject>
#include <QSqlDatabase>
#include <QUrl>
#include <QVariant>

// History, bookmarks, open tabs and per-site choices, in one local SQLite file.
class Store : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList bookmarks READ bookmarks NOTIFY bookmarksChanged)
public:
    explicit Store(const QString &file, QObject *parent = nullptr);
    ~Store() override;

    Q_INVOKABLE void visit(const QUrl &url, const QString &title);
    Q_INVOKABLE void setTitle(const QUrl &url, const QString &title);
    Q_INVOKABLE QVariantList suggest(const QString &text, int limit) const; // bookmarks first, then used most and latest
    Q_INVOKABLE QString complete(const QString &start) const;               // the rest of a host that starts like this
    QVariantList history(const QString &filter, int limit, int offset) const;
    QVariantList top(int limit) const;
    void forget(const QString &url);
    Q_INVOKABLE void clearHistory(qint64 seconds); // the last so many seconds; 0 = everything

    QVariantList bookmarks() const { return m_bookmarks; }
    Q_INVOKABLE bool isBookmarked(const QUrl &url) const;
    Q_INVOKABLE void addBookmark(const QUrl &url, const QString &title);
    Q_INVOKABLE void removeBookmark(const QUrl &url);
    int importBookmarks(const QByteArray &chromeJson); // how many were new, or -1 if it cannot be read

    // key = what it is about ("zoom", "unshielded"), item = the site
    Q_INVOKABLE QVariant site(const QString &key, const QString &item) const;
    Q_INVOKABLE void setSite(const QString &key, const QString &item, const QVariant &value); // null forgets it
    QStringList sites(const QString &key) const;

    // Chats with Claude: what was said, not the pages Claude read.
    Q_INVOKABLE void saveChat(const QString &id, const QString &title, const QVariantList &lines);
    Q_INVOKABLE QVariantList chats(int limit = 500) const; // id, title, changed; newest first
    Q_INVOKABLE QVariantList chat(const QString &id) const;
    Q_INVOKABLE void forgetChat(const QString &id); // empty: all

    Q_INVOKABLE void saveSession(const QVariantList &windows);
    Q_INVOKABLE QVariantList session() const;

signals:
    void bookmarksChanged();
    void chatsChanged();

private:
    QSqlQuery run(const QString &sql, const QVariantList &values = {}) const;
    QVariantList links(const QString &sql, const QVariantList &values = {}) const;
    void readBookmarks();
    QString m_name;
    QSqlDatabase m_db;
    QVariantList m_bookmarks;
};
