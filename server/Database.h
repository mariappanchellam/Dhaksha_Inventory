// SQLite persistence for the Dhaksha Inventory server.
#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QString>
#include <QUrlQuery>
#include <QVariantList>

#include <optional>

struct User {
    qint64 id = 0;
    QString username;
    QString fullName;
    QString company;
    QString email;
    QString phone;
    QString role;   // "customer" | "officer"
    QString status; // "active" | "blocked"
    QByteArray publicKey;
    QString createdAt;
    bool approved = true; // new customer accounts wait for the officer's approval

    bool isOfficer() const { return role == QLatin1String("officer"); }
    QJsonObject toJson() const;
};

class Database
{
public:
    bool open(const QString &path, QString *error);

    // --- settings -----------------------------------------------------
    QString setting(const QString &key, const QString &fallback = {});
    void setSetting(const QString &key, const QString &value);
    QJsonArray listSetting(const QString &key);
    void setListSetting(const QString &key, const QJsonArray &values);

    // --- users & sessions ----------------------------------------------
    std::optional<User> userByName(const QString &username);
    std::optional<User> userById(qint64 id);
    bool createUser(User &user, QString *error);
    QJsonArray users();
    bool setUserStatus(qint64 id, const QString &status);
    bool approveUser(qint64 id);
    int pendingUserCount();
    int officerCount();

    void createSession(const QByteArray &tokenHash, qint64 userId, int ttlSeconds);
    std::optional<User> userForSession(const QByteArray &tokenHash);
    void deleteSession(const QByteArray &tokenHash);
    void deleteSessionsOfUser(qint64 userId);
    void purgeExpiredSessions();

    // --- parts -----------------------------------------------------------
    QJsonArray parts(bool includeInactive);
    QJsonObject part(qint64 id);
    qint64 savePart(qint64 id, const QJsonObject &data, QString *error); // id 0 = create
    bool setPartImage(qint64 id, const QByteArray &data, const QString &mime);
    bool partImage(qint64 id, QByteArray *data, QString *mime, QString *category, QString *partNo);
    QJsonObject importPartsCsv(const QString &csv, bool hideMissing);
    // Excel workbook: the first sheet that has part code + description columns is imported.
    QJsonObject importPartsXlsx(const QByteArray &fileContent, bool hideMissing);
    QJsonObject importPartsTable(const QList<QStringList> &table, bool hideMissing);
    static bool hasPartColumns(const QStringList &header);
    static QString guessCategory(const QString &description);
    int partCount();

    // --- requests --------------------------------------------------------
    // payload = the parsed, already signature-checked request document.
    QJsonObject createRequest(const User &user, const QJsonObject &payload, const QByteArray &payloadJson,
                              const QByteArray &signature, QString *error, int *httpStatus);
    QJsonObject requests(const User &viewer, const QUrlQuery &filter);
    QJsonObject request(qint64 id); // empty when missing
    QJsonObject changeStatus(qint64 id, const User &officer, const QJsonObject &body, QString *error);
    QJsonObject setWarrantyType(qint64 id, qint64 partId, const QString &type, const User &officer, QString *error);
    QJsonObject sentItems(const QUrlQuery &filter);
    QJsonObject dashboard();
    QJsonObject customerSummary(const User &user);

private:
    bool migrate(QString *error);
    void seed();
    QSqlQuery run(const QString &sql, const QVariantList &binds = {}, bool *ok = nullptr);
    QJsonArray rows(const QString &sql, const QVariantList &binds = {});
    QVariant scalar(const QString &sql, const QVariantList &binds = {});
    static User userFromQuery(const QSqlQuery &q);

    QSqlDatabase m_db;
};

QString nowIso();
