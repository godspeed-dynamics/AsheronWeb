#include "core.h"
#include "claude.h"
#include "nav.h"
#include "store.h"
#include "theme.h"
#include "translator.h"
#include "vault.h"
#include "portable.h"
#include "apps.h"
#include <QTemporaryDir>
#include <QtTest>

using namespace Qt::StringLiterals;

class TestCore : public QObject
{
    Q_OBJECT
    static void write(const QString &path, const QByteArray &text)
    {
        QDir().mkpath(QFileInfo(path).path());
        QFile f(path);
        QVERIFY(f.open(QIODevice::WriteOnly) && f.write(text) == text.size());
    }

private slots:
    void typed_data()
    {
        QTest::addColumn<QString>("want");
        const std::pair<const char *, const char *> rows[] = {
            {"example.com", "https://example.com"},
            {"  example.com/a?b=c ", "https://example.com/a?b=c"},
            {"http://example.com", "http://example.com"},
            {"localhost:3000/x", "http://localhost:3000/x"},
            {"192.168.1.1", "http://192.168.1.1"},
            {"[::1]:80", "http://[::1]:80"},
            {"nas:8080", "http://nas:8080"},
            {"example.com:8443", "https://example.com:8443"},
            {"asheron://history", "asheron://history"},
            {"rust", "https://s.test/?q=rust"},
            {"what is rust.lang", "https://s.test/?q=what%20is%20rust.lang"},
            {"?example.com", "https://s.test/?q=example.com"},
            {"c++ & c", "https://s.test/?q=c%2B%2B%20%26%20c"},
            {"3.14", "https://s.test/?q=3.14"},
            {"javascript:alert(1)", "https://s.test/?q=javascript%3Aalert%281%29"},
            {"wait...", "https://s.test/?q=wait..."},
            {"me@example.com", "https://s.test/?q=me%40example.com"},
            {"100%", "https://s.test/?q=100%25"},
        };
        for (const auto &[typed, want] : rows)
            QTest::newRow(typed) << QString::fromLatin1(want);
    }
    void typed()
    {
        QFETCH(QString, want);
        QCOMPARE(nav::resolve(QString::fromLatin1(QTest::currentDataTag()), u"https://s.test/?q=%s"_s).toEncoded(), want.toLatin1());
    }

    void downloadNamesStayInTheFolder()
    {
        QCOMPARE(nav::fileName(u"../../.bashrc"_s), u"bashrc"_s);
        QCOMPARE(nav::fileName(u"a\\b\\c.exe"_s), u"c.exe"_s);
        QCOMPARE(nav::fileName(u"/"_s), u"download"_s);
        QCOMPARE(nav::fileName(u".."_s), u"download"_s);
        const QString lang = nav::fileName(QString(300, u'x') + u".pdf"_s);
        QVERIFY(lang.size() == 200 && lang.endsWith(u".pdf"_s));
        QTemporaryDir dir;
        write(dir.filePath(u"a.tar.gz"_s), "1");
        write(dir.filePath(u"b"_s), "1");
        QCOMPARE(nav::freeName(dir.path(), u"a.tar.gz"_s), u"a (1).tar.gz"_s);
        QCOMPARE(nav::freeName(dir.path(), u"b"_s), u"b (1)"_s);
        QCOMPARE(nav::freeName(dir.path(), u"c.txt"_s), u"c.txt"_s);
    }

    void suggestions()
    {
        QTemporaryDir dir;
        Store s(dir.filePath(u"t.db"_s));
        for (const char *u : {"https://a.test/100%25", "https://b.test/rust-book", "https://c.test/rust", "https://c.test/rust", "asheron://home"})
            s.visit(QUrl(QString::fromLatin1(u)), {});
        s.setTitle(QUrl(u"https://b.test/rust-book"_s), u"The Book"_s);
        auto find = [&](const QString &t) {
            QStringList l;
            for (const QVariant &v : s.suggest(t, 9))
                l << v.toMap()[u"url"_s].toString();
            return l;
        };
        QCOMPARE(find(u"%"_s), QStringList{u"https://a.test/100%25"_s});
        QCOMPARE(find(u"rust the"_s), QStringList{u"https://b.test/rust-book"_s});
        QCOMPARE(find(u"rust"_s), (QStringList{u"https://c.test/rust"_s, u"https://b.test/rust-book"_s}));
        s.addBookmark(QUrl(u"https://b.test/rust-book"_s), u"The Book"_s);
        QCOMPARE(find(u"rust"_s), (QStringList{u"https://b.test/rust-book"_s, u"https://c.test/rust"_s}));
        QCOMPARE(s.complete(u"c.t"_s), u"est"_s);
        QCOMPARE(s.complete(u"c.test"_s), QString());
        QCOMPARE(s.complete(u"zzz"_s), QString());
        s.clearHistory(3600);
        QVERIFY(s.history({}, 9, 0).isEmpty());
    }

