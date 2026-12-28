#pragma once
#include <QColor>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>

// The look, read from the live AsheronOS theme and followed while it changes. Without AsheronOS the built-in values hold.
class Theme : public QObject
{
    Q_OBJECT
#define COLOUR(name) Q_PROPERTY(QColor name MEMBER name NOTIFY changed)
    COLOUR(bg) COLOUR(panel) COLOUR(raised) COLOUR(hover) COLOUR(press) COLOUR(border)
    COLOUR(fg) COLOUR(dim) COLOUR(accent) COLOUR(onAccent) COLOUR(green)
#undef COLOUR
    Q_PROPERTY(QString font MEMBER font NOTIFY changed)
    Q_PROPERTY(QString icons MEMBER icons CONSTANT)
    Q_PROPERTY(bool calm MEMBER calm NOTIFY changed)      // Settings > AsheronOS > calm mode: no movement
    Q_PROPERTY(qreal scale MEMBER scale NOTIFY changed)
    Q_PROPERTY(int radius MEMBER radius CONSTANT)
public:
    explicit Theme(const QString &configDir, QObject *parent = nullptr);
    Q_INVOKABLE int px(qreal n) const { return qRound(n * scale); }
    QByteArray css() const; // the same colours for the asheron:// pages

    QColor bg, panel, raised, hover, press, border, fg, dim, accent, onAccent, green;
    QString font, icons = QStringLiteral("Material Symbols Rounded");
    bool calm = false;
    qreal scale = 1;
    int radius = 8;

signals:
    void changed();

private:
    void read();
    void watch();
    QString m_colours, m_prefs, m_pack;
    QFileSystemWatcher m_watcher;
    QTimer m_again;
};
