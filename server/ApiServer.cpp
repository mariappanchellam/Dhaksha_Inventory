#include "ApiServer.h"

#include "PartArt.h"
#include "crypto.h"

#include <QBuffer>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHttpHeaders>
#include <QHttpServerRequest>
#include <QHttpServerResponder>
#include <QImage>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSslConfiguration>
#include <QSslKey>
#include <QSslServer>
#include <QTcpServer>
#include <QTimer>

using Status = QHttpServerResponse::StatusCode;
using Method = QHttpServerRequest::Method;

namespace {
constexpr int kSessionTtlSeconds = 12 * 60 * 60;
constexpr int kChallengeTtlSeconds = 90;
constexpr int kMaxBodyBytes = 16 * 1024 * 1024;
constexpr int kAuthAttemptsPerMinute = 30;

QByteArray mimeFor(const QString &path)
{
    static const QHash<QString, QByteArray> kTypes{
        {"html", "text/html; charset=utf-8"}, {"js", "text/javascript"},      {"wasm", "application/wasm"},
        {"css", "text/css"},                  {"svg", "image/svg+xml"},       {"png", "image/png"},
        {"jpg", "image/jpeg"},                {"ico", "image/x-icon"},        {"json", "application/json"},
        {"txt", "text/plain; charset=utf-8"},
    };
    return kTypes.value(QFileInfo(path).suffix().toLower(), "application/octet-stream");
}
} // namespace

ApiServer::ApiServer(Database *db, const ServerOptions &options, QObject *parent)
    : QObject(parent), m_db(db), m_options(options)
{
    registerRoutes();

    // Housekeeping: forget expired challenges / sessions / rate-limit history.
    auto *timer = new QTimer(this);
    connect(timer, &QTimer::timeout, this, [this] {
        const qint64 now = QDateTime::currentSecsSinceEpoch();
        m_challenges.removeIf([now](const auto &it) { return it.value().expiresAt < now; });
        m_authAttempts.clear();
        m_db->purgeExpiredSessions();
    });
    timer->start(5 * 60 * 1000);
}

