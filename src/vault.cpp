#include "vault.h"
#include <QJSEngine>
#include <QPointer>
#include <QRandomGenerator>
#include <QUrl>
#include <algorithm>
#include <memory>
#undef signals // glib uses the word
#include <libsecret/secret.h>

using namespace Qt::StringLiterals;

static const SecretSchema *schema()
{
    static const SecretSchema s = {"dev.asheron.Web.Login", SECRET_SCHEMA_NONE,
        {{"profile", SECRET_SCHEMA_ATTRIBUTE_STRING}, {"origin", SECRET_SCHEMA_ATTRIBUTE_STRING}, {"user", SECRET_SCHEMA_ATTRIBUTE_STRING}, {nullptr, SECRET_SCHEMA_ATTRIBUTE_STRING}},
        0, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, nullptr};
    return &s;
}

namespace {
struct Call { QPointer<Vault> vault; Vault::Then then; };
void answer(gpointer data, const QVariant &value)
{
    const std::unique_ptr<Call> call(static_cast<Call *>(data));
    if (call->vault && call->then)
        call->then(value);
}
bool failed(GError *error)
{
    if (!error)
        return false;
    qWarning() << "asheronweb: keyring:" << error->message;
    g_error_free(error);
    return true;
}
}

Vault::Vault(const QString &profile, QObject *parent) : QObject(parent), m_profile(profile.toUtf8()) {}

void Vault::list(const QString &origin, Then then)
{
    GHashTable *want = g_hash_table_new_full(g_str_hash, g_str_equal, nullptr, g_free);
    g_hash_table_insert(want, const_cast<char *>("profile"), g_strdup(m_profile.constData()));
    if (!origin.isEmpty())
        g_hash_table_insert(want, const_cast<char *>("origin"), g_strdup(origin.toUtf8().constData()));
    secret_password_searchv(schema(), want, SecretSearchFlags(SECRET_SEARCH_ALL | SECRET_SEARCH_UNLOCK), nullptr, [](GObject *, GAsyncResult *result, gpointer data) {
        GError *error = nullptr;
        GList *items = secret_password_search_finish(result, &error);
        if (failed(error))
            return answer(data, {});
        QVariantList found;
        for (GList *i = items; i; i = i->next) {
            GHashTable *has = secret_retrievable_get_attributes(SECRET_RETRIEVABLE(i->data));
            const auto text = [has](const char *key) { return QString::fromUtf8(static_cast<const char *>(g_hash_table_lookup(has, key))); };
            found << QVariantMap{{u"origin"_s, text("origin")}, {u"user"_s, text("user")}};
            g_hash_table_unref(has);
        }
        g_list_free_full(items, g_object_unref);
        std::sort(found.begin(), found.end(), [](const QVariant &a, const QVariant &b) {
            const QVariantMap x = a.toMap(), y = b.toMap();
            const QString p = QUrl(x[u"origin"_s].toString()).host(), q = QUrl(y[u"origin"_s].toString()).host();
            return p != q ? p < q : x[u"user"_s].toString() < y[u"user"_s].toString();
        });
        answer(data, found);
    }, new Call{this, std::move(then)});
    g_hash_table_unref(want);
}

void Vault::password(const QString &origin, const QString &user, Then then)
{
    secret_password_lookup(schema(), nullptr, [](GObject *, GAsyncResult *result, gpointer data) {
        GError *error = nullptr;
        gchar *text = secret_password_lookup_finish(result, &error);
        const QVariant found = failed(error) || !text ? QVariant() : QVariant(QString::fromUtf8(text));
        if (text)
            secret_password_free(text);
        answer(data, found);
    }, new Call{this, std::move(then)}, "profile", m_profile.constData(), "origin", origin.toUtf8().constData(), "user", user.toUtf8().constData(), nullptr);
}

void Vault::save(const QString &origin, const QString &user, const QString &password, Then then)
{
    const QByteArray label = u"AsheronWeb: %1 (%2)"_s.arg(QUrl(origin).host(), user).toUtf8();
    secret_password_store(schema(), SECRET_COLLECTION_DEFAULT, label.constData(), password.toUtf8().constData(), nullptr, [](GObject *, GAsyncResult *result, gpointer data) {
        GError *error = nullptr;
        const bool good = secret_password_store_finish(result, &error);
        answer(data, !failed(error) && good);
    }, new Call{this, std::move(then)}, "profile", m_profile.constData(), "origin", origin.toUtf8().constData(), "user", user.toUtf8().constData(), nullptr);
}

