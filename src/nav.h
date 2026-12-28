#pragma once
#include <QString>
#include <QUrl>

// Turning what was typed into an address, and small helpers for addresses and file names.
namespace nav {
QUrl resolve(const QString &typed, const QString &search);   // an address if it looks like one, otherwise a search
QUrl searchUrl(const QString &query, const QString &search); // %s in `search` is replaced
QString host(const QUrl &url);                               // lower case, without www.; empty unless http(s)
bool isWeb(const QUrl &url);
QString fileName(const QString &suggested);                  // safe to create inside the download folder
QString freeName(const QString &folder, const QString &name); // "a.txt", or "a (1).txt" if that exists
}
