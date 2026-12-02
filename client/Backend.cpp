#include "Backend.h"

#include <QDate>
#include <QFileDialog>
#include <QClipboard>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QSettings>
#include <QTimer>
#include <QUuid>

#ifdef Q_OS_WASM
#include <emscripten.h>
#endif

Backend::Backend(QObject *parent) : QObject(parent)
{
#ifdef Q_OS_WASM
    // In the browser the web page is served by the inventory server itself.
    char *origin = emscripten_run_script_string("window.location.origin");
    m_serverUrl = QString::fromUtf8(origin);
#else
    m_serverUrl = QSettings().value(QStringLiteral("serverUrl"), QStringLiteral("http://localhost:8080")).toString();
#endif
}

bool Backend::serverUrlEditable() const
{
#ifdef Q_OS_WASM
    return false;
#else
    return true;
#endif
}

void Backend::setServerUrl(const QString &url)
{
    QString clean = url.trimmed();
    clean.remove(QLatin1Char(' '));
    while (clean.endsWith(QLatin1Char('/')))
        clean.chop(1);
    // "15.0.0.1:8090" typed without the scheme
    if (!clean.isEmpty() && !clean.startsWith(QLatin1String("http://"), Qt::CaseInsensitive)
        && !clean.startsWith(QLatin1String("https://"), Qt::CaseInsensitive))
        clean.prepend(QLatin1String("http://"));
    if (clean == m_serverUrl)
        return;
    m_serverUrl = clean;
    QSettings().setValue(QStringLiteral("serverUrl"), clean);
    emit serverUrlChanged();
}

QString Backend::lastUsername() const
{
    return QSettings().value(QStringLiteral("lastUsername")).toString();
}

void Backend::setBusy(bool busy, const QString &text)
{
    m_busy = busy;
    m_busyText = text;
    emit busyChanged();
}

void Backend::clearSession()
{
    m_token.clear();
    m_keys.wipe();
    m_user.clear();
    m_fingerprint.clear();
    emit userChanged();
}

// ---------------------------------------------------------------------------
// HTTP
// ---------------------------------------------------------------------------

void Backend::send(const QString &method, const QString &path, const QJsonObject &body, bool hasBody, const Reply &done)
{
    QNetworkRequest request(QUrl(m_serverUrl + path));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QByteArrayLiteral("application/json"));
    if (!m_token.isEmpty())
        request.setRawHeader("Authorization", "Bearer " + m_token);
    request.setTransferTimeout(30000);
    const QByteArray payload = hasBody ? QJsonDocument(body).toJson(QJsonDocument::Compact) : QByteArray();
    QNetworkReply *reply = m_net.sendCustomRequest(request, method.toLatin1(), payload);
    connect(reply, &QNetworkReply::finished, this, [this, reply, done] {
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QJsonObject data = QJsonDocument::fromJson(reply->readAll()).object();
        if (status >= 200 && status < 300) {
            done(true, status, data, {});
            return;
        }
        QString error = data.value(QLatin1String("error")).toString();
        if (error.isEmpty())
            error = status == 0 ? tr("Cannot reach the server at %1 (%2). Check the server address and port.")
                                      .arg(m_serverUrl, reply->errorString())
                                : tr("The server reported an error (%1).").arg(status);
        const bool hadSession = !m_token.isEmpty();
        done(false, status, data, error);
        if (status == 401 && hadSession && !m_token.isEmpty()) {
            clearSession();
            emit sessionExpired();
        }
    });
}

void Backend::call(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback)
{
    const bool hasBody = body.isValid() && !body.isNull();
    send(method, path, QJsonObject::fromVariantMap(body.toMap()), hasBody,
         [this, callback](bool ok, int, const QJsonObject &data, const QString &error) {
             if (!callback.isCallable())
                 return;
             QJSEngine *engine = qjsEngine(this);
             QJSValue cb = callback;
             cb.call({QJSValue(ok), engine->toScriptValue(data.toVariantMap()), QJSValue(error)});
         });
}

// ---------------------------------------------------------------------------
// public-key authentication (client half)
// ---------------------------------------------------------------------------

void Backend::login(const QString &username, const QString &password, const QString &role)
{
    if (m_busy)
        return;
    const QString name = dcrypto::normalizeUsername(username);
    if (name.isEmpty() || password.isEmpty()) {
        emit loginFailed(tr("Enter your user name and password."));
        return;
    }
    setBusy(true, tr("Unlocking your private key…"));
    // Give the UI one frame to show the spinner: the key derivation is deliberately slow.
    QTimer::singleShot(60, this, [this, name, password, role] {
        // 1. password -> private key. This happens ONLY on this device.
        m_keys = dcrypto::deriveKeyPair(name, password);
        if (!m_keys.isValid()) {
            setBusy(false);
            emit loginFailed(tr("Not enough memory to unlock the key."));
            return;
        }
        startChallenge(name, role);
    });
}

