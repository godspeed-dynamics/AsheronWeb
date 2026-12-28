#pragma once
#include <QJsonObject>
#include <QLocalServer>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QVariant>
#include <memory>

// One conversation with Claude, for one window. The answers come from Claude Code, run unchanged with the sign-in the person
// already has there: this browser never sees a password, key or token. All it lets Claude do are the tools in claude/tools.json,
// which QML carries out (qml/Hands.qml). Claude Code keeps nothing of a conversation; the panel saves what was said (Store::saveChat).
class Claude : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool working READ working NOTIFY workingChanged)
    Q_PROPERTY(QString model MEMBER m_model WRITE setModel NOTIFY modelChanged)
    Q_PROPERTY(bool signingIn READ signingIn NOTIFY signingInChanged)
    Q_PROPERTY(QString account READ account NOTIFY accountChanged) // in, out, missing (no Claude Code), or empty: not known yet
public:
    explicit Claude(QObject *parent = nullptr);
    ~Claude() override;

    bool working() const { return m_working; }
    bool signingIn() const { return m_login != nullptr; }
    QString account() const { return m_account; }
    void setModel(const QString &model);

    Q_INVOKABLE void send(const QString &text);
    Q_INVOKABLE void stop();   // ends the answer, keeps the conversation
    Q_INVOKABLE void reset();  // forgets the conversation
    Q_INVOKABLE void checkAccount(); // asks Claude Code whether somebody is signed in; who that is stays there
    Q_INVOKABLE void signIn(bool console = false); // Claude Code's own sign-in page, in a browser tab: a Claude plan, or a Console account
    Q_INVOKABLE void cancelSignIn();

    Q_INVOKABLE void answer(int call, const QString &text, bool failed = false);
    Q_INVOKABLE void answerImage(int call, const QVariant &image, const QString &text);
    Q_INVOKABLE QString script(const QString &op, const QVariantMap &with) const; // of claude/hands.js
    Q_INVOKABLE static QString html(const QString &markdown);                     // safe to show: no HTML, no pictures

    static QString program(); // where Claude Code is, or empty
    static int bridge(const char *socket); // what Claude Code starts to reach the tools: passes lines between it and the browser
    QJsonObject reply(const QJsonObject &request); // to a tool protocol message; empty if the answer comes later or not at all

signals:
    void workingChanged();
    void modelChanged();
    void signingInChanged();
    void accountChanged();
    void text(const QString &more);
    void note(const QString &text); // what Claude says it is doing, between steps
    void finished();
    void problem(const QString &kind, const QString &text); // kind: missing, signin, error
    void called(int call, const QString &tool, const QVariantMap &with);
    void dropped(); // every open call: nobody waits for it any more

private:
    bool start();
    void end();
    void setWorking(bool on);
    void setAccount(const QString &account);
    void hear(const QJsonObject &message);
    void write(const QJsonObject &message);
    void tell(const QJsonObject &message);
    void drop();
    QPointer<QProcess> m_process;
    QPointer<QProcess> m_login, m_check;
    QString m_account;
    std::unique_ptr<QLocalServer> m_server;
    QPointer<QLocalSocket> m_tools;
    QHash<int, QJsonValue> m_calls; // our number -> the number of the request
    int m_next = 1;
    QString m_model = QStringLiteral("opus");
    bool m_working = false, m_stopping = false, m_spoke = false;
};
