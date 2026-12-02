// Bridge between the QML user interface and the server.
//  * performs the public-key login (key derivation + challenge signing)
//  * signs every inventory request with the user's private key
//  * generic JSON-over-HTTP helper used by all QML pages
#pragma once

#include "crypto.h"

#include <QJSValue>
#include <QNetworkAccessManager>
#include <QObject>
#include <QQmlEngine>
#include <QVariantMap>

class Backend : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString serverUrl READ serverUrl WRITE setServerUrl NOTIFY serverUrlChanged)
    Q_PROPERTY(bool serverUrlEditable READ serverUrlEditable CONSTANT)
    Q_PROPERTY(bool loggedIn READ loggedIn NOTIFY userChanged)
    Q_PROPERTY(bool isOfficer READ isOfficer NOTIFY userChanged)
    Q_PROPERTY(QVariantMap user READ user NOTIFY userChanged)
    Q_PROPERTY(QString keyFingerprint READ keyFingerprint NOTIFY userChanged)
    Q_PROPERTY(QString lastUsername READ lastUsername NOTIFY userChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString busyText READ busyText NOTIFY busyChanged)

public:
    explicit Backend(QObject *parent = nullptr);

    QString serverUrl() const { return m_serverUrl; }
    void setServerUrl(const QString &url);
    bool serverUrlEditable() const;
    bool loggedIn() const { return !m_token.isEmpty(); }
    bool isOfficer() const { return m_user.value(QStringLiteral("role")).toString() == QLatin1String("officer"); }
    QVariantMap user() const { return m_user; }
    QString keyFingerprint() const { return m_fingerprint; }
    QString lastUsername() const;
    bool busy() const { return m_busy; }
    QString busyText() const { return m_busyText; }

    // role = "customer" | "officer"
    Q_INVOKABLE void login(const QString &username, const QString &password, const QString &role);
    // profile keys: username, fullName, company, email, phone, inviteCode, role
    Q_INVOKABLE void registerAccount(const QVariantMap &profile, const QString &password);
    Q_INVOKABLE void logout();

    // callback(ok: bool, data: object, errorMessage: string)
    Q_INVOKABLE void call(const QString &method, const QString &path, const QVariant &body, const QJSValue &callback);
    // Signs the request document with the private key, then submits it.
    Q_INVOKABLE void submitRequest(const QVariantMap &request, const QJSValue &callback);

    Q_INVOKABLE QString partImageUrl(qint64 partId, const QString &version) const;
    Q_INVOKABLE QString newUuid() const;
    Q_INVOKABLE QString today() const;
    // Opens the platform / browser file picker. callback(fileName, base64Data, textData)
    Q_INVOKABLE void pickFile(const QString &nameFilter, const QJSValue &callback);
    Q_INVOKABLE void saveTextFile(const QString &fileName, const QString &text);
    Q_INVOKABLE void copyText(const QString &text);
    // small per-device memory (e.g. the engineer name typed last time)
    Q_INVOKABLE void remember(const QString &key, const QString &value);
    Q_INVOKABLE QString recall(const QString &key) const;

signals:
    void serverUrlChanged();
    void userChanged();
    void busyChanged();
    void loginFailed(const QString &message);
    // pendingApproval: the officer has to approve the account before the first sign-in
    void registered(const QString &username, bool pendingApproval, const QString &keyFingerprint);
    void sessionExpired();

private:
    using Reply = std::function<void(bool ok, int status, const QJsonObject &data, const QString &error)>;
    void send(const QString &method, const QString &path, const QJsonObject &body, bool hasBody, const Reply &done);
    void setBusy(bool busy, const QString &text = {});
    void startChallenge(const QString &username, const QString &role);
    void clearSession();

    QNetworkAccessManager m_net;
    QString m_serverUrl;
    QByteArray m_token;          // session token (memory only)
    dcrypto::KeyPair m_keys;     // private key lives in memory only while signed in
    QVariantMap m_user;
    QString m_fingerprint;
    bool m_busy = false;
    QString m_busyText;
};
