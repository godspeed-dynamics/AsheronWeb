#include "portable.h"
#include "apps.h"
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>

using namespace Qt::StringLiterals;

static QByteArray contents(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed() : QByteArray();
}

static void put(const QString &path, const QByteArray &text)
{
    if (contents(path) == text.trimmed())
        return;
    QDir().mkpath(QFileInfo(path).path());
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(text) != text.size() || !f.commit())
        qWarning() << "asheronweb: cannot write" << path;
}

bool Portable::on() { return !qEnvironmentVariableIsEmpty("ASHERONWEB_RUN"); }
QString Portable::run() { return on() ? qEnvironmentVariable("ASHERONWEB_RUN") : QCoreApplication::applicationFilePath(); }
QString Portable::file() { return on() ? qEnvironmentVariable("ASHERONWEB_FILE") : QCoreApplication::applicationFilePath(); }

void Portable::settle(const QString &menu, const QString &icons)
{
    if (!on())
        return;
    const QString path = menu + u"/dev.asheron.Web.desktop"_s;
    const QByteArray there = contents(path);
    if (!there.isEmpty() && !there.contains("X-AsheronWeb-Portable=true"))
        return; // a normal install has its own
    QFile picture(u":/dev.asheron.Web.svg"_s), entry(u":/dev.asheron.Web.desktop.in"_s);
    if (!picture.open(QIODevice::ReadOnly) || !entry.open(QIODevice::ReadOnly))
        return;
    put(icons + u"/hicolor/scalable/apps/dev.asheron.Web.svg"_s, picture.readAll());
    const QString program = Apps::quoted(file());
    QString text = QString::fromUtf8(entry.readAll());
    text.replace(u"@CMAKE_INSTALL_FULL_BINDIR@/asheronweb"_s, program);
    text.replace(u"\nIcon="_s, u"\nX-AsheronWeb-Portable=true\nIcon="_s);
    put(path, text.toUtf8());
}

Portable::Sandbox Portable::sandbox()
{
    if (contents(u"/proc/sys/user/max_user_namespaces"_s) == "0" || contents(u"/proc/sys/kernel/unprivileged_userns_clone"_s) == "0")
        return Sandbox::Off;
    if (contents(u"/proc/sys/kernel/apparmor_restrict_unprivileged_userns"_s) == "1" && contents(u"/proc/self/attr/current"_s) == "unconfined")
        return Sandbox::NeedsProfile;
    return Sandbox::Fine;
}

QString Portable::profile(const QString &file)
{
    static const QRegularExpression odd(u"[\"*?\\[\\]{}^\\\\@,\\x00-\\x1f]"_s);
    if (!file.startsWith(u'/') || file.contains(odd))
        return {};
    return u"# Lets AsheronWeb use the sandbox of its web pages. Made by AsheronWeb; safe to delete when it is gone.\n"
        "abi <abi/4.0>,\ninclude <tunables/global>\n\nprofile asheronweb \"%1\" flags=(unconfined) {\n  userns,\n}\n"_s.arg(file);
}

bool Portable::allow()
{
    const QString text = profile(QFileInfo(file()).canonicalFilePath());
    if (text.isEmpty())
        return false;
    QProcess p;
    p.start(u"pkexec"_s, {u"/bin/sh"_s, u"-c"_s, u"printf '%s' \"$1\" > /etc/apparmor.d/asheronweb && apparmor_parser -r /etc/apparmor.d/asheronweb"_s, u"sh"_s, text});
    return p.waitForFinished(-1) && p.exitStatus() == QProcess::NormalExit && p.exitCode() == 0;
}