void Backend::startChallenge(const QString &username, const QString &role)
{
    setBusy(true, tr("Signing in…"));
    // 2. ask the server for a random challenge
    send(QStringLiteral("POST"), QStringLiteral("/api/auth/challenge"), {{"username", username}}, true,
         [this, username, role](bool ok, int, const QJsonObject &data, const QString &error) {
             if (!ok) {
                 m_keys.wipe();
                 setBusy(false);
                 emit loginFailed(error);
                 return;
             }
             // 3. sign the challenge with the private key and send back only the signature
             const QByteArray nonce = QByteArray::fromBase64(data.value("nonce").toString().toLatin1());
             const QByteArray signature = dcrypto::sign(m_keys, dcrypto::loginMessage(username, nonce));
             const QJsonObject body{{"challengeId", data.value("challengeId")},
                                    {"signature", QString::fromLatin1(signature.toBase64())},
                                    {"role", role}};
             send(QStringLiteral("POST"), QStringLiteral("/api/auth/login"), body, true,
                  [this, username](bool ok, int, const QJsonObject &data, const QString &error) {
                      setBusy(false);
                      if (!ok) {
                          m_keys.wipe();
                          emit loginFailed(error);
                          return;
                      }
                      m_token = data.value("token").toString().toLatin1();
                      m_user = data.value("user").toObject().toVariantMap();
                      m_fingerprint = data.value("keyFingerprint").toString();
                      QSettings().setValue(QStringLiteral("lastUsername"), username);
                      emit userChanged();
                  });
         });
}

void Backend::registerAccount(const QVariantMap &profile, const QString &password)
{
    if (m_busy)
        return;
    const QString name = dcrypto::normalizeUsername(profile.value("username").toString());
    if (name.size() < 3) {
        emit loginFailed(tr("Choose a user name with at least 3 characters."));
        return;
    }
    if (password.size() < 10) {
        emit loginFailed(tr("Choose a password with at least 10 characters. It protects your private key."));
        return;
    }
    setBusy(true, tr("Creating your key pair…"));
    QTimer::singleShot(60, this, [this, name, profile, password] {
        dcrypto::KeyPair keys = dcrypto::deriveKeyPair(name, password);
        if (!keys.isValid()) {
            setBusy(false);
            emit loginFailed(tr("Not enough memory to create the key."));
            return;
        }
        QJsonObject body = QJsonObject::fromVariantMap(profile);
        body.insert("username", name);
        // Only the PUBLIC key is sent. The proof shows we own the matching private key.
        body.insert("publicKey", QString::fromLatin1(keys.publicKey.toBase64()));
        body.insert("proof", QString::fromLatin1(dcrypto::sign(keys, dcrypto::registerMessage(name, keys.publicKey)).toBase64()));
        keys.wipe();
        send(QStringLiteral("POST"), QStringLiteral("/api/register"), body, true,
             [this, name](bool ok, int, const QJsonObject &data, const QString &error) {
                 setBusy(false);
                 if (ok)
                     emit registered(name, !data.value("user").toObject().value("approved").toBool(true),
                                     data.value("keyFingerprint").toString());
                 else
                     emit loginFailed(error);
             });
    });
}

void Backend::logout()
{
    if (m_token.isEmpty())
        return;
    send(QStringLiteral("POST"), QStringLiteral("/api/auth/logout"), {}, true, [](bool, int, const QJsonObject &, const QString &) {});
    clearSession();
}

void Backend::submitRequest(const QVariantMap &request, const QJSValue &callback)
{
    // The exact text below is what gets signed and what the server stores.
    const QByteArray payload = QJsonDocument(QJsonObject::fromVariantMap(request)).toJson(QJsonDocument::Compact);
    const QByteArray signature = dcrypto::sign(m_keys, dcrypto::requestMessage(m_user.value("username").toString(), payload));
    const QVariantMap body{{"payload", QString::fromUtf8(payload)}, {"signature", QString::fromLatin1(signature.toBase64())}};
    call(QStringLiteral("POST"), QStringLiteral("/api/requests"), body, callback);
}

// ---------------------------------------------------------------------------
// small helpers for QML
// ---------------------------------------------------------------------------

QString Backend::partImageUrl(qint64 partId, const QString &version) const
{
    return QStringLiteral("%1/api/parts/%2/image?v=%3").arg(m_serverUrl).arg(partId).arg(QString::fromLatin1(QUrl::toPercentEncoding(version)));
}

QString Backend::newUuid() const
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

QString Backend::today() const
{
    return QDate::currentDate().toString(Qt::ISODate);
}

void Backend::pickFile(const QString &nameFilter, const QJSValue &callback)
{
    // getOpenFileContent works on desktop AND inside the browser sandbox.
    QFileDialog::getOpenFileContent(nameFilter, [this, callback](const QString &fileName, const QByteArray &content) {
        if (fileName.isEmpty() || !callback.isCallable())
            return;
        QJSValue cb = callback;
        cb.call({QJSValue(QFileInfo(fileName).fileName()), QJSValue(QString::fromLatin1(content.toBase64())),
                 QJSValue(QString::fromUtf8(content))});
    });
}

void Backend::saveTextFile(const QString &fileName, const QString &text)
{
    // UTF-8 BOM so Excel opens the CSV with the right encoding.
    QFileDialog::saveFileContent(QByteArray("\xEF\xBB\xBF") + text.toUtf8(), fileName);
}

void Backend::copyText(const QString &text)
{
    QGuiApplication::clipboard()->setText(text);
}

void Backend::remember(const QString &key, const QString &value)
{
    QSettings().setValue(QStringLiteral("memo/") + key, value);
}

QString Backend::recall(const QString &key) const
{
    return QSettings().value(QStringLiteral("memo/") + key).toString();
}
