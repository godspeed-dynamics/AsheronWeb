#pragma once
#include <QObject>
#include <QTimer>
#include <QVariant>

class Core;
class Store;

// Once a day: settings, bookmarks, choices per site and open tabs, in one readable file. The newest ten stay.
// Not in it: passwords, history, cookies and chats.
class Backup : public QObject
{
    Q_OBJECT
public:
    Backup(Core *core, Store *store, const QString &folder);
    QString folder() const;
    QVariantList list() const; // file, when, bookmarks, tabs; newest first
    bool make(bool always);    // without `always` only when the last one is a day old and something changed
    QVariantList restore(const QString &path, bool *good); // adds and sets, removes nothing; returns the windows that were open
    QString pathOf(const QString &file) const; // of one in list(), or empty

private:
    QVariantMap contents() const;
    Core *m_core;
    Store *m_store;
    QString m_folder;
    QTimer m_timer;
};
