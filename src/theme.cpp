#include "theme.h"
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <cmath>

using namespace Qt::StringLiterals;

static QByteArray contents(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

static qreal luminance(const QColor &c)
{
    auto part = [](qreal v) { return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * part(c.redF()) + 0.7152 * part(c.greenF()) + 0.0722 * part(c.blueF());
}

static QColor mix(const QColor &a, const QColor &b, qreal t)
{
    return QColor::fromRgbF(a.redF() + (b.redF() - a.redF()) * t, a.greenF() + (b.greenF() - a.greenF()) * t, a.blueF() + (b.blueF() - a.blueF()) * t);
}

Theme::Theme(const QString &configDir, QObject *parent)
    : QObject(parent), m_colours(configDir + u"/quickshell/win10/Theme.qml"_s), m_prefs(configDir + u"/AsheronOS/prefs.json"_s),
      m_pack(configDir + u"/AsheronOS/current/theme.json"_s)
{
    // Theme changes touch several files, and some are replaced instead of written: wait a moment, then watch the new ones.
    m_again.setSingleShot(true);
    m_again.setInterval(250);
    connect(&m_again, &QTimer::timeout, this, [this] { watch(); read(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_again, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_again, qOverload<>(&QTimer::start));
    watch();
    read();
}

void Theme::watch()
{
    for (const QString &file : {m_colours, m_prefs, m_pack})
        for (const QString &path : {file, QFileInfo(file).path()})
            if (QFileInfo::exists(path) && !m_watcher.files().contains(path) && !m_watcher.directories().contains(path))
                m_watcher.addPath(path);
}

void Theme::read()
{
    const QByteArray before = css() + (calm ? "1" : "0");
    QHash<QString, QColor> found;
    static const QRegularExpression line(u"readonly property color (\\w+)\\s*:\\s*\"(#[0-9a-fA-F]{6,8})\""_s);
    for (auto i = line.globalMatch(QString::fromUtf8(contents(m_colours))); i.hasNext();) {
        const auto m = i.next();
        found[m.captured(1)] = QColor(m.captured(2));
    }
    auto pick = [&](const char *name, const char *otherwise) {
        QColor c = found.value(QString::fromLatin1(name), QColor(otherwise));
        c.setAlpha(255);
        return c;
    };
    bg = pick("bgSolid", "#0d0c0c");
    panel = pick("panel", "#131212");
    raised = pick("raised", "#181616");
    hover = pick("hover", "#1e1b1c");
    press = pick("press", "#252222");
    border = pick("border", "#2b2728");
    fg = pick("fg", "#eceae2");
    accent = pick("accent", "#f53d49");
    green = pick("green", "#7acd8f");
    onAccent = luminance(accent) > 0.18 ? bg : fg;

    const QJsonObject prefs = QJsonDocument::fromJson(contents(m_prefs)).object();
    const QColor grey = pick("subfgBase", "#aea8a9");
    dim = prefs[u"bright"].toBool(true) ? mix(grey, fg, 0.45) : grey;
    calm = prefs[u"calm"].toBool();
    const QString size = prefs[u"textSize"].toString();
    scale = size == u"small" ? 0.9 : size == u"large" ? 1.18 : 1;

    font = QJsonDocument::fromJson(contents(m_pack)).object()[u"font"].toString(u"Chakra Petch"_s);
    if (!QFontDatabase::hasFamily(font))
        font = QFontDatabase::systemFont(QFontDatabase::GeneralFont).family();
    if (before != css() + (calm ? "1" : "0"))
        emit changed();
}

QByteArray Theme::css() const
{
    QString family = font;
    family.remove(QRegularExpression(u"[^\\w \\-]"_s));
    return u":root{--bg:%1;--panel:%2;--raised:%3;--hover:%4;--line:%5;--ink:%6;--dim:%7;--red:%8;--on-red:%9;"_s
        .arg(bg.name(), panel.name(), raised.name(), hover.name(), border.name(), fg.name(), dim.name(), accent.name(), onAccent.name()).toUtf8()
        + u"--font:\"%1\";--size:%2px;--calm:%3}"_s.arg(family).arg(16 * scale).arg(calm ? 1 : 0).toUtf8();
}
