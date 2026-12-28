#include "claude.h"
#include <QBuffer>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocalSocket>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTimer>
#include <QUuid>
#include <csignal>
#include <poll.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

using namespace Qt::StringLiterals;

static QByteArray resource(const QString &name)
{
    QFile file(u":/claude/"_s + name);
    if (!file.open(QIODevice::ReadOnly))
        qWarning() << "asheronweb: missing" << file.fileName();
    return file.readAll();
}

static QByteArray compact(const QJsonObject &o) { return QJsonDocument(o).toJson(QJsonDocument::Compact); }

static void leaveWithUs() { prctl(PR_SET_PDEATHSIG, SIGTERM); } // also when the browser is killed

Claude::Claude(QObject *parent) : QObject(parent) {}

Claude::~Claude() { end(); delete m_login; delete m_check; }

QString Claude::program()
{
    const QString found = QStandardPaths::findExecutable(u"claude"_s);
    // The desktop session does not search the folders in the home folder, but that is where its installer puts it.
    return !found.isEmpty() ? found : QStandardPaths::findExecutable(u"claude"_s, {QDir::homePath() + u"/.local/bin"_s, QDir::homePath() + u"/.claude/local"_s, QDir::homePath() + u"/.npm-global/bin"_s});
}

void Claude::setWorking(bool on)
{
    if (m_working == on)
        return;
    m_working = on;
    emit workingChanged();
}

void Claude::setModel(const QString &model)
{
    if (m_model == model || model.isEmpty())
        return;
    m_model = model;
    if (m_process)
        write({{u"type"_s, u"control_request"_s}, {u"request_id"_s, u"model"_s}, {u"request"_s, QJsonObject{{u"subtype"_s, u"set_model"_s}, {u"model"_s, model}}}});
    emit modelChanged();
}

bool Claude::start()
{
    if (m_process)
        return true;
    const QString claude = program();
    if (claude.isEmpty()) {
        emit problem(u"missing"_s, {});
        return false;
    }
    m_server = std::make_unique<QLocalServer>();
    m_server->setSocketOptions(QLocalServer::UserAccessOption);
    QString folder = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    const QString socket = folder + u"/asheronweb-claude-"_s + QUuid::createUuid().toString(QUuid::Id128);
    if (!m_server->listen(socket)) {
        emit problem(u"error"_s, u"The tools for Claude could not start: %1"_s.arg(m_server->errorString()));
        return false;
    }
    connect(m_server.get(), &QLocalServer::newConnection, this, [this] {
        QLocalSocket *s = m_server->nextPendingConnection();
        if (m_tools) // only the process started here
            return s->deleteLater();
        m_tools = s;
        connect(s, &QLocalSocket::readyRead, this, [this, s] {
            while (s->canReadLine()) {
                const QJsonObject out = reply(QJsonDocument::fromJson(s->readLine()).object());
                if (!out.isEmpty())
                    tell(out);
            }
        });
        connect(s, &QLocalSocket::disconnected, s, &QObject::deleteLater);
    });

    const QJsonObject tools{{u"mcpServers"_s, QJsonObject{{u"browser"_s, QJsonObject{{u"type"_s, u"stdio"_s},
        {u"command"_s, QCoreApplication::applicationFilePath()}, {u"args"_s, QJsonArray{u"--claude-tools"_s, socket}}}}}}};
    auto *p = new QProcess(this);
    m_process = p;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(u"MCP_TOOL_TIMEOUT"_s, u"3600000"_s); // a question to the person may stay open for a while
    env.insert(u"CLAUDE_CODE_DISABLE_AUTO_MEMORY"_s, u"1"_s);
    p->setProcessEnvironment(env);
    const QString work = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + u"/claude"_s; // stays empty
    QDir().mkpath(work);
    p->setWorkingDirectory(work);
    p->setChildProcessModifier(leaveWithUs);
    connect(p, &QProcess::readyReadStandardOutput, this, [this, p] {
        while (p == m_process && p->canReadLine())
            hear(QJsonDocument::fromJson(p->readLine()).object());
    });
    connect(p, &QProcess::errorOccurred, this, [this, p](QProcess::ProcessError e) {
        if (p == m_process && e == QProcess::FailedToStart) {
            end();
            emit problem(u"error"_s, u"Claude Code could not be started."_s);
        }
    });
    connect(p, &QProcess::finished, this, [this, p] {
        if (p != m_process)
            return;
        const QString why = QString::fromUtf8(p->readAllStandardError()).trimmed().right(400);
        const bool was = m_working;
        end();
        if (was)
            emit problem(u"error"_s, u"Claude Code stopped unexpectedly. "_s + why);
    });
    // No built-in tools (files, commands), no settings, plugins or other servers of the person: only the browser's own tools.
    p->start(claude, {u"-p"_s, u"--input-format"_s, u"stream-json"_s, u"--output-format"_s, u"stream-json"_s, u"--verbose"_s, u"--include-partial-messages"_s,
        u"--restricted"_s, u"--setting-sources"_s, QString(), u"--tools"_s, QString(), u"--strict-mcp-config"_s, u"--mcp-config"_s, QString::fromUtf8(compact(tools)),
        u"--allowedTools"_s, u"mcp__browser"_s, u"--permission-prompts"_s, u"none"_s, u"--no-session-persistence"_s, u"--disable-slash-commands"_s,
        u"--model"_s, m_model, u"--system-prompt"_s, QString::fromUtf8(resource(u"prompt.txt"_s))});
    return m_process != nullptr;
}