void Vault::forget(const QString &origin, const QString &user, Then then)
{
    secret_password_clear(schema(), nullptr, [](GObject *, GAsyncResult *result, gpointer data) {
        GError *error = nullptr;
        const bool good = secret_password_clear_finish(result, &error);
        answer(data, !failed(error) && good);
    }, new Call{this, std::move(then)}, "profile", m_profile.constData(), "origin", origin.toUtf8().constData(), "user", user.toUtf8().constData(), nullptr);
}

QVariantList Vault::readCsv(const QByteArray &csv)
{
    QList<QStringList> rows{{QString()}};
    bool quoted = false;
    QString text = QString::fromUtf8(csv);
    if (text.startsWith(QChar(0xfeff)))
        text.remove(0, 1);
    for (qsizetype i = 0; i < text.size(); i++) {
        const QChar c = text[i];
        if (quoted ? c == u'"' && i + 1 < text.size() && text[i + 1] == u'"' : false) { rows.last().last() += c; i++; }
        else if (c == u'"') quoted = !quoted;
        else if (!quoted && c == u',') rows.last() << QString();
        else if (!quoted && c == u'\n') rows << QStringList{QString()};
        else if (quoted || c != u'\r') rows.last().last() += c;
    }
    const QStringList head = rows.takeFirst();
    const auto url = head.indexOf(u"url"_s), user = head.indexOf(u"username"_s), pass = head.indexOf(u"password"_s);
    QVariantList logins;
    if (url < 0 || user < 0 || pass < 0)
        return logins;
    for (const QStringList &r : rows) {
        const QUrl u(r.value(url));
        if ((u.scheme() == u"https" || u.scheme() == u"http") && !u.host().isEmpty() && !r.value(pass).isEmpty())
            logins << QVariantMap{{u"origin"_s, u.scheme() + u"://"_s + u.host(QUrl::FullyEncoded) + (u.port() > 0 && u.port() != (u.scheme() == u"https" ? 443 : 80) ? u':' + QString::number(u.port()) : QString())},
                                  {u"user"_s, r.value(user)}, {u"password"_s, r.value(pass)}};
    }
    return logins;
}

void Vault::import(const QByteArray &csv, Then then)
{
    const auto logins = std::make_shared<QVariantList>(readCsv(csv));
    if (logins->isEmpty())
        return then(-1);
    const auto good = std::make_shared<int>(0);
    const auto next = std::make_shared<std::function<void(qsizetype)>>();
    *next = [=, this](qsizetype i) { // one after the other: the keyring takes its time
        if (i >= logins->size()) {
            then(*good);
            QMetaObject::invokeMethod(this, [next] { *next = {}; }, Qt::QueuedConnection); // ends the circle
            return;
        }
        const QVariantMap l = logins->at(i).toMap();
        save(l[u"origin"_s].toString(), l[u"user"_s].toString(), l[u"password"_s].toString(), [=](const QVariant &ok) { *good += ok.toBool(); (*next)(i + 1); });
    };
    (*next)(0);
}

QString Vault::strong()
{
    static const QString letters = u"abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"_s;
    QString s;
    for (int i = 0; i < 20; i++)
        s += i && i % 5 == 0 ? QString(u'-') + letters[QRandomGenerator::system()->bounded(letters.size())] : QString(letters[QRandomGenerator::system()->bounded(letters.size())]);
    // Many sites want one of each kind.
    return std::any_of(s.begin(), s.end(), [](QChar c) { return c.isDigit(); }) ? s : s + u'7';
}

static void call(QObject *self, QJSValue then, const QVariant &value) { then.call({qjsEngine(self)->toScriptValue(value)}); }

void Vault::users(const QString &origin, QJSValue then) { list(origin, [this, then](const QVariant &v) { call(this, then, v.toList()); }); }
void Vault::fetch(const QString &origin, const QString &user, QJSValue then) { password(origin, user, [this, then](const QVariant &v) { call(this, then, v.toString()); }); }
void Vault::keep(const QString &origin, const QString &user, const QString &pass, QJSValue then) { save(origin, user, pass, [this, then](const QVariant &v) { call(this, then, v); }); }

void Vault::compare(const QString &origin, const QString &user, const QString &pass, QJSValue then)
{
    list(origin, [=, this](const QVariant &found) {
        if (!found.isValid())
            return call(this, then, u"none"_s);
        const QVariantList logins = found.toList();
        if (std::none_of(logins.begin(), logins.end(), [&](const QVariant &l) { return l.toMap()[u"user"_s] == user; }))
            return call(this, then, u"new"_s);
        password(origin, user, [=, this](const QVariant &old) { call(this, then, old == pass ? u"same"_s : u"changed"_s); });
    });
}
