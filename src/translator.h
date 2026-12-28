#pragma once
#include <QJSValue>
#include <QObject>
#include <QQueue>
#include <QVariant>

// Translates the texts of a page with Claude Code, unchanged and with the person's own sign-in, like the Claude panel (claude.h).
// Each part is a question of its own without any tools; what comes back is only ever used as text.
class Translator : public QObject
{
    Q_OBJECT
public:
    explicit Translator(QObject *parent = nullptr) : QObject(parent) {}
    // each(JSON list of { i, t } or empty, problem) comes once per part; i counts in `texts`. problem: "", missing, signin or error.
    Q_INVOKABLE int start(const QStringList &texts, const QString &language, QJSValue each); // how many parts
    static QList<QPair<int, int>> parts(const QStringList &texts); // from, count: small first, so that something shows soon

private:
    struct Part { QStringList texts; int from; QString language; QJSValue each; bool again = false; };
    void next();
    void run(const Part &part);
    QQueue<Part> m_queue;
    int m_running = 0;
};