void Claude::end()
{
    drop();
    if (QProcess *p = m_process) {
        m_process = nullptr;
        p->disconnect(this);
        p->closeWriteChannel();
        p->terminate();
        if (QCoreApplication::closingDown() || !parent()) {
            if (!p->waitForFinished(1500))
                p->kill();
            p->deleteLater();
        } else {
            p->setParent(QCoreApplication::instance());
            connect(p, &QProcess::finished, p, &QObject::deleteLater);
            QTimer::singleShot(3000, p, &QProcess::kill);
        }
    }
    delete m_tools;
    m_server.reset();
    m_stopping = false;
    setWorking(false);
}

void Claude::write(const QJsonObject &message)
{
    if (m_process)
        m_process->write(compact(message) + '\n');
}

void Claude::send(const QString &text)
{
    if (m_working || !start())
        return;
    m_spoke = false;
    setWorking(true);
    write({{u"type"_s, u"user"_s}, {u"message"_s, QJsonObject{{u"role"_s, u"user"_s}, {u"content"_s, text}}}, {u"parent_tool_use_id"_s, QJsonValue::Null}, {u"session_id"_s, QString()}});
}

void Claude::stop()
{
    if (!m_working || m_stopping)
        return;
    m_stopping = true;
    write({{u"type"_s, u"control_request"_s}, {u"request_id"_s, u"stop"_s}, {u"request"_s, QJsonObject{{u"subtype"_s, u"interrupt"_s}}}});
    for (const int call : m_calls.keys())
        answer(call, u"The person stopped this."_s, true);
    drop();
}

void Claude::reset()
{
    end();
    cancelSignIn();
}

void Claude::cancelSignIn()
{
    if (!m_login)
        return;
    m_login->disconnect(this);
    delete m_login;
    emit signingInChanged();
}

void Claude::setAccount(const QString &account)
{
    if (m_account == account)
        return;
    m_account = account;
    emit accountChanged();
}

void Claude::checkAccount()
{
    if (m_check)
        return;
    const QString claude = program();
    if (claude.isEmpty())
        return setAccount(u"missing"_s);
    m_check = new QProcess(this);
    connect(m_check, &QProcess::finished, this, [this] {
        const QJsonValue in = QJsonDocument::fromJson(m_check->readAllStandardOutput())[u"loggedIn"_s];
        m_check->deleteLater();
        m_check = nullptr;
        if (in.isBool()) // an older Claude Code may not know the question: then the first message shows it
            setAccount(in.toBool() ? u"in"_s : u"out"_s);
    });
    connect(m_check, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (e == QProcess::FailedToStart && m_check) {
            m_check->deleteLater();
            m_check = nullptr;
        }
    });
    m_check->setStandardErrorFile(QProcess::nullDevice());
    m_check->setStandardInputFile(QProcess::nullDevice());
    m_check->setChildProcessModifier(leaveWithUs);
    QTimer::singleShot(20000, m_check, &QProcess::kill);
    m_check->start(claude, {u"auth"_s, u"status"_s, u"--json"_s});
}

void Claude::drop()
{
    m_calls.clear();
    emit dropped();
}