    void bookmarksSitesAndSession()
    {
        QTemporaryDir dir;
        {
            Store s(dir.filePath(u"t.db"_s));
            const QUrl u(u"https://a.test/"_s);
            s.addBookmark(u, u"A"_s);
            QVERIFY(s.isBookmarked(u));
            s.addBookmark(QUrl(u"javascript:alert(1)"_s), u"bad"_s);
            QCOMPARE(s.bookmarks().size(), 1);
            QCOMPARE(s.importBookmarks("nonsense"), -1);
            const QByteArray chrome =
                "{\"roots\":{\"bookmark_bar\":{\"type\":\"folder\",\"children\":["
                "{\"type\":\"url\",\"name\":\"A again\",\"url\":\"https://a.test/\"},"
                "{\"type\":\"folder\",\"children\":[{\"type\":\"url\",\"name\":\"B\",\"url\":\"https://b.test/\"}]},"
                "{\"type\":\"url\",\"name\":\"J\",\"url\":\"javascript:void 0\"}]}}}";
            QCOMPARE(s.importBookmarks(chrome), 1);
            s.removeBookmark(u);
            s.setSite(u"zoom"_s, u"a.test"_s, 1.5);
            s.saveSession({QVariantMap{{u"tabs"_s, QVariantList{u"x"_s}}}});
        }
        Store s(dir.filePath(u"t.db"_s));
        QCOMPARE(s.bookmarks().size(), 1);
        QCOMPARE(s.site(u"zoom"_s, u"a.test"_s).toDouble(), 1.5);
        s.setSite(u"zoom"_s, u"a.test"_s, {});
        QVERIFY(s.sites(u"zoom"_s).isEmpty());
        QCOMPARE(s.session().size(), 1);
    }

    void passwordFiles()
    {
        const auto l = Vault::readCsv("\xEF\xBB\xBFname,url,username,password,note\r\nx,https://a.test:8443/login?x=1,me,\"p,\"\"q\"\"\nr\",\r\ny,http://b.test/,,s3,\r\nz,android://c,me,x,\r\nn,https://d.test/,me,,\r\n");
        QCOMPARE(l.size(), 2);
        QCOMPARE(l[0].toMap()[u"origin"_s].toString(), u"https://a.test:8443"_s);
        QCOMPARE(l[0].toMap()[u"password"_s].toString(), u"p,\"q\"\nr"_s);
        QCOMPARE(l[1].toMap()[u"origin"_s].toString(), u"http://b.test"_s);
        QVERIFY(Vault::readCsv("not a password file\n1,2").isEmpty());
        QVERIFY(Vault::strong().size() >= 20 && Vault::strong() != Vault::strong());
    }

    void webAppEntry()
    {
        const QUrl url(u"https://a.test/x%20y?q=\"$(id)\"#z"_s);
        const QString e = QString::fromUtf8(Apps::entry(url, u"A\nExec=evil"_s, u"/i.png"_s, u"/b/asheronweb"_s, {}));
        QVERIFY(e.contains(u"\nName=A Exec=evil\n"_s));
        QCOMPARE(e.count(u"\nExec="_s), 1);
        QVERIFY(e.contains(u"x%%20y"_s) && e.contains(u"\\\\$(id)"_s));
        QCOMPARE(Apps::id(url), Apps::id(QUrl(u"https://a.test/x%20y?q=\"$(id)\""_s)));
    }

    void translationParts()
    {
        QStringList texts;
        for (int i = 0; i < 400; i++)
            texts << QString(100, u'a');
        int next = 0;
        for (const auto &[from, count] : Translator::parts(texts)) {
            QCOMPARE(from, next);
            QVERIFY(count > 0 && count <= 120);
            next += count;
        }
        QCOMPARE(next, 400);
        QVERIFY(Translator::parts({}).isEmpty());
        QCOMPARE(Translator::parts({QString(99999, u'a')}).size(), 1);
    }

    void readyMade()
    {
        QCOMPARE(Core::newer(u"v0.10.0"_s, u"0.9.3"_s), u"0.10.0"_s);
        QVERIFY(Core::newer(u"v0.3.0"_s, u"0.3.0"_s).isEmpty() && Core::newer(u"v0.2.9"_s, u"0.3.0"_s).isEmpty() && Core::newer({}, u"0.3.0"_s).isEmpty());
        QVERIFY(Portable::profile(u"/home/me/My apps/AsheronWeb-x86_64.AppImage"_s).contains(u"profile asheronweb \"/home/me/My apps/AsheronWeb-x86_64.AppImage\" flags=(unconfined) {"_s));
        for (const QString &bad : {u"/a\"b"_s, u"/a*"_s, u"/a\nb"_s, u"/{a,b}"_s, u"/@{HOME}/x"_s, u"relative"_s})
            QVERIFY(Portable::profile(bad).isEmpty());
        QTemporaryDir d;
        QVERIFY(!Portable::on());
        Portable::settle(d.path(), d.path());
        QVERIFY(QDir(d.path()).isEmpty());
        qputenv("ASHERONWEB_RUN", "/tmp/.mount_x/AppRun");
        qputenv("ASHERONWEB_FILE", "/home/me/My apps/A 100%.AppImage");
        QCOMPARE(Portable::run(), u"/tmp/.mount_x/AppRun"_s);
        qunsetenv("ASHERONWEB_RUN");
        qunsetenv("ASHERONWEB_FILE");
    }

