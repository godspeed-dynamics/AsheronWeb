#pragma once
#include <QNetworkAccessManager>
#include <QSet>
#include <QWebEngineUrlRequestInterceptor>
#include <QUrl>
#include <memory>

class Store;
struct ShieldEngine; // lives in shield/ (Rust)

// Ad and tracker blocking: EasyList and EasyPrivacy, kept in the cache folder and renewed every 4 days.
class Shield : public QWebEngineUrlRequestInterceptor
{
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
public:
    Shield(const QString &folder, Store *store, QObject *parent = nullptr);
    ~Shield() override;
    void start(bool update);
    bool ready() const { return bool(m_engine); }
    void setEnabled(bool on) { m_enabled = on; }

    void interceptRequest(QWebEngineUrlRequestInfo &info) override;
    Q_INVOKABLE bool on(const QUrl &page) const;            // for this page
    Q_INVOKABLE bool popup(const QUrl &to, const QUrl &page) const; // whether the lists know `to` as a pop-up ad
    Q_INVOKABLE void setSite(const QUrl &page, bool on);
    Q_INVOKABLE QString css(const QUrl &page, const QString &names) const;

signals:
    void readyChanged();
    void blocked(const QString &host);

private:
    void build();
    void download();
    QString m_folder;
    Store *m_store;
    QNetworkAccessManager m_net;
    std::shared_ptr<ShieldEngine> m_engine;
    QSet<QString> m_off;
    bool m_enabled = true;
};
