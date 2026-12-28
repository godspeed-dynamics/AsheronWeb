#include "nav.h"
#include <QDir>
#include <QFileInfo>
#include <QHostAddress>
#include <QRegularExpression>

using namespace Qt::StringLiterals;

namespace nav {

QUrl searchUrl(const QString &query, const QString &search)
{
    QString address = search;
    address.replace(u"%s"_s, QString::fromLatin1(QUrl::toPercentEncoding(query)));
    return QUrl(address);
}

QUrl resolve(const QString &typed, const QString &search)
{
    const QString text = typed.trimmed();
    if (text.startsWith(u'?'))
        return searchUrl(text.mid(1).trimmed(), search);
    static const QRegularExpression known(u"^(https?://|file://|asheron://|about:|view-source:|chrome://)"_s,
                                          QRegularExpression::CaseInsensitiveOption);
    if (known.match(text).hasMatch())
        return QUrl(text);
    if (text.startsWith(u'/') && QFileInfo::exists(text))
        return QUrl::fromLocalFile(text);
    static const QRegularExpression space(u"\\s"_s);
    if (text.isEmpty() || text.contains(space))
        return searchUrl(text, search);

    static const QRegularExpression ends(u"[/?#]"_s);
    const QString authority = text.section(ends, 0, 0);
    QString name = authority;
    bool port = false;
    const qsizetype colon = authority.lastIndexOf(u':');
    if (colon >= 0) {
        static const QRegularExpression digits(u"^[0-9]{1,5}$"_s);
        if (digits.match(authority.mid(colon + 1)).hasMatch()) {
            name = authority.left(colon);
            port = true;
        } else if (!authority.startsWith(u'[')) {
            return searchUrl(text, search);
        }
    }
    static const QRegularExpression ipv4(u"^\\d{1,3}(\\.\\d{1,3}){3}$"_s);
    const bool local = name.compare(u"localhost"_s, Qt::CaseInsensitive) == 0
        || name.endsWith(u".localhost"_s, Qt::CaseInsensitive)
        || (ipv4.match(name).hasMatch() && !QHostAddress(name).isNull())
        || (name.startsWith(u'[') && name.endsWith(u']') && !QHostAddress(name.mid(1, name.size() - 2)).isNull());
    static const QRegularExpression dots(u"^[^.@\\s]+(\\.[^.@\\s]+)*\\.(?!\\d+$)[^.@\\s]{2,}$"_s);
    const bool dotted = dots.match(name).hasMatch();
    if (local || (port && !name.isEmpty() && !dotted && !name.contains(u'@')))
        return QUrl(u"http://"_s + text);
    return dotted ? QUrl(u"https://"_s + text) : searchUrl(text, search);
}

bool isWeb(const QUrl &url)
{
    return url.scheme() == u"http" || url.scheme() == u"https";
}

QString host(const QUrl &url)
{
    if (!isWeb(url))
        return {};
    const QString h = url.host().toLower();
    return h.startsWith(u"www.") ? h.mid(4) : h;
}

QString fileName(const QString &suggested)
{
    static const QRegularExpression slash(u"[/\\\\]"_s), control(u"[\\x00-\\x1f\\x7f]"_s), dot(u"^\\.+"_s);
    QString name = suggested.section(slash, -1);
    name.remove(control);
    name = name.trimmed();
    name.remove(dot);
    while (name.toUtf8().size() > 200) // keep the ending, which says what the file is
        name.remove(qMax(0, name.lastIndexOf(u'.') > 0 && name.size() - name.lastIndexOf(u'.') < 16 ? name.lastIndexOf(u'.') - 1 : name.size() - 1), 1);
    return name.isEmpty() ? u"download"_s : name;
}

QString freeName(const QString &folder, const QString &name)
{
    const QDir dir(folder);
    if (!dir.exists(name))
        return name;
    static const QRegularExpression split(u"^(.+?)((?:\\.tar)?\\.[^.]{1,10})?$"_s);
    const auto m = split.match(name);
    for (int i = 1;; ++i) {
        const QString next = u"%1 (%2)%3"_s.arg(m.captured(1)).arg(i).arg(m.captured(2));
        if (!dir.exists(next))
            return next;
    }
}
}