    void ownSearch()
    {
        QCOMPARE(nav::resolve(u"c++ & rust?"_s, Core::OWN_SEARCH), QUrl(u"asheron://search/?q=c%2B%2B%20%26%20rust%3F"_s));
        QCOMPARE(nav::resolve(u"archlinux.org"_s, Core::OWN_SEARCH), QUrl(u"https://archlinux.org"_s));
        QVERIFY(!nav::isWeb(QUrl(Core::OWN_SEARCH)));
    }

    void savedChats()
    {
        QTemporaryDir dir;
        Store s(dir.filePath(u"t.db"_s));
        const QVariantList lines{QVariantMap{{u"who"_s, u"you"_s}, {u"body"_s, u"a'b \"c\" <d>"_s}}};
        s.saveChat({}, u"no id"_s, lines);
        s.saveChat(u"1"_s, u"First"_s, lines);
        s.saveChat(u"2"_s, u"Second"_s, lines);
        s.saveChat(u"1"_s, u"Other title"_s, lines + lines);
        QCOMPARE(s.chats().size(), 2);
        QCOMPARE(s.chat(u"1"_s).size(), 2);
        QCOMPARE(s.chat(u"1"_s)[0].toMap()[u"body"_s].toString(), u"a'b \"c\" <d>"_s);
        s.forgetChat(u"1"_s);
        QVERIFY(s.chat(u"1"_s).isEmpty());
        QCOMPARE(s.chats()[0].toMap()[u"title"_s].toString(), u"Second"_s);
        s.forgetChat({});
        QVERIFY(s.chats().isEmpty());
    }

    void themeFollowsTheDesktop()
    {
        QTemporaryDir dir;
        const QString colours = dir.filePath(u"quickshell/win10/Theme.qml"_s);
        write(colours, "readonly property color accent: \"#112233\"\nreadonly property color bgSolid: \"#ff010203\"\n");
        Theme t(dir.path());
        QCOMPARE(t.accent, QColor(0x11, 0x22, 0x33));
        QCOMPARE(t.onAccent, t.fg); // light text on a dark accent
        QSignalSpy changed(&t, &Theme::changed);
        QFile::remove(colours);
        write(colours, "readonly property color accent: \"#f53d49\"\n");
        QVERIFY(changed.wait(3000));
        QCOMPARE(t.accent, QColor(0xf5, 0x3d, 0x49));
        QCOMPARE(t.onAccent, t.bg);
        QCOMPARE(Theme(u"/nonexistent"_s).accent, QColor(0xf5, 0x3d, 0x49));
    }

    void claudeAnswersAreSafeToShow()
    {
        const QString h = Claude::html(u"**bold** <img src='https://x.test/a'> ![p](https://x.test/b?secret) [ref][1] ![r][1]\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n[1]: https://x.test/c"_s);
        QVERIFY2(!h.contains(u"<img"_s), qPrintable(h));
        QVERIFY(h.contains(u"bold"_s) && h.contains(u"<table"_s) && h.contains(u"href=\"https://x.test/c\""_s));
    }

    void claudeTools()
    {
        Claude c;
        const auto call = [&](const QString &name, const QJsonObject &with) { return c.reply({{u"id"_s, 1}, {u"method"_s, u"tools/call"_s}, {u"params"_s, QJsonObject{{u"name"_s, name}, {u"arguments"_s, with}}}}); };
        QVERIFY(c.reply({{u"method"_s, u"notifications/initialized"_s}}).isEmpty());
        QCOMPARE(c.reply({{u"id"_s, 1}, {u"method"_s, u"server/discover"_s}})[u"error"_s][u"code"_s].toInt(), -32601);
        QCOMPARE(c.reply({{u"id"_s, 1}, {u"method"_s, u"tools/list"_s}})[u"result"_s][u"tools"_s].toArray().size(), 11);
        QCOMPARE(call(u"click"_s, {})[u"error"_s][u"code"_s].toInt(), -32602);
        QCOMPARE(call(u"click"_s, {{u"ref"_s, u"3"_s}})[u"error"_s][u"code"_s].toInt(), -32602);
        QCOMPARE(call(u"click"_s, {{u"ref"_s, 3}, {u"extra"_s, 1}})[u"error"_s][u"code"_s].toInt(), -32602);
        QCOMPARE(call(u"run"_s, {})[u"error"_s][u"code"_s].toInt(), -32602);
        QCOMPARE(call(u"click"_s, {{u"ref"_s, 3}})[u"error"_s][u"code"_s].toInt(), -32000); // no question is open
        QVERIFY(c.script(u"read"_s, {{u"size"_s, 5}}).endsWith(u"(\"read\",{\"size\":5})"_s));
    }
};

QTEST_MAIN(TestCore)
#include "test_core.moc"
