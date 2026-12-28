#include "claude.h"
#include "core.h"
#include "pages.h"
#include "portable.h"
#include "shield.h"
#include "store.h"
#include "theme.h"
#include "translator.h"
#include "vault.h"
#include <QCommandLineParser>
#include <QCryptographicHash>
#include <QDir>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QProcess>
#include <QStandardPaths>
#include <QStyleHints>
#include <QTimer>
#include <QtWebEngineQuick>

using namespace Qt::StringLiterals;

static QString folder(const QString &path)
{
    if (!QDir().mkpath(path))
        qFatal("asheronweb: cannot create %s", qPrintable(path));
    QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return path;
}

class Gate : public QObject // for qml/Blocked.qml
{
    Q_OBJECT
public:
    Q_INVOKABLE bool allow()
    {
        if (!Portable::allow() || !QProcess::startDetached(Portable::file(), QCoreApplication::arguments().mid(1)))
            return false;
        QCoreApplication::exit(0); // the new permission counts for a new start
        return true;
    }
};

int main(int argc, char **argv)
{
    if (argc == 3 && qstrcmp(argv[1], "--claude-tools") == 0)
        return Claude::bridge(argv[2]);
    QCoreApplication::setApplicationName(u"asheronweb"_s);
    QCoreApplication::setApplicationVersion(Core::version());
    Pages::registerScheme();
    QtWebEngineQuick::initialize();
    // qt6ct has no light or dark, so sites would not know that this desktop is dark. The GTK theme plugin does, and it brings
    // the desktop's own file dialogs. Only for this process: programs started from here get the old value back.
    const QByteArray platformTheme = qgetenv("QT_QPA_PLATFORMTHEME");
    if (platformTheme.isEmpty() || platformTheme.startsWith("qt6ct") || platformTheme.startsWith("qt5ct"))
        qputenv("QT_QPA_PLATFORMTHEME", Portable::on() ? "xdgdesktopportal" : "gtk3");
    QGuiApplication app(argc, argv);
    platformTheme.isEmpty() ? qunsetenv("QT_QPA_PLATFORMTHEME") : qputenv("QT_QPA_PLATFORMTHEME", platformTheme);
    QGuiApplication::setApplicationDisplayName(u"AsheronWeb"_s);
    QGuiApplication::setDesktopFileName(u"dev.asheron.Web"_s);
    QGuiApplication::setWindowIcon(QIcon(u":/dev.asheron.Web.svg"_s));
    QGuiApplication::styleHints()->setColorScheme(Qt::ColorScheme::Dark); // sites that have a dark look use it
    QQuickStyle::setStyle(u"Basic"_s);
    if (Portable::on() && !QFontDatabase::hasFamily(u"Material Symbols Rounded"_s))
        QFontDatabase::addApplicationFont(QFileInfo(Portable::run()).path() + u"/fonts/icons.ttf"_s);

    QCommandLineParser parser;
    parser.setApplicationDescription(u"A web browser for AsheronOS"_s);
    parser.addHelpOption();
    parser.addVersionOption();
    const QCommandLineOption priv(u"private"_s, u"Open a window that keeps no history or cookies."_s);
    const QCommandLineOption profile(u"profile"_s, u"Keep everything in FOLDER, apart from your usual profile."_s, u"FOLDER"_s);
    const QCommandLineOption web(u"app"_s, u"Open ADDRESS in a window of its own, without tabs."_s, u"ADDRESS"_s);
    parser.addOptions({priv, profile, web});
    parser.addPositionalArgument(u"address"_s, u"Addresses, files or searches to open."_s, u"[address ...]"_s);
    parser.process(app);

    Folders folders;
    if (parser.isSet(profile)) {
        const QString base = QDir(parser.value(profile)).absolutePath();
        folders = {folder(base + u"/config"_s), folder(base + u"/data"_s), folder(base + u"/cache"_s), base + u"/menu"_s, base + u"/backups"_s, base};
    } else {
        folders = {folder(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/asheronweb"_s),
                   folder(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/asheronweb"_s),
                   folder(QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + u"/asheronweb"_s),
                   QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation), QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + u"/AsheronWeb backups"_s, {}};
    }

    // One process per profile: a second start hands its addresses to the first.
    QStringList addresses;
    for (const QString &a : parser.positionalArguments())
        addresses << (QFileInfo::exists(a) ? QUrl::fromLocalFile(QFileInfo(a).absoluteFilePath()).toString() : a);
    const QString name = u"asheronweb-"_s + QString::fromLatin1(QCryptographicHash::hash(folders.data.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
    {
        QLocalSocket other;
        other.connectToServer(name);
        if (other.waitForConnected(500)) {
            other.write(QJsonDocument(QJsonObject{{u"private"_s, parser.isSet(priv)}, {u"app"_s, parser.value(web)}, {u"open"_s, QJsonArray::fromStringList(addresses)}}).toJson(QJsonDocument::Compact));
            other.waitForBytesWritten(2000);
            other.disconnectFromServer();
            return 0;
        }
    }
    QLocalServer::removeServer(name);
    QLocalServer server;
    server.setSocketOptions(QLocalServer::UserAccessOption);
    if (!server.listen(name))
        qWarning() << "asheronweb: other starts cannot reach this one:" << server.errorString();

    Theme theme(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation));
    if (const auto sandbox = Portable::sandbox(); sandbox != Portable::Sandbox::Fine) {
        qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Theme", &theme);
        Gate gate;
        QQmlApplicationEngine engine;
        engine.setInitialProperties({{u"askable"_s, sandbox == Portable::Sandbox::NeedsProfile}, {u"gate"_s, QVariant::fromValue(&gate)}});
        server.close(); // a start after the permission is a new one
        engine.loadFromModule("AsheronWeb", "Blocked");
        return engine.rootObjects().isEmpty() ? 1 : app.exec();
    }
    if (!parser.isSet(profile))
        Portable::settle(folders.menu, QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + u"/icons"_s);
    Store store(folders.data + u"/asheronweb.db"_s);
    Shield shield(folders.cache, &store);
    shield.start(qEnvironmentVariableIsEmpty("ASHERONWEB_OFFLINE"));
    Core core(folders, &store, &shield, &theme);

    QObject::connect(&server, &QLocalServer::newConnection, &core, [&] {
        while (QLocalSocket *socket = server.nextPendingConnection())
            QObject::connect(socket, &QLocalSocket::disconnected, &core, [&core, socket] {
                const QJsonObject o = QJsonDocument::fromJson(socket->readAll()).object();
                socket->deleteLater();
                if (const QUrl app(o[u"app"].toString()); !app.isEmpty())
                    emit core.appRequested(app);
                else
                    emit core.openRequested(o[u"private"].toBool(), o[u"open"].toVariant().toStringList());
            });
    });

    qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Theme", &theme);
    qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Store", &store);
    qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Shield", &shield);
    qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Core", &core);
    Translator translator;
    qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Translator", &translator);
    qmlRegisterSingletonInstance("AsheronWeb.Core", 1, 0, "Vault", core.vault());
    qmlRegisterType<Claude>("AsheronWeb.Core", 1, 0, "Claude");
    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.setInitialProperties({{u"startPrivate"_s, parser.isSet(priv)}, {u"startWith"_s, addresses}, {u"startApp"_s, parser.value(web)}});
    engine.loadFromModule("AsheronWeb", "Main");
    QTimer daily;
    QObject::connect(&daily, &QTimer::timeout, &core, &Core::lookForUpdate);
    daily.start(24 * 3600 * 1000);
    QTimer::singleShot(15000, &core, &Core::lookForUpdate);
    return app.exec();
}

#include "main.moc"