bool ApiServer::start(QString *error)
{
    QTcpServer *tcp = nullptr;
    if (!m_options.certFile.isEmpty()) {
        QFile certFile(m_options.certFile), keyFile(m_options.keyFile);
        if (!certFile.open(QIODevice::ReadOnly) || !keyFile.open(QIODevice::ReadOnly)) {
            *error = QStringLiteral("Cannot read the TLS certificate or key file.");
            return false;
        }
        const QList<QSslCertificate> chain = QSslCertificate::fromDevice(&certFile);
        const QByteArray keyData = keyFile.readAll();
        QSslKey key(keyData, QSsl::Rsa);
        if (key.isNull())
            key = QSslKey(keyData, QSsl::Ec);
        if (chain.isEmpty() || key.isNull()) {
            *error = QStringLiteral("The TLS certificate or key file is not valid PEM.");
            return false;
        }
        QSslConfiguration config = QSslConfiguration::defaultConfiguration();
        config.setLocalCertificateChain(chain);
        config.setPrivateKey(key);
        auto *ssl = new QSslServer(this);
        ssl->setSslConfiguration(config);
        tcp = ssl;
    } else {
        tcp = new QTcpServer(this);
    }
    if (!tcp->listen(QHostAddress(m_options.address), m_options.port) || !m_http.bind(tcp)) {
        *error = QStringLiteral("Cannot listen on %1:%2 - %3").arg(m_options.address).arg(m_options.port).arg(tcp->errorString());
        return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

QHttpServerResponse ApiServer::json(const QJsonObject &body, Status status)
{
    return QHttpServerResponse(body, status);
}

QHttpServerResponse ApiServer::fail(Status status, const QString &message)
{
    return QHttpServerResponse(QJsonObject{{"error", message}}, status);
}

bool ApiServer::parseBody(const QHttpServerRequest &request, QJsonObject *out)
{
    const QByteArray body = request.body();
    if (body.size() > kMaxBodyBytes)
        return false;
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(body, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return false;
    *out = doc.object();
    return true;
}

std::optional<User> ApiServer::authenticate(const QHttpServerRequest &request)
{
    const QByteArray header = request.value("Authorization");
    if (!header.startsWith("Bearer "))
        return std::nullopt;
    const QByteArray token = QByteArray::fromBase64(header.mid(7).trimmed(), QByteArray::Base64UrlEncoding);
    if (token.size() != 32)
        return std::nullopt;
    // Only a HASH of the token is stored, so a leaked database cannot be used to hijack sessions.
    return m_db->userForSession(dcrypto::hash(token));
}

QHttpServerResponse ApiServer::guarded(const QHttpServerRequest &request, bool officerOnly,
                                       const std::function<QHttpServerResponse(const User &)> &fn)
{
    const std::optional<User> user = authenticate(request);
    if (!user)
        return fail(Status::Unauthorized, QStringLiteral("Your session has expired. Please sign in again."));
    if (officerOnly && !user->isOfficer())
        return fail(Status::Forbidden, QStringLiteral("Only the inventory officer can do this."));
    return fn(*user);
}

bool ApiServer::rateLimited(const QHttpServerRequest &request)
{
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    QList<qint64> &hits = m_authAttempts[request.remoteAddress().toString()];
    hits.removeIf([now](qint64 t) { return t < now - 60; });
    if (hits.size() >= kAuthAttemptsPerMinute)
        return true;
    hits.append(now);
    return false;
}

// ---------------------------------------------------------------------------
// public-key authentication
// ---------------------------------------------------------------------------

// Step 0 - sign up. The browser sends the PUBLIC key only, plus a signature
// proving it really owns the matching private key ("proof of possession").
QHttpServerResponse ApiServer::handleRegister(const QHttpServerRequest &request)
{
    if (rateLimited(request))
        return fail(Status::TooManyRequests, QStringLiteral("Too many attempts. Please wait a minute."));
    QJsonObject body;
    if (!parseBody(request, &body))
        return fail(Status::BadRequest, QStringLiteral("Invalid request."));

    User user;
    user.username = dcrypto::normalizeUsername(body.value("username").toString());
    user.fullName = body.value("fullName").toString().trimmed().left(80);
    user.company = body.value("company").toString().trimmed().left(120);
    user.email = body.value("email").toString().trimmed().left(120);
    user.phone = body.value("phone").toString().trimmed().left(30);
    user.publicKey = QByteArray::fromBase64(body.value("publicKey").toString().toLatin1());
    const QByteArray proof = QByteArray::fromBase64(body.value("proof").toString().toLatin1());

    static const QRegularExpression kUsername(QStringLiteral("^[a-z0-9][a-z0-9._-]{2,31}$"));
    if (!kUsername.match(user.username).hasMatch())
        return fail(Status::BadRequest, QStringLiteral("User name: 3-32 characters, letters, digits, dot, dash or underscore."));
    if (user.fullName.isEmpty())
        return fail(Status::BadRequest, QStringLiteral("Please enter your full name."));
    if (!dcrypto::verify(user.publicKey, dcrypto::registerMessage(user.username, user.publicKey), proof))
        return fail(Status::BadRequest, QStringLiteral("The key proof is not valid."));

    const QString invite = body.value("inviteCode").toString().trimmed();
    user.role = QStringLiteral("customer");
    if (body.value("role").toString() == QLatin1String("officer") || !invite.isEmpty()) {
        const QByteArray expected = m_db->setting(QStringLiteral("officerInviteCode")).toUtf8();
        // compare hashes so the comparison time does not leak the code
        if (expected.isEmpty() || dcrypto::hash(invite.toUtf8()) != dcrypto::hash(expected))
            return fail(Status::Forbidden, QStringLiteral("The officer invite code is not correct."));
        user.role = QStringLiteral("officer");
    }
    // On the internet anybody can reach the sign-up form, so a new customer account
    // stays locked until the inventory officer has approved it.
    user.approved = user.role == QLatin1String("officer") || m_db->setting("requireApproval") != QLatin1String("1");
    QString error;
    if (!m_db->createUser(user, &error))
        return fail(Status::Conflict, error);
    qInfo().noquote() << "Registered" << user.role << user.username << "key" << dcrypto::fingerprint(user.publicKey);
    return json({{"user", user.toJson()}, {"keyFingerprint", dcrypto::fingerprint(user.publicKey)}}, Status::Created);
}

// Step 1 - the server hands out a fresh random number (nonce).
QHttpServerResponse ApiServer::handleChallenge(const QHttpServerRequest &request)
{
    if (rateLimited(request))
        return fail(Status::TooManyRequests, QStringLiteral("Too many attempts. Please wait a minute."));
    QJsonObject body;
    if (!parseBody(request, &body))
        return fail(Status::BadRequest, QStringLiteral("Invalid request."));
    if (m_challenges.size() > 20000)
        return fail(Status::ServiceUnavailable, QStringLiteral("Server busy. Try again shortly."));

    // A challenge is issued even for unknown users so nobody can probe which user names exist.
    Challenge challenge;
    challenge.username = dcrypto::normalizeUsername(body.value("username").toString());
    challenge.nonce = dcrypto::randomBytes(32);
    challenge.expiresAt = QDateTime::currentSecsSinceEpoch() + kChallengeTtlSeconds;
    const QString id = QString::fromLatin1(dcrypto::randomBytes(16).toHex());
    m_challenges.insert(id, challenge);
    return json({{"challengeId", id}, {"nonce", QString::fromLatin1(challenge.nonce.toBase64())},
                 {"expiresIn", kChallengeTtlSeconds}});
}

// Step 2 - the client returns the nonce signed with its private key; the server
// checks the signature with the stored public key and opens a session.
QHttpServerResponse ApiServer::handleLogin(const QHttpServerRequest &request)
{
    if (rateLimited(request))
        return fail(Status::TooManyRequests, QStringLiteral("Too many attempts. Please wait a minute."));
    QJsonObject body;
    if (!parseBody(request, &body))
        return fail(Status::BadRequest, QStringLiteral("Invalid request."));

    const QString generic = QStringLiteral("User name or password is not correct.");
    // take() = every challenge can be answered exactly once -> a recorded login cannot be replayed
    const Challenge challenge = m_challenges.take(body.value("challengeId").toString());
    if (challenge.nonce.isEmpty() || challenge.expiresAt < QDateTime::currentSecsSinceEpoch())
        return fail(Status::Unauthorized, QStringLiteral("The sign-in attempt expired. Please try again."));

    const std::optional<User> user = m_db->userByName(challenge.username);
    const QByteArray signature = QByteArray::fromBase64(body.value("signature").toString().toLatin1());
    const QByteArray publicKey = user ? user->publicKey : QByteArray(32, '\0');
    const bool valid = dcrypto::verify(publicKey, dcrypto::loginMessage(challenge.username, challenge.nonce), signature);
    if (!user || !valid)
        return fail(Status::Unauthorized, generic);
    if (!user->approved)
        return fail(Status::Forbidden, QStringLiteral("Your account is waiting for approval by Dhaksha inventory. "
                                                      "Tell them your key fingerprint: %1").arg(dcrypto::fingerprint(user->publicKey)));
    if (user->status != QLatin1String("active"))
        return fail(Status::Forbidden, QStringLiteral("This account has been blocked. Contact Dhaksha inventory."));
    const QString wantedRole = body.value("role").toString();
    if (!wantedRole.isEmpty() && wantedRole != user->role)
        return fail(Status::Forbidden, user->isOfficer()
                        ? QStringLiteral("This is an inventory officer account. Use the Inventory Officer login.")
                        : QStringLiteral("This is a customer account. Use the Customer login."));

    const QByteArray token = dcrypto::randomBytes(32);
    m_db->createSession(dcrypto::hash(token), user->id, kSessionTtlSeconds);
    return json({{"token", QString::fromLatin1(token.toBase64(QByteArray::Base64UrlEncoding))},
                 {"expiresIn", kSessionTtlSeconds},
                 {"user", user->toJson()},
                 {"keyFingerprint", dcrypto::fingerprint(user->publicKey)}});
}

// A new inventory request. The body is {"payload": "<json text>", "signature": "<base64>"}.
// The customer signed the exact payload text, so the stored request is tamper-evident.
QHttpServerResponse ApiServer::handleSubmit(const QHttpServerRequest &request, const User &user)
{
    if (user.isOfficer())
        return fail(Status::Forbidden, QStringLiteral("Requests are submitted from a customer login."));
    QJsonObject body;
    if (!parseBody(request, &body))
        return fail(Status::BadRequest, QStringLiteral("Invalid request."));
    const QByteArray payloadJson = body.value("payload").toString().toUtf8();
    const QByteArray signature = QByteArray::fromBase64(body.value("signature").toString().toLatin1());
    if (!dcrypto::verify(user.publicKey, dcrypto::requestMessage(user.username, payloadJson), signature))
        return fail(Status::BadRequest, QStringLiteral("The digital signature of the request is not valid."));
    const QJsonDocument doc = QJsonDocument::fromJson(payloadJson);
    if (!doc.isObject())
        return fail(Status::BadRequest, QStringLiteral("Invalid request."));
    QString error;
    int status = 400;
    const QJsonObject created = m_db->createRequest(user, doc.object(), payloadJson, signature, &error, &status);
    if (created.isEmpty())
        return fail(Status(status), error);
    return json({{"request", created}}, Status(status));
}

QHttpServerResponse ApiServer::handlePartImageUpload(qint64 id, const QHttpServerRequest &request)
{
    QJsonObject body;
    if (!parseBody(request, &body))
        return fail(Status::BadRequest, QStringLiteral("The image is too large (maximum about 5 MB)."));
    const QByteArray raw = QByteArray::fromBase64(body.value("data").toString().toLatin1());
    QImage image = QImage::fromData(raw); // decoding = validation; arbitrary files are rejected
    if (image.isNull())
        return fail(Status::BadRequest, QStringLiteral("That file is not a supported image (use PNG or JPG)."));
    if (image.width() > 960 || image.height() > 960)
        image = image.scaled(960, 960, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    QByteArray encoded;
    QBuffer buffer(&encoded);
    buffer.open(QIODevice::WriteOnly);
    const bool alpha = image.hasAlphaChannel();
    image.save(&buffer, alpha ? "PNG" : "JPG", alpha ? -1 : 86);
    if (!m_db->setPartImage(id, encoded, alpha ? QStringLiteral("image/png") : QStringLiteral("image/jpeg")))
        return fail(Status::NotFound, QStringLiteral("Part not found."));
    return json({{"part", m_db->part(id)}});
}

void ApiServer::serveStatic(const QHttpServerRequest &request, QHttpServerResponder &responder)
{
    QHttpHeaders headers;
    headers.append("Access-Control-Allow-Origin", m_options.allowedOrigin.toUtf8());
    if (request.method() == Method::Options) { // CORS pre-flight
        headers.append("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS");
        headers.append("Access-Control-Allow-Headers", "Authorization, Content-Type");
        headers.append("Access-Control-Max-Age", "600");
        responder.write(headers, Status::NoContent);
        return;
    }
    QString path = request.url().path();
    if (request.method() != Method::Get || path.startsWith(QLatin1String("/api/")) || m_options.webRoot.isEmpty()) {
        responder.write(QJsonDocument(QJsonObject{{"error", "Not found"}}), headers, Status::NotFound);
        return;
    }
    if (path.endsWith(QLatin1Char('/')))
        path += QLatin1String("index.html");
    const QDir root(m_options.webRoot);
    const QString file = QDir::cleanPath(root.absoluteFilePath(path.mid(1)));
    QFile f(file);
    // cleanPath + prefix check stops "../" escapes out of the web root
    if (!file.startsWith(root.absolutePath() + QLatin1Char('/')) || !QFileInfo(file).isFile() || !f.open(QIODevice::ReadOnly)) {
        responder.write(QJsonDocument(QJsonObject{{"error", "Not found"}}), headers, Status::NotFound);
        return;
    }
    headers.append("Content-Type", mimeFor(file));
    headers.append("X-Content-Type-Options", "nosniff");
    // "no-cache" + ETag: the browser keeps its copy and only asks "has it changed?".
    // An unchanged file is answered with a tiny 304 instead of the 11 MB application.
    const QFileInfo info(file);
    const QByteArray etag = '"' + QByteArray::number(info.size(), 16) + '-'
                            + QByteArray::number(info.lastModified().toSecsSinceEpoch(), 16) + '"';
    headers.append("Cache-Control", "no-cache");
    headers.append("ETag", etag);
    if (request.value("If-None-Match") == etag) {
        responder.write(headers, Status::NotModified);
        return;
    }
    // The big WebAssembly file is shipped pre-compressed (see scripts/build_web.sh).
    QFile gz(file + QLatin1String(".gz"));
    if (request.value("Accept-Encoding").contains("gzip") && gz.open(QIODevice::ReadOnly)) {
        headers.append("Content-Encoding", "gzip");
        headers.append("Vary", "Accept-Encoding");
        responder.write(gz.readAll(), headers, Status::Ok);
        return;
    }
    responder.write(f.readAll(), headers, Status::Ok);
}

// ---------------------------------------------------------------------------
// routes
// ---------------------------------------------------------------------------

void ApiServer::registerRoutes()
{
    m_http.route("/api/health", Method::Get, [this] { return json({{"ok", true}, {"service", "dhaksha-inventory"}}); });

    // --- authentication ----------------------------------------------------
    m_http.route("/api/register", Method::Post, [this](const QHttpServerRequest &r) { return handleRegister(r); });
    m_http.route("/api/auth/challenge", Method::Post, [this](const QHttpServerRequest &r) { return handleChallenge(r); });
    m_http.route("/api/auth/login", Method::Post, [this](const QHttpServerRequest &r) { return handleLogin(r); });
    m_http.route("/api/auth/logout", Method::Post, [this](const QHttpServerRequest &r) {
        const QByteArray token = QByteArray::fromBase64(r.value("Authorization").mid(7).trimmed(), QByteArray::Base64UrlEncoding);
        m_db->deleteSession(dcrypto::hash(token));
        return json({{"ok", true}});
    });
    m_http.route("/api/me", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, false, [&](const User &u) {
            return json({{"user", u.toJson()}, {"keyFingerprint", dcrypto::fingerprint(u.publicKey)}});
        });
    });

    // --- reference data ------------------------------------------------------
    m_http.route("/api/meta", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, false, [&](const User &u) {
            QJsonObject meta{{"customerTypes", m_db->listSetting("customerTypes")},
                             {"serviceEngineers", m_db->listSetting("serviceEngineers")},
                             {"urgencies", QJsonArray{"Normal", "Urgent"}},
                             {"trackStock", m_db->setting("trackStock") == QLatin1String("1")},
                             {"requireApproval", m_db->setting("requireApproval") == QLatin1String("1")},
                             {"showMrpToCustomers", m_db->setting("showMrpToCustomers") == QLatin1String("1")}};
            if (u.isOfficer())
                meta.insert("officerInviteCode", m_db->setting("officerInviteCode"));
            return json(meta);
        });
    });
    m_http.route("/api/meta", Method::Put, [this](const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            QJsonObject body;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            if (body.contains("customerTypes"))
                m_db->setListSetting("customerTypes", body.value("customerTypes").toArray());
            if (body.contains("serviceEngineers"))
                m_db->setListSetting("serviceEngineers", body.value("serviceEngineers").toArray());
            if (body.contains("requireApproval"))
                m_db->setSetting("requireApproval", body.value("requireApproval").toBool() ? "1" : "0");
            if (body.contains("trackStock"))
                m_db->setSetting("trackStock", body.value("trackStock").toBool() ? "1" : "0");
            if (body.contains("showMrpToCustomers"))
                m_db->setSetting("showMrpToCustomers", body.value("showMrpToCustomers").toBool() ? "1" : "0");
            if (body.value("rotateInviteCode").toBool())
                m_db->setSetting("officerInviteCode", QString::fromLatin1(dcrypto::randomBytes(9).toBase64(QByteArray::Base64UrlEncoding)));
            return json({{"ok", true}});
        });
    });

    // --- parts -------------------------------------------------------------
    m_http.route("/api/parts", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, false, [&](const User &u) {
            QJsonArray parts = m_db->parts(u.isOfficer() && r.query().queryItemValue("all") == QLatin1String("1"));
            if (!u.isOfficer()) {
                // Dealer prices and margins never leave the server for a customer login.
                const bool showMrp = m_db->setting("showMrpToCustomers") == QLatin1String("1");
                for (qsizetype i = 0; i < parts.size(); ++i) {
                    QJsonObject p = parts.at(i).toObject();
                    for (const char *key : {"dealerPrice", "customerPrice", "reorderLevel", "storeLocation"})
                        p.remove(QLatin1String(key));
                    if (!showMrp)
                        p.remove("mrp");
                    parts.replace(i, p);
                }
            }
            return json({{"parts", parts}});
        });
    });
    m_http.route("/api/parts", Method::Post, [this](const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            QJsonObject body;
            QString error;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            const qint64 id = m_db->savePart(0, body, &error);
            return id ? json({{"part", m_db->part(id)}}, Status::Created) : fail(Status::BadRequest, error);
        });
    });
    m_http.route("/api/parts/import", Method::Post, [this](const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            QJsonObject body;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            const bool hideMissing = body.value("hideMissing").toBool();
            const QJsonObject result = body.contains("xlsx")
                ? m_db->importPartsXlsx(QByteArray::fromBase64(body.value("xlsx").toString().toLatin1()), hideMissing)
                : m_db->importPartsCsv(body.value("csv").toString(), hideMissing);
            return result.contains("error") ? fail(Status::BadRequest, result.value("error").toString()) : json(result);
        });
    });
    m_http.route("/api/parts/<arg>", Method::Put, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            QJsonObject body;
            QString error;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            if (m_db->part(id).isEmpty())
                return fail(Status::NotFound, QStringLiteral("Part not found."));
            return m_db->savePart(id, body, &error) ? json({{"part", m_db->part(id)}}) : fail(Status::BadRequest, error);
        });
    });
    // Images are public (no personal data) so that a plain <Image> element can load them.
    m_http.route("/api/parts/<arg>/image", Method::Get, [this](qint64 id) {
        QByteArray data;
        QString mime, category, partNo;
        if (!m_db->partImage(id, &data, &mime, &category, &partNo))
            return fail(Status::NotFound, QStringLiteral("Part not found."));
        if (data.isEmpty()) {
            data = partPlaceholderSvg(category, partNo);
            mime = QStringLiteral("image/svg+xml");
        }
        QHttpServerResponse response(mime.toLatin1(), data);
        QHttpHeaders headers = response.headers();
        headers.append("Cache-Control", "public, max-age=604800");
        headers.append("X-Content-Type-Options", "nosniff");
        response.setHeaders(std::move(headers));
        return response;
    });
    m_http.route("/api/parts/<arg>/image", Method::Post, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) { return handlePartImageUpload(id, r); });
    });
    m_http.route("/api/parts/<arg>/image", Method::Delete, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            m_db->setPartImage(id, {}, {});
            return json({{"part", m_db->part(id)}});
        });
    });

    // --- requests ------------------------------------------------------------
    m_http.route("/api/requests", Method::Post, [this](const QHttpServerRequest &r) {
        return guarded(r, false, [&](const User &u) { return handleSubmit(r, u); });
    });
    m_http.route("/api/requests", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, false, [&](const User &u) {
            QJsonObject result = m_db->requests(u, r.query());
            if (!u.isOfficer() && m_db->setting("showMrpToCustomers") != QLatin1String("1")) {
                QJsonArray list = result.value("rows").toArray();
                for (qsizetype i = 0; i < list.size(); ++i) {
                    QJsonObject row = list.at(i).toObject();
                    row.remove("totalValue");
                    list.replace(i, row);
                }
                result.insert("rows", list);
            }
            return json(result);
        });
    });
    m_http.route("/api/requests/<arg>", Method::Get, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, false, [&](const User &u) {
            QJsonObject req = m_db->request(id);
            // A customer asking for somebody else's request gets the same answer as for a missing one.
            if (req.isEmpty() || (!u.isOfficer() && req.value("customerId").toInteger() != u.id))
                return fail(Status::NotFound, QStringLiteral("Request not found."));
            // Re-check the customer's signature every time the request is opened.
            const QByteArray payload = req.value("payload").toString().toUtf8();
            const bool valid = dcrypto::verify(QByteArray::fromHex(req.value("publicKeyHex").toString().toLatin1()),
                                               dcrypto::requestMessage(req.value("customerUsername").toString(), payload),
                                               QByteArray::fromHex(req.value("signatureHex").toString().toLatin1()));
            req.insert("signatureValid", valid);
            req.insert("keyFingerprint",
                       dcrypto::fingerprint(QByteArray::fromHex(req.value("publicKeyHex").toString().toLatin1())));
            req.remove("publicKeyHex");
            if (!u.isOfficer() && m_db->setting("showMrpToCustomers") != QLatin1String("1")) {
                req.remove("totalValue");
                QJsonArray items = req.value("items").toArray();
                for (qsizetype i = 0; i < items.size(); ++i) {
                    QJsonObject it = items.at(i).toObject();
                    it.remove("unitPrice");
                    it.remove("stockQty");
                    items.replace(i, it);
                }
                req.insert("items", items);
            }
            return json({{"request", req}});
        });
    });
    m_http.route("/api/requests/<arg>/warranty", Method::Post, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &u) {
            QJsonObject body;
            QString error;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            const QJsonObject updated = m_db->setWarrantyType(id, body.value("partId").toInteger(), body.value("type").toString(), u, &error);
            return updated.isEmpty() ? fail(Status::BadRequest, error) : json({{"request", updated}});
        });
    });
    m_http.route("/api/requests/<arg>/status", Method::Post, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &u) {
            QJsonObject body;
            QString error;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            const QJsonObject updated = m_db->changeStatus(id, u, body, &error);
            return updated.isEmpty() ? fail(Status::BadRequest, error) : json({{"request", updated}});
        });
    });

    // --- officer reports -----------------------------------------------------
    m_http.route("/api/dashboard", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) { return json(m_db->dashboard()); });
    });
    m_http.route("/api/sent-items", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) { return json(m_db->sentItems(r.query())); });
    });
    m_http.route("/api/users", Method::Get, [this](const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            QJsonArray list = m_db->users();
            for (qsizetype i = 0; i < list.size(); ++i) {
                QJsonObject u = list.at(i).toObject();
                u.insert("keyFingerprint", dcrypto::fingerprint(QByteArray::fromHex(u.take("publicKeyHex").toString().toLatin1())));
                list.replace(i, u);
            }
            return json({{"users", list}});
        });
    });
    m_http.route("/api/users/<arg>/approve", Method::Post, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &) {
            return m_db->approveUser(id) ? json({{"ok", true}}) : fail(Status::NotFound, QStringLiteral("User not found."));
        });
    });
    m_http.route("/api/users/<arg>/status", Method::Post, [this](qint64 id, const QHttpServerRequest &r) {
        return guarded(r, true, [&](const User &me) {
            QJsonObject body;
            if (!parseBody(r, &body))
                return fail(Status::BadRequest, QStringLiteral("Invalid request."));
            const QString status = body.value("status").toString();
            if (status != QLatin1String("active") && status != QLatin1String("blocked"))
                return fail(Status::BadRequest, QStringLiteral("Invalid status."));
            if (id == me.id)
                return fail(Status::BadRequest, QStringLiteral("You cannot block your own account."));
            return m_db->setUserStatus(id, status) ? json({{"ok", true}}) : fail(Status::NotFound, QStringLiteral("User not found."));
        });
    });

    // Everything else: CORS pre-flight and the static web client.
    m_http.setMissingHandler(this, [this](const QHttpServerRequest &request, QHttpServerResponder &responder) {
        serveStatic(request, responder);
    });
    m_http.addAfterRequestHandler(this, [this](const QHttpServerRequest &, QHttpServerResponse &response) {
        QHttpHeaders headers = response.headers();
        headers.append("Access-Control-Allow-Origin", m_options.allowedOrigin.toUtf8());
        response.setHeaders(std::move(headers));
    });
}