void Claude::hear(const QJsonObject &m)
{
    const QString type = m[u"type"_s].toString();
    if (type == u"stream_event") {
        const QJsonObject event = m[u"event"_s].toObject(), delta = event[u"delta"_s].toObject();
        if (delta[u"type"_s].toString() == u"text_delta" && !m_stopping) {
            m_spoke = true;
            emit text(delta[u"text"_s].toString());
        }
    } else if (type == u"assistant") {
        const QString error = m[u"error"_s].toString();
        for (const QJsonValue &v : m[u"message"_s].toObject()[u"content"_s].toArray()) {
            const QString thought = v[u"thinking"_s].toString().trimmed();
            if (!thought.isEmpty() && !m_stopping)
                emit note(thought);
        }
        if (error == u"authentication_failed" || error == u"oauth_org_not_allowed") {
            end(); // it reads the new sign-in when it starts again
            setAccount(u"out"_s);
            emit problem(u"signin"_s, {});
        }
    } else if (type == u"result") {
        const bool stopped = m_stopping, failed = m[u"is_error"_s].toBool() || m[u"subtype"_s].toString() != u"success";
        const QString result = m[u"result"_s].toString();
        m_stopping = false;
        drop();
        if (!stopped && failed) {
            QStringList errors;
            for (const QJsonValue &e : m[u"errors"_s].toArray())
                errors << e.toString();
            emit problem(u"error"_s, !result.isEmpty() ? result : !errors.isEmpty() ? errors.join(u' ').left(400) : u"Claude could not finish this answer."_s);
        } else if (!stopped && !m_spoke && !result.isEmpty()) {
            emit text(result);
        }
        setWorking(false);
        emit finished();
    }
}

void Claude::signIn(bool console)
{
    if (m_login)
        return;
    const QString claude = program();
    if (claude.isEmpty())
        return emit problem(u"missing"_s, {});
    m_login = new QProcess(this);
    connect(m_login, &QProcess::finished, this, [this](int code) {
        m_login->deleteLater();
        m_login = nullptr;
        emit signingInChanged();
        if (code != 0)
            emit problem(u"signin"_s, u"The sign-in did not finish."_s);
        else
            checkAccount();
    });
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(u"BROWSER"_s, QCoreApplication::applicationFilePath()); // the page opens here, not in another browser
    m_login->setProcessEnvironment(env);
    m_login->setChildProcessModifier(leaveWithUs);
    m_login->setStandardInputFile(QProcess::nullDevice());
    m_login->start(claude, {u"auth"_s, u"login"_s, console ? u"--console"_s : u"--claudeai"_s});
    emit signingInChanged();
}

// ---- the tools, in the Model Context Protocol: one JSON message per line

int Claude::bridge(const char *path)
{
    sockaddr_un address{};
    address.sun_family = AF_UNIX;
    const int s = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (s < 0 || strlen(path) >= sizeof address.sun_path)
        return 1;
    strcpy(address.sun_path, path);
    if (::connect(s, reinterpret_cast<sockaddr *>(&address), sizeof address) != 0)
        return 1;
    pollfd both[2] = {{0, POLLIN, 0}, {s, POLLIN, 0}};
    char data[65536];
    while (poll(both, 2, -1) > 0) {
        for (int i = 0; i < 2; ++i) {
            if (!both[i].revents)
                continue;
            const ssize_t n = read(both[i].fd, data, sizeof data);
            if (n <= 0)
                return 0;
            for (ssize_t done = 0; done < n;) {
                const ssize_t w = ::write(i ? 1 : s, data + done, n - done);
                if (w <= 0)
                    return 0;
                done += w;
            }
        }
    }
    return 0;
}

void Claude::tell(const QJsonObject &message)
{
    if (m_tools)
        m_tools->write(compact(message) + '\n');
}

