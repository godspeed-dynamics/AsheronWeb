#pragma once
#include <QCache>
#include <QHash>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QSet>
#include <QVariant>
#include <functional>

// The search behind asheron://search. search/worker.py asks several engines and merges what they say; it starts with the first
// search and ends with the browser. Searches are not written down anywhere, only the last few answers are kept in memory.
class Finder : public QObject
{
    Q_OBJECT
public:
    using Then = std::function<void(const QVariantMap &)>;
    explicit Finder(const QString &cache, QObject *parent = nullptr);
    ~Finder() override;

    static QString folder();    // where search/get.sh puts SearXNG
    static QString installed(); // its version, or empty
    void find(const QString &words, const QString &kind, int page, Then then); // results, asked, failed; or error: missing, stopped
    // A small picture of a result, without cookies. Only addresses that were in an answer; empty when it is not a picture.
    void picture(const QString &address, std::function<void(const QByteArray &type, const QByteArray &data)> then);
    void update(std::function<void(bool)> then); // to the newest SearXNG

private:
    bool start();
    void end(const QString &why);
    struct Open { QString key; Then then; };
    QString m_cache;
    QPointer<QProcess> m_process, m_update;
    QHash<int, Open> m_open;
    QCache<QString, QVariantMap> m_known{40};
    QSet<QString> m_pictures; // the addresses of pictures in the answers so far
    QNetworkAccessManager m_net;
    int m_next = 1;
};
