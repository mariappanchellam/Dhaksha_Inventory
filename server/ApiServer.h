// REST API of the Dhaksha Inventory server (QtHttpServer).
#pragma once

#include "Database.h"

#include <QElapsedTimer>
#include <QHash>
#include <QHttpServer>
#include <QHttpServerResponse>
#include <QObject>

#include <functional>

class QTcpServer;

struct ServerOptions {
    quint16 port = 8080;
    QString address = QStringLiteral("0.0.0.0");
    QString webRoot;       // directory containing the WebAssembly build of the client
    QString certFile;      // optional TLS certificate (PEM)
    QString keyFile;       // optional TLS private key (PEM)
    QString allowedOrigin = QStringLiteral("*");
};

class ApiServer : public QObject
{
    Q_OBJECT
public:
    ApiServer(Database *db, const ServerOptions &options, QObject *parent = nullptr);
    bool start(QString *error);

private:
    struct Challenge {
        QString username;
        QByteArray nonce;
        qint64 expiresAt = 0;
    };

    void registerRoutes();
    QHttpServerResponse json(const QJsonObject &body, QHttpServerResponse::StatusCode status = QHttpServerResponse::StatusCode::Ok);
    QHttpServerResponse fail(QHttpServerResponse::StatusCode status, const QString &message);
    std::optional<User> authenticate(const QHttpServerRequest &request);
    // Runs fn only for a logged-in user (and only for officers when officerOnly is set).
    QHttpServerResponse guarded(const QHttpServerRequest &request, bool officerOnly,
                                const std::function<QHttpServerResponse(const User &)> &fn);
    bool rateLimited(const QHttpServerRequest &request);
    static bool parseBody(const QHttpServerRequest &request, QJsonObject *out);

    QHttpServerResponse handleRegister(const QHttpServerRequest &request);
    QHttpServerResponse handleChallenge(const QHttpServerRequest &request);
    QHttpServerResponse handleLogin(const QHttpServerRequest &request);
    QHttpServerResponse handleSubmit(const QHttpServerRequest &request, const User &user);
    QHttpServerResponse handlePartImageUpload(qint64 id, const QHttpServerRequest &request);
    void serveStatic(const QHttpServerRequest &request, QHttpServerResponder &responder);

    Database *m_db;
    ServerOptions m_options;
    QHttpServer m_http;
    QHash<QString, Challenge> m_challenges;          // challengeId -> challenge (one-time use)
    QHash<QString, QList<qint64>> m_authAttempts;    // ip -> timestamps
};