QJsonObject Claude::reply(const QJsonObject &request)
{
    const QJsonValue id = request[u"id"_s];
    const QString method = request[u"method"_s].toString();
    const QJsonObject with = request[u"params"_s].toObject();
    if (id.isUndefined() || id.isNull())
        return {}; // a notice
    const auto good = [&](const QJsonObject &result) { return QJsonObject{{u"jsonrpc"_s, u"2.0"_s}, {u"id"_s, id}, {u"result"_s, result}}; };
    const auto bad = [&](int code, const QString &text) { return QJsonObject{{u"jsonrpc"_s, u"2.0"_s}, {u"id"_s, id}, {u"error"_s, QJsonObject{{u"code"_s, code}, {u"message"_s, text}}}}; };
    static const QJsonArray tools = QJsonDocument::fromJson(resource(u"tools.json"_s)).array();
    if (method == u"initialize")
        return good({{u"protocolVersion"_s, with[u"protocolVersion"_s]}, {u"capabilities"_s, QJsonObject{{u"tools"_s, QJsonObject()}}},
            {u"serverInfo"_s, QJsonObject{{u"name"_s, u"asheronweb"_s}, {u"version"_s, QStringLiteral(ASHERONWEB_VERSION)}}}});
    if (method == u"ping")
        return good({});
    if (method == u"tools/list")
        return good({{u"tools"_s, tools}});
    if (method != u"tools/call")
        return bad(-32601, u"Unknown method"_s);

    const QString name = with[u"name"_s].toString();
    const QJsonObject given = with[u"arguments"_s].toObject();
    for (const QJsonValue &tool : tools) {
        if (tool[u"name"_s].toString() != name)
            continue;
        const QJsonObject shape = tool[u"inputSchema"_s].toObject(), known = shape[u"properties"_s].toObject();
        for (const QJsonValue &r : shape[u"required"_s].toArray())
            if (!given.contains(r.toString()))
                return bad(-32602, u"%1 is missing"_s.arg(r.toString()));
        for (auto i = given.begin(); i != given.end(); ++i) {
            const QString type = known[i.key()].toObject()[u"type"_s].toString();
            const bool fits = type == u"integer" ? i->isDouble() && i->toDouble() == i->toInt(-1) : type == u"boolean" ? i->isBool() : type == u"string" ? i->isString() : false;
            if (!fits)
                return bad(-32602, u"%1 is not valid"_s.arg(i.key()));
        }
        if (m_stopping || !m_working)
            return bad(-32000, u"The person stopped this."_s);
        const int call = m_next++;
        m_calls[call] = id;
        emit called(call, name, given.toVariantMap());
        return {};
    }
    return bad(-32602, u"Unknown tool"_s);
}

void Claude::answer(int call, const QString &text, bool failed)
{
    if (!m_calls.contains(call))
        return;
    tell({{u"jsonrpc"_s, u"2.0"_s}, {u"id"_s, m_calls.take(call)}, {u"result"_s, QJsonObject{{u"content"_s, QJsonArray{QJsonObject{{u"type"_s, u"text"_s}, {u"text"_s, text}}}}, {u"isError"_s, failed}}}});
}

void Claude::answerImage(int call, const QVariant &image, const QString &text)
{
    QImage picture = image.value<QImage>();
    if (picture.isNull())
        return answer(call, u"The page could not be captured."_s, true);
    if (qMax(picture.width(), picture.height()) > 1500)
        picture = picture.scaled(1500, 1500, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    QByteArray data;
    QBuffer buffer(&data);
    buffer.open(QIODevice::WriteOnly);
    picture.convertToFormat(QImage::Format_RGB888).save(&buffer, "JPEG", 82);
    if (!m_calls.contains(call))
        return;
    tell({{u"jsonrpc"_s, u"2.0"_s}, {u"id"_s, m_calls.take(call)}, {u"result"_s, QJsonObject{{u"content"_s, QJsonArray{
        QJsonObject{{u"type"_s, u"text"_s}, {u"text"_s, text}}, QJsonObject{{u"type"_s, u"image"_s}, {u"data"_s, QString::fromLatin1(data.toBase64())}, {u"mimeType"_s, u"image/jpeg"_s}}}}}}});
}

QString Claude::script(const QString &op, const QVariantMap &with) const
{
    static const QString hands = QString::fromUtf8(resource(u"hands.js"_s)).trimmed();
    return hands + u'(' + QString::fromUtf8(QJsonDocument(QJsonArray{op}).toJson(QJsonDocument::Compact)).mid(1).chopped(1) + u',' + QString::fromUtf8(compact(QJsonObject::fromVariantMap(with))) + u')';
}

QString Claude::html(const QString &markdown)
{
    QTextDocument doc;
    doc.setMarkdown(markdown, QTextDocument::MarkdownFeatures(QTextDocument::MarkdownDialectGitHub) | QTextDocument::MarkdownNoHTML);
    // A picture would be fetched from wherever it points to, which could carry off what Claude has read.
    for (QTextBlock b = doc.begin(); b.isValid(); b = b.next()) {
        for (bool again = true; again;) {
            again = false;
            for (auto i = b.begin(); !i.atEnd(); ++i) {
                const QTextFragment f = i.fragment();
                if (!f.charFormat().isImageFormat())
                    continue;
                QTextCursor c(&doc);
                c.setPosition(f.position());
                c.setPosition(f.position() + f.length(), QTextCursor::KeepAnchor);
                c.removeSelectedText();
                again = true;
                break;
            }
        }
    }
    QString out = doc.toHtml();
    static const QRegularExpression body(u"<body[^>]*>"_s), large(u"font-size:(xx|x)-large"_s), picture(u"<img[^>]*>"_s);
    return out.replace(body, u"<body>"_s).replace(large, u"font-size:large"_s).remove(picture);
}
