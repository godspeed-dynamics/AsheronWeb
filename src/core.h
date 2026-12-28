#pragma once
#include <QJSValue>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QQuickWebEngineProfile>
#include <QTimer>
#include <QUrl>
#include <QVariant>

class Finder;
class Pages;
class Shield;
class Store;
class Theme;

struct Folders { QString config, data, cache; };

// What every window shares: settings, web profiles, and the things QML cannot do by itself.
class Core : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap settings READ settings NOTIFY settingsChanged)
    Q_PROPERTY(QQuickWebEngineProfile *profile READ profile CONSTANT)
    Q_PROPERTY(QString version READ version CONSTANT)
public:
    Core(const Folders &folders, Store *store, Shield *shield, Theme *theme, QObject *parent = nullptr);
    ~Core() override;

    QVariantMap settings() const { return m_settings; }
    Q_INVOKABLE bool set(const QString &key, const QVariant &value); // false for an unknown key or a wrong kind of value
    QQuickWebEngineProfile *profile() const { return m_profile; }
    Q_INVOKABLE QQuickWebEngineProfile *privateProfile();
    Q_INVOKABLE void closePrivate(); // after the last private window: its cookies and cache are gone
    static QString version();

    Q_INVOKABLE QUrl resolve(const QString &typed) const;
    Q_INVOKABLE QUrl searchUrl(const QString &query) const;
    Q_INVOKABLE QString searchName() const;
    Q_INVOKABLE QString host(const QUrl &url) const;
    Q_INVOKABLE bool isWeb(const QUrl &url) const;
    static const QString OWN_SEARCH; // the address of asheron://search
    Q_INVOKABLE void find(const QString &words, QJSValue then); // the same search, for Claude
    Finder *finder() const { return m_finder; }
    Q_INVOKABLE void fetchSuggestions(const QString &text);
    Q_INVOKABLE QString iconFile(const QString &host) const; // where the icon of a site is kept
    Q_INVOKABLE QString keptIcon(const QString &host) const; // its address, or empty
    Q_INVOKABLE QString newId() const;
    void clearIcons();
    Q_INVOKABLE void copy(const QString &text) const;

    Q_INVOKABLE QString downloadFolder() const;
    Q_INVOKABLE QString freeName(const QString &folder, const QString &suggested) const;
    Q_INVOKABLE void openFile(const QString &path) const;
    Q_INVOKABLE void showInFolder(const QString &path) const;
    Q_INVOKABLE QString localPath(const QUrl &url) const { return url.toLocalFile(); }


    bool isDefaultBrowser() const;
    bool makeDefaultBrowser() const;
    static QVariantList importable(); // bookmark files of Chrome-like browsers on this PC
    void clearCookies();
    void clearCache();
    QVariantList permissions() const;
    void resetPermission(const QString &origin, int type);

    static const QList<QPair<QString, QString>> &searchEngines();
    Store *store() const { return m_store; }
    Shield *shield() const { return m_shield; }
    Theme *theme() const { return m_theme; }

signals:
    void settingsChanged();
    void suggestions(const QString &text, const QStringList &found);
    void openRequested(bool isPrivate, const QStringList &addresses);
    void chooseFolder(); // for downloads, asked by the settings page
    void notice(const QString &text);

private:
    void prepare(QQuickWebEngineProfile *profile, bool isPrivate);
    void save();
    Folders m_folders;
    Store *m_store;
    Shield *m_shield;
    Theme *m_theme;
    Finder *m_finder;
    QVariantMap m_settings;
    QQuickWebEngineProfile *m_profile = nullptr;
    QPointer<QQuickWebEngineProfile> m_private;
    QNetworkAccessManager m_net;
    QPointer<QNetworkReply> m_asking;
};
