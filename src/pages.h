#pragma once
#include <QWebEngineUrlSchemeHandler>

class Core;

// The asheron:// pages (files in pages/) and the requests they make under /api/.
class Pages : public QWebEngineUrlSchemeHandler
{
    Q_OBJECT
public:
    Pages(Core *core, bool isPrivate, QObject *parent);
    static void registerScheme(); // before the application starts
    void requestStarted(QWebEngineUrlRequestJob *job) override;

    QVariant ask(const QString &what, const QUrl &url) const;           // GET
    QVariant act(const QString &what, const QVariantMap &with) const;   // POST; invalid = refused

private:
    Core *m_core;
    bool m_private;
};
