#pragma once
#include <QNetworkAccessManager>
#include <QObject>
#include <QUrl>
#include <QVariant>
#include <functional>

// Sites with a window and a Start menu entry of their own.
class Apps : public QObject
{
    Q_OBJECT
public:
    Apps(const QString &menu, const QString &data, const QString &profile, QObject *parent = nullptr);
    static QString id(const QUrl &url);
    static QString quoted(QString s); // for the Exec line of a desktop entry
    static QByteArray entry(const QUrl &url, const QString &name, const QString &icon, const QString &program, const QString &profile);
    QVariantList list() const; // id, name, url
    void add(const QUrl &url, const QString &name, const QStringList &icons, std::function<void(bool)> then);
    bool remove(const QString &id); // only one from list()

private:
    void picture(QStringList from, std::function<void(const QImage &)> then);
    QString m_menu, m_data, m_profile;
    QNetworkAccessManager m_net;
};
