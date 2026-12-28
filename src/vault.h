#pragma once
#include <QJSValue>
#include <QObject>
#include <QVariant>
#include <functional>

// Logins, kept in the desktop's keyring (Secret Service), which encrypts them with the password of the computer.
// The browser writes none of it to a file of its own. A login belongs to one origin and is only given to that one.
class Vault : public QObject
{
    Q_OBJECT
public:
    using Then = std::function<void(const QVariant &)>;
    explicit Vault(const QString &profile, QObject *parent = nullptr);

    void list(const QString &origin, Then then); // origin, user; of every site when empty. Without passwords. Null: no keyring
    void password(const QString &origin, const QString &user, Then then);
    void save(const QString &origin, const QString &user, const QString &password, Then then = {});
    void forget(const QString &origin, const QString &user, Then then = {});
    void import(const QByteArray &csv, Then then); // as Chrome, Edge, Brave and Firefox export it; how many were saved, -1: unreadable

    Q_INVOKABLE void users(const QString &origin, QJSValue then);
    Q_INVOKABLE void fetch(const QString &origin, const QString &user, QJSValue then);
    Q_INVOKABLE void compare(const QString &origin, const QString &user, const QString &password, QJSValue then); // new, changed, same, none
    Q_INVOKABLE void keep(const QString &origin, const QString &user, const QString &password, QJSValue then);
    Q_INVOKABLE static QString strong(); // a new password
    static QVariantList readCsv(const QByteArray &csv); // origin, user, password

private:
    QByteArray m_profile;
};
