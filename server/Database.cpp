#include "Database.h"

#include <QDate>
#include <QDateTime>
#include <QJsonDocument>
#include <QSet>
#include <QSqlError>
#include <QSqlRecord>
#include <QUuid>

namespace {

const QStringList kStatuses{QStringLiteral("PENDING"), QStringLiteral("PROCESSING"), QStringLiteral("DISPATCHED"),
                            QStringLiteral("COMPLETED"), QStringLiteral("REJECTED")};

// Which status changes the inventory officer may perform.
bool transitionAllowed(const QString &from, const QString &to)
{
    if (from == to)
        return false;
    if (from == QLatin1String("PENDING"))
        return to != QLatin1String("PENDING");
    if (from == QLatin1String("PROCESSING"))
        return to == QLatin1String("DISPATCHED") || to == QLatin1String("COMPLETED") || to == QLatin1String("REJECTED");
    if (from == QLatin1String("DISPATCHED"))
        return to == QLatin1String("COMPLETED");
    return false; // COMPLETED and REJECTED are final
}

QString like(const QString &text)
{
    QString escaped = text;
    escaped.replace(QLatin1Char('\\'), QLatin1String("\\\\"));
    escaped.replace(QLatin1Char('%'), QLatin1String("\\%"));
    escaped.replace(QLatin1Char('_'), QLatin1String("\\_"));
    return QLatin1Char('%') + escaped + QLatin1Char('%');
}

QJsonValue toJsonValue(const QVariant &v)
{
    if (v.isNull())
        return QJsonValue();
    switch (v.typeId()) {
    case QMetaType::Int:
    case QMetaType::LongLong:
    case QMetaType::UInt:
    case QMetaType::ULongLong:
        return QJsonValue(v.toLongLong());
    case QMetaType::Double:
        return QJsonValue(v.toDouble());
    default:
        return QJsonValue(v.toString());
    }
}

// Minimal RFC-4180 style CSV parser (quotes, embedded commas / newlines).
QList<QStringList> parseCsv(const QString &text)
{
    QList<QStringList> out;
    QStringList row;
    QString field;
    bool quoted = false;
    for (int i = 0; i < text.size(); ++i) {
        const QChar c = text.at(i);
        if (quoted) {
            if (c == QLatin1Char('"')) {
                if (i + 1 < text.size() && text.at(i + 1) == QLatin1Char('"')) {
                    field += c;
                    ++i;
                } else {
                    quoted = false;
                }
            } else {
                field += c;
            }
        } else if (c == QLatin1Char('"')) {
            quoted = true;
        } else if (c == QLatin1Char(',') || c == QLatin1Char('\t') || c == QLatin1Char(';')) {
            row << field.trimmed();
            field.clear();
        } else if (c == QLatin1Char('\n')) {
            row << field.trimmed();
            field.clear();
            if (row.size() > 1 || !row.first().isEmpty())
                out << row;
            row.clear();
        } else if (c != QLatin1Char('\r')) {
            field += c;
        }
    }
    row << field.trimmed();
    if (row.size() > 1 || !row.first().isEmpty())
        out << row;
    return out;
}

} // namespace

QString nowIso()
{
    return QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
}

QJsonObject User::toJson() const
{
    return {{"id", id},           {"username", username}, {"fullName", fullName}, {"company", company},
            {"email", email},     {"phone", phone},       {"role", role},         {"status", status},
            {"createdAt", createdAt}};
}

// ---------------------------------------------------------------------------
// plumbing
// ---------------------------------------------------------------------------

QSqlQuery Database::run(const QString &sql, const QVariantList &binds, bool *ok)
{
    QSqlQuery q(m_db);
    q.prepare(sql);
    for (const QVariant &b : binds)
        q.addBindValue(b);
    const bool success = q.exec();
    if (!success)
        qWarning().noquote() << "SQL error:" << q.lastError().text() << "\n  in:" << sql;
    if (ok)
        *ok = success;
    return q;
}

QJsonArray Database::rows(const QString &sql, const QVariantList &binds)
{
    QJsonArray out;
    QSqlQuery q = run(sql, binds);
    const QSqlRecord rec = q.record();
    while (q.next()) {
        QJsonObject o;
        for (int i = 0; i < rec.count(); ++i)
            o.insert(rec.fieldName(i), toJsonValue(q.value(i)));
        out.append(o);
    }
    return out;
}

QVariant Database::scalar(const QString &sql, const QVariantList &binds)
{
    QSqlQuery q = run(sql, binds);
    return q.next() ? q.value(0) : QVariant();
}

bool Database::open(const QString &path, QString *error)
{
    m_db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"));
    m_db.setDatabaseName(path);
    if (!m_db.open()) {
        *error = m_db.lastError().text();
        return false;
    }
    run(QStringLiteral("PRAGMA journal_mode=WAL"));
    run(QStringLiteral("PRAGMA foreign_keys=ON"));
    run(QStringLiteral("PRAGMA busy_timeout=5000"));
    if (!migrate(error))
        return false;
    seed();
    return true;
}

bool Database::migrate(QString *error)
{
    const QStringList ddl{
        QStringLiteral("CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS users("
                       "id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL UNIQUE, full_name TEXT NOT NULL,"
                       "company TEXT NOT NULL DEFAULT '', email TEXT NOT NULL DEFAULT '', phone TEXT NOT NULL DEFAULT '',"
                       "role TEXT NOT NULL CHECK(role IN ('customer','officer')),"
                       "status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','blocked')),"
                       "public_key BLOB NOT NULL, created_at TEXT NOT NULL)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS sessions("
                       "token_hash BLOB PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,"
                       "expires_at INTEGER NOT NULL)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS parts("
                       "id INTEGER PRIMARY KEY AUTOINCREMENT, part_no TEXT NOT NULL UNIQUE, name TEXT NOT NULL,"
                       "category TEXT NOT NULL DEFAULT 'General', description TEXT NOT NULL DEFAULT '',"
                       "unit TEXT NOT NULL DEFAULT 'Nos', stock_qty INTEGER NOT NULL DEFAULT 0,"
                       "reorder_level INTEGER NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1,"
                       "image BLOB, image_mime TEXT, updated_at TEXT NOT NULL)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS requests("
                       "id INTEGER PRIMARY KEY AUTOINCREMENT, request_no TEXT UNIQUE, client_uuid TEXT NOT NULL UNIQUE,"
                       "user_id INTEGER NOT NULL REFERENCES users(id), request_date TEXT NOT NULL,"
                       "service_engineer TEXT NOT NULL DEFAULT '', customer_type TEXT NOT NULL DEFAULT '',"
                       "crm_ticket TEXT NOT NULL DEFAULT '', priority TEXT NOT NULL DEFAULT 'Normal',"
                       "delivery_location TEXT NOT NULL DEFAULT '', remarks TEXT NOT NULL DEFAULT '',"
                       "status TEXT NOT NULL DEFAULT 'PENDING', officer_note TEXT NOT NULL DEFAULT '',"
                       "courier TEXT NOT NULL DEFAULT '', tracking_no TEXT NOT NULL DEFAULT '',"
                       "stock_deducted INTEGER NOT NULL DEFAULT 0, handled_by TEXT NOT NULL DEFAULT '',"
                       "payload TEXT NOT NULL, signature BLOB NOT NULL,"
                       "created_at TEXT NOT NULL, updated_at TEXT NOT NULL, sent_at TEXT, completed_at TEXT)"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS request_items("
                       "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                       "request_id INTEGER NOT NULL REFERENCES requests(id) ON DELETE CASCADE,"
                       "part_id INTEGER NOT NULL REFERENCES parts(id), part_no TEXT NOT NULL, part_name TEXT NOT NULL,"
                       "unit TEXT NOT NULL DEFAULT 'Nos', qty INTEGER NOT NULL CHECK(qty > 0))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS request_events("
                       "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                       "request_id INTEGER NOT NULL REFERENCES requests(id) ON DELETE CASCADE,"
                       "at TEXT NOT NULL, actor TEXT NOT NULL, from_status TEXT NOT NULL DEFAULT '',"
                       "to_status TEXT NOT NULL, note TEXT NOT NULL DEFAULT '')"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_requests_user ON requests(user_id)"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_requests_status ON requests(status)"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_items_request ON request_items(request_id)"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_events_request ON request_events(request_id)"),
        // Database-level guarantee for "a submitted request cannot be modified":
        // the customer-entered columns and the line items are frozen forever.
        QStringLiteral("CREATE TRIGGER IF NOT EXISTS trg_requests_immutable BEFORE UPDATE OF "
                       "client_uuid,user_id,request_date,service_engineer,customer_type,crm_ticket,priority,"
                       "delivery_location,remarks,payload,signature,created_at ON requests "
                       "BEGIN SELECT RAISE(ABORT,'submitted requests are immutable'); END"),
        QStringLiteral("CREATE TRIGGER IF NOT EXISTS trg_items_no_update BEFORE UPDATE ON request_items "
                       "BEGIN SELECT RAISE(ABORT,'submitted request items are immutable'); END"),
        QStringLiteral("CREATE TRIGGER IF NOT EXISTS trg_items_no_delete BEFORE DELETE ON request_items "
                       "BEGIN SELECT RAISE(ABORT,'submitted request items are immutable'); END"),
    };
    for (const QString &sql : ddl) {
        bool ok = false;
        QSqlQuery q = run(sql, {}, &ok);
        if (!ok) {
            *error = q.lastError().text();
            return false;
        }
    }
    return true;
}

void Database::seed()
{
    if (setting(QStringLiteral("customerTypes")).isEmpty()) {
        setListSetting(QStringLiteral("customerTypes"),
                       {"Direct Customer", "Dealer / Distributor", "Service Center", "Warranty", "AMC", "Internal"});
    }
    if (setting(QStringLiteral("serviceEngineers")).isEmpty())
        setListSetting(QStringLiteral("serviceEngineers"), {});

    if (partCount() > 0 || setting(QStringLiteral("seeded")) == QLatin1String("1"))
        return;

    // SAMPLE catalogue so the system is usable on first start. Replace it with the
    // real Dhaksha part list through "Parts > Import CSV" in the officer login.
    struct Seed { const char *no, *name, *category, *desc, *unit; int stock, reorder; };
    static const Seed kParts[] = {
        {"DH-PRP-3090-CW", "Propeller 30x9.0 CW", "Propellers", "Carbon fibre folding propeller, clockwise", "Nos", 40, 10},
        {"DH-PRP-3090-CCW", "Propeller 30x9.0 CCW", "Propellers", "Carbon fibre folding propeller, counter-clockwise", "Nos", 40, 10},
        {"DH-PRP-2480-SET", "Propeller 24x8.0 Pair", "Propellers", "CW + CCW matched pair", "Set", 25, 8},
        {"DH-PRP-CLAMP", "Propeller Clamp", "Propellers", "Folding propeller clamp with screws", "Nos", 60, 15},
        {"DH-MTR-X8", "BLDC Motor X8 100KV", "Motors", "Brushless motor for agri drone arm", "Nos", 18, 6},
        {"DH-MTR-X6", "BLDC Motor X6 180KV", "Motors", "Brushless motor, medium class", "Nos", 14, 6},
        {"DH-MTR-MNT", "Motor Mount", "Motors", "Aluminium motor mount for 40 mm arm", "Nos", 30, 8},
        {"DH-MTR-BRG", "Motor Bearing Kit", "Motors", "Replacement bearing set", "Set", 22, 6},
        {"DH-ESC-80A", "ESC 80A FOC", "Electronics", "Electronic speed controller 80A", "Nos", 20, 6},
        {"DH-ESC-120A", "ESC 120A FOC", "Electronics", "Electronic speed controller 120A", "Nos", 12, 4},
        {"DH-FC-CUBE", "Flight Controller", "Electronics", "Autopilot unit with carrier board", "Nos", 6, 3},
        {"DH-PDB-12S", "Power Distribution Board 12S", "Electronics", "High current PDB", "Nos", 9, 3},
        {"DH-PWR-MOD", "Power Module", "Electronics", "Voltage / current sensing module", "Nos", 11, 4},
        {"DH-GPS-RTK", "GNSS Module (RTK)", "Navigation", "RTK capable GNSS receiver with compass", "Nos", 7, 3},
        {"DH-GPS-STD", "GNSS Module (Standard)", "Navigation", "GNSS receiver with compass", "Nos", 10, 4},
        {"DH-RDR-ALT", "Terrain Radar", "Navigation", "Downward altitude radar", "Nos", 5, 2},
        {"DH-RDR-OBS", "Obstacle Avoidance Radar", "Navigation", "Forward obstacle radar", "Nos", 4, 2},
        {"DH-BAT-12S22", "Battery 12S 22000mAh", "Power", "Smart LiPo flight battery", "Nos", 16, 6},
        {"DH-BAT-14S30", "Battery 14S 30000mAh", "Power", "Smart LiPo flight battery", "Nos", 8, 4},
        {"DH-CHG-3000", "Battery Charger 3000W", "Power", "Dual channel fast charger", "Nos", 5, 2},
        {"DH-CON-AS150", "AS150U Connector Pair", "Power", "Anti-spark battery connector", "Set", 45, 12},
        {"DH-FRM-ARM", "Folding Arm Assembly", "Frame", "Carbon arm tube with folding joint", "Nos", 10, 4},
        {"DH-FRM-FOLD", "Arm Folding Joint", "Frame", "Aluminium folding mechanism", "Nos", 18, 6},
        {"DH-FRM-LG", "Landing Gear Leg", "Frame", "Carbon landing gear tube", "Nos", 20, 6},
        {"DH-FRM-TJNT", "Landing Gear T-Joint", "Frame", "T connector for landing gear", "Nos", 26, 8},
        {"DH-FRM-CNPY", "Canopy Cover", "Frame", "Top canopy shell", "Nos", 6, 2},
        {"DH-SPR-TANK10", "Spray Tank 10L", "Spraying System", "Chemical tank with cap", "Nos", 7, 3},
        {"DH-SPR-PUMP", "Diaphragm Pump", "Spraying System", "Brushless spray pump", "Nos", 12, 4},
        {"DH-SPR-NOZ", "Flat Fan Nozzle", "Spraying System", "Spray nozzle with anti-drip valve", "Nos", 80, 20},
        {"DH-SPR-FLOW", "Flow Sensor", "Spraying System", "Liquid flow meter", "Nos", 9, 3},
        {"DH-SPR-HOSE", "Spray Hose 8mm", "Spraying System", "PU hose, per metre", "Mtr", 120, 30},
        {"DH-SPR-FILT", "Tank Filter", "Spraying System", "Inlet filter mesh", "Nos", 50, 12},
        {"DH-RC-TX", "Remote Controller", "Ground Control", "Hand-held ground control unit with display", "Nos", 5, 2},
        {"DH-RC-RX", "Receiver / Air Unit", "Ground Control", "Data link air module", "Nos", 8, 3},
        {"DH-RC-ANT", "Antenna Set", "Ground Control", "Replacement antenna pair", "Set", 24, 6},
        {"DH-CAM-FPV", "FPV Camera", "Ground Control", "Front view camera module", "Nos", 9, 3},
        {"DH-HW-SCRW", "Screw Kit M3/M4", "Hardware", "Stainless fastener assortment", "Kit", 35, 10},
        {"DH-HW-DAMP", "Vibration Damper Set", "Hardware", "Rubber damper balls", "Set", 40, 10},
        {"DH-HW-LED", "Navigation LED", "Hardware", "Arm status light", "Nos", 28, 8},
        {"DH-HW-CABLE", "Signal Cable Harness", "Hardware", "ESC / CAN signal harness", "Nos", 15, 5},
    };
    m_db.transaction();
    for (const Seed &s : kParts) {
        run(QStringLiteral("INSERT INTO parts(part_no,name,category,description,unit,stock_qty,reorder_level,updated_at) "
                           "VALUES(?,?,?,?,?,?,?,?)"),
            {QString::fromLatin1(s.no), QString::fromLatin1(s.name), QString::fromLatin1(s.category),
             QString::fromLatin1(s.desc), QString::fromLatin1(s.unit), s.stock, s.reorder, nowIso()});
    }
    m_db.commit();
    setSetting(QStringLiteral("seeded"), QStringLiteral("1"));
}

// ---------------------------------------------------------------------------
// settings
// ---------------------------------------------------------------------------

QString Database::setting(const QString &key, const QString &fallback)
{
    const QVariant v = scalar(QStringLiteral("SELECT value FROM settings WHERE key=?"), {key});
    return v.isValid() ? v.toString() : fallback;
}

void Database::setSetting(const QString &key, const QString &value)
{
    run(QStringLiteral("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value"),
        {key, value});
}

QJsonArray Database::listSetting(const QString &key)
{
    return QJsonDocument::fromJson(setting(key, QStringLiteral("[]")).toUtf8()).array();
}

void Database::setListSetting(const QString &key, const QJsonArray &values)
{
    QJsonArray clean;
    QSet<QString> seen;
    for (const QJsonValue &v : values) {
        const QString s = v.toString().trimmed().left(80);
        if (!s.isEmpty() && !seen.contains(s.toLower())) {
            seen.insert(s.toLower());
            clean.append(s);
        }
    }
    setSetting(key, QString::fromUtf8(QJsonDocument(clean).toJson(QJsonDocument::Compact)));
}

// ---------------------------------------------------------------------------
// users & sessions
// ---------------------------------------------------------------------------

static const QString kUserCols =
    QStringLiteral("u.id,u.username,u.full_name,u.company,u.email,u.phone,u.role,u.status,u.public_key,u.created_at");

User Database::userFromQuery(const QSqlQuery &q)
{
    User u;
    u.id = q.value(0).toLongLong();
    u.username = q.value(1).toString();
    u.fullName = q.value(2).toString();
    u.company = q.value(3).toString();
    u.email = q.value(4).toString();
    u.phone = q.value(5).toString();
    u.role = q.value(6).toString();
    u.status = q.value(7).toString();
    u.publicKey = q.value(8).toByteArray();
    u.createdAt = q.value(9).toString();
    return u;
}

std::optional<User> Database::userByName(const QString &username)
{
    QSqlQuery q = run(QStringLiteral("SELECT %1 FROM users u WHERE u.username=?").arg(kUserCols), {username});
    if (!q.next())
        return std::nullopt;
    return userFromQuery(q);
}

std::optional<User> Database::userById(qint64 id)
{
    QSqlQuery q = run(QStringLiteral("SELECT %1 FROM users u WHERE u.id=?").arg(kUserCols), {id});
    if (!q.next())
        return std::nullopt;
    return userFromQuery(q);
}

bool Database::createUser(User &user, QString *error)
{
    bool ok = false;
    user.createdAt = nowIso();
    QSqlQuery q = run(QStringLiteral("INSERT INTO users(username,full_name,company,email,phone,role,status,public_key,created_at) "
                                     "VALUES(?,?,?,?,?,?,'active',?,?)"),
                      {user.username, user.fullName, user.company, user.email, user.phone, user.role, user.publicKey,
                       user.createdAt},
                      &ok);
    if (!ok) {
        *error = QStringLiteral("That username is already taken.");
        return false;
    }
    user.id = q.lastInsertId().toLongLong();
    user.status = QStringLiteral("active");
    return true;
}

QJsonArray Database::users()
{
    return rows(QStringLiteral(
        "SELECT u.id, u.username, u.full_name AS fullName, u.company, u.email, u.phone, u.role, u.status,"
        " u.created_at AS createdAt, hex(u.public_key) AS publicKeyHex,"
        " (SELECT COUNT(*) FROM requests r WHERE r.user_id=u.id) AS requestCount,"
        " (SELECT COUNT(*) FROM requests r WHERE r.user_id=u.id AND r.status='PENDING') AS pendingCount"
        " FROM users u ORDER BY u.role DESC, u.full_name COLLATE NOCASE"));
}

bool Database::setUserStatus(qint64 id, const QString &status)
{
    QSqlQuery q = run(QStringLiteral("UPDATE users SET status=? WHERE id=?"), {status, id});
    if (status == QLatin1String("blocked"))
        deleteSessionsOfUser(id);
    return q.numRowsAffected() > 0;
}

int Database::officerCount()
{
    return scalar(QStringLiteral("SELECT COUNT(*) FROM users WHERE role='officer'")).toInt();
}

void Database::createSession(const QByteArray &tokenHash, qint64 userId, int ttlSeconds)
{
    run(QStringLiteral("INSERT INTO sessions(token_hash,user_id,expires_at) VALUES(?,?,?)"),
        {tokenHash, userId, QDateTime::currentSecsSinceEpoch() + ttlSeconds});
}

std::optional<User> Database::userForSession(const QByteArray &tokenHash)
{
    QSqlQuery q = run(QStringLiteral("SELECT %1 FROM sessions s JOIN users u ON u.id=s.user_id "
                                     "WHERE s.token_hash=? AND s.expires_at>? AND u.status='active'")
                          .arg(kUserCols),
                      {tokenHash, QDateTime::currentSecsSinceEpoch()});
    if (!q.next())
        return std::nullopt;
    return userFromQuery(q);
}

void Database::deleteSession(const QByteArray &tokenHash)
{
    run(QStringLiteral("DELETE FROM sessions WHERE token_hash=?"), {tokenHash});
}

void Database::deleteSessionsOfUser(qint64 userId)
{
    run(QStringLiteral("DELETE FROM sessions WHERE user_id=?"), {userId});
}

void Database::purgeExpiredSessions()
{
    run(QStringLiteral("DELETE FROM sessions WHERE expires_at<=?"), {QDateTime::currentSecsSinceEpoch()});
}

// ---------------------------------------------------------------------------
// parts
// ---------------------------------------------------------------------------

static const QString kPartCols = QStringLiteral(
    "id, part_no AS partNo, name, category, description, unit, stock_qty AS stockQty,"
    " reorder_level AS reorderLevel, active, (image IS NOT NULL) AS hasImage, updated_at AS updatedAt");

QJsonArray Database::parts(bool includeInactive)
{
    return rows(QStringLiteral("SELECT %1 FROM parts %2 ORDER BY category COLLATE NOCASE, name COLLATE NOCASE")
                    .arg(kPartCols, includeInactive ? QString() : QStringLiteral("WHERE active=1")));
}

QJsonObject Database::part(qint64 id)
{
    const QJsonArray r = rows(QStringLiteral("SELECT %1 FROM parts WHERE id=?").arg(kPartCols), {id});
    return r.isEmpty() ? QJsonObject() : r.first().toObject();
}

int Database::partCount()
{
    return scalar(QStringLiteral("SELECT COUNT(*) FROM parts")).toInt();
}

qint64 Database::savePart(qint64 id, const QJsonObject &d, QString *error)
{
    const QString partNo = d.value("partNo").toString().trimmed().left(60);
    const QString name = d.value("name").toString().trimmed().left(120);
    if (partNo.isEmpty() || name.isEmpty()) {
        *error = QStringLiteral("Part number and name are required.");
        return 0;
    }
    QString category = d.value("category").toString().trimmed().left(60);
    if (category.isEmpty())
        category = QStringLiteral("General");
    QString unit = d.value("unit").toString().trimmed().left(20);
    if (unit.isEmpty())
        unit = QStringLiteral("Nos");
    const QVariantList common{partNo, name, category, d.value("description").toString().trimmed().left(500), unit,
                              qMax(0, d.value("stockQty").toInt()), qMax(0, d.value("reorderLevel").toInt()),
                              d.value("active").toBool(true) ? 1 : 0, nowIso()};
    bool ok = false;
    if (id == 0) {
        QSqlQuery q = run(QStringLiteral("INSERT INTO parts(part_no,name,category,description,unit,stock_qty,reorder_level,"
                                         "active,updated_at) VALUES(?,?,?,?,?,?,?,?,?)"),
                          common, &ok);
        id = q.lastInsertId().toLongLong();
    } else {
        QVariantList binds = common;
        binds << id;
        run(QStringLiteral("UPDATE parts SET part_no=?,name=?,category=?,description=?,unit=?,stock_qty=?,"
                           "reorder_level=?,active=?,updated_at=? WHERE id=?"),
            binds, &ok);
    }
    if (!ok) {
        *error = QStringLiteral("Could not save the part. Is the part number already used?");
        return 0;
    }
    return id;
}

bool Database::setPartImage(qint64 id, const QByteArray &data, const QString &mime)
{
    QSqlQuery q = run(QStringLiteral("UPDATE parts SET image=?, image_mime=?, updated_at=? WHERE id=?"),
                      {data.isEmpty() ? QVariant() : QVariant(data), data.isEmpty() ? QVariant() : QVariant(mime),
                       nowIso(), id});
    return q.numRowsAffected() > 0;
}

bool Database::partImage(qint64 id, QByteArray *data, QString *mime, QString *category, QString *partNo)
{
    QSqlQuery q = run(QStringLiteral("SELECT image, image_mime, category, part_no FROM parts WHERE id=?"), {id});
    if (!q.next())
        return false;
    *data = q.value(0).toByteArray();
    *mime = q.value(1).toString();
    *category = q.value(2).toString();
    *partNo = q.value(3).toString();
    return true;
}

QJsonObject Database::importPartsCsv(const QString &csv)
{
    const QList<QStringList> table = parseCsv(csv);
    if (table.size() < 2)
        return {{"error", "The file needs a header row and at least one part row."}};

    // Flexible header matching so an Excel export works without renaming columns.
    QHash<QString, int> col;
    const QStringList header = table.first();
    for (int i = 0; i < header.size(); ++i) {
        QString h = header.at(i).toLower();
        h.remove(QLatin1Char(' ')).remove(QLatin1Char('_')).remove(QLatin1Char('.')).remove(QLatin1Char('-'));
        if (h == "partno" || h == "partnumber" || h == "partcode" || h == "itemcode" || h == "code")
            col.insert("partNo", i);
        else if (h == "name" || h == "partname" || h == "itemname" || h == "item")
            col.insert("name", i);
        else if (h == "category" || h == "group" || h == "type")
            col.insert("category", i);
        else if (h == "description" || h == "details" || h == "remarks")
            col.insert("description", i);
        else if (h == "unit" || h == "uom")
            col.insert("unit", i);
        else if (h == "stockqty" || h == "stock" || h == "qty" || h == "quantity" || h == "available")
            col.insert("stockQty", i);
        else if (h == "reorderlevel" || h == "reorder" || h == "minstock" || h == "minqty")
            col.insert("reorderLevel", i);
    }
    if (!col.contains("partNo") || !col.contains("name"))
        return {{"error", "The header row must contain at least the columns 'part_no' and 'name'."}};

    int created = 0, updated = 0, skipped = 0;
    m_db.transaction();
    for (int r = 1; r < table.size(); ++r) {
        const QStringList &row = table.at(r);
        auto cell = [&](const char *key) { return col.contains(key) ? row.value(col.value(key)) : QString(); };
        QJsonObject d{{"partNo", cell("partNo")}, {"name", cell("name")}, {"category", cell("category")},
                      {"description", cell("description")}, {"unit", cell("unit")},
                      {"stockQty", cell("stockQty").toInt()}, {"reorderLevel", cell("reorderLevel").toInt()}};
        const qint64 existing = scalar(QStringLiteral("SELECT id FROM parts WHERE part_no=?"), {cell("partNo")}).toLongLong();
        QString err;
        if (savePart(existing, d, &err) == 0)
            ++skipped;
        else if (existing)
            ++updated;
        else
            ++created;
    }
    m_db.commit();
    return {{"created", created}, {"updated", updated}, {"skipped", skipped}};
}

// ---------------------------------------------------------------------------
// requests
// ---------------------------------------------------------------------------

QJsonObject Database::createRequest(const User &user, const QJsonObject &p, const QByteArray &payloadJson,
                                    const QByteArray &signature, QString *error, int *httpStatus)
{
    *httpStatus = 400;
    const QString uuid = p.value("clientUuid").toString();
    if (QUuid::fromString(uuid).isNull()) {
        *error = QStringLiteral("Invalid request id.");
        return {};
    }
    const QString date = p.value("requestDate").toString();
    if (!QDate::fromString(date, Qt::ISODate).isValid()) {
        *error = QStringLiteral("Please choose a valid date.");
        return {};
    }
    const QString engineer = p.value("serviceEngineer").toString().trimmed();
    const QString customerType = p.value("customerType").toString().trimmed();
    const QString crm = p.value("crmTicket").toString().trimmed();
    QString priority = p.value("priority").toString();
    if (priority != QLatin1String("Urgent") && priority != QLatin1String("High"))
        priority = QStringLiteral("Normal");
    const QString location = p.value("deliveryLocation").toString().trimmed();
    const QString remarks = p.value("remarks").toString().trimmed();
    if (engineer.isEmpty() || customerType.isEmpty() || crm.isEmpty()) {
        *error = QStringLiteral("Service engineer, customer type and CRM ticket number are required.");
        return {};
    }
    if (engineer.size() > 80 || customerType.size() > 80 || crm.size() > 60 || location.size() > 300
        || remarks.size() > 1000) {
        *error = QStringLiteral("One of the fields is too long.");
        return {};
    }
    const QJsonArray items = p.value("items").toArray();
    if (items.isEmpty() || items.size() > 200) {
        *error = QStringLiteral("Select at least one part.");
        return {};
    }

    // Same signed document submitted twice (double click, network retry) -> return the first one.
    const qint64 existing = scalar(QStringLiteral("SELECT id FROM requests WHERE client_uuid=? AND user_id=?"),
                                   {uuid, user.id}).toLongLong();
    if (existing) {
        *httpStatus = 200;
        return request(existing);
    }

    m_db.transaction();
    bool ok = false;
    const QString now = nowIso();
    QSqlQuery ins = run(QStringLiteral("INSERT INTO requests(client_uuid,user_id,request_date,service_engineer,customer_type,"
                                       "crm_ticket,priority,delivery_location,remarks,status,payload,signature,created_at,"
                                       "updated_at) VALUES(?,?,?,?,?,?,?,?,?,'PENDING',?,?,?,?)"),
                        {uuid, user.id, date, engineer, customerType, crm, priority, location, remarks,
                         QString::fromUtf8(payloadJson), signature, now, now},
                        &ok);
    if (!ok) {
        m_db.rollback();
        *error = QStringLiteral("Could not store the request.");
        *httpStatus = 500;
        return {};
    }
    const qint64 id = ins.lastInsertId().toLongLong();
    QSet<qint64> seen;
    for (const QJsonValue &v : items) {
        const QJsonObject it = v.toObject();
        const qint64 partId = it.value("partId").toInteger();
        const int qty = it.value("qty").toInt();
        QSqlQuery pq = run(QStringLiteral("SELECT part_no,name,unit FROM parts WHERE id=? AND active=1"), {partId});
        if (!pq.next() || qty < 1 || qty > 9999 || seen.contains(partId)) {
            m_db.rollback();
            *error = QStringLiteral("The selected parts list is not valid. Please refresh and try again.");
            return {};
        }
        seen.insert(partId);
        run(QStringLiteral("INSERT INTO request_items(request_id,part_id,part_no,part_name,unit,qty) VALUES(?,?,?,?,?,?)"),
            {id, partId, pq.value(0), pq.value(1), pq.value(2), qty});
    }
    const QString requestNo = QStringLiteral("DI-%1-%2").arg(QDate::currentDate().toString(QStringLiteral("yyMM")))
                                  .arg(id, 5, 10, QLatin1Char('0'));
    run(QStringLiteral("UPDATE requests SET request_no=? WHERE id=?"), {requestNo, id});
    run(QStringLiteral("INSERT INTO request_events(request_id,at,actor,to_status,note) VALUES(?,?,?,'PENDING',?)"),
        {id, now, user.fullName, QStringLiteral("Request submitted and digitally signed")});
    if (!m_db.commit()) {
        m_db.rollback();
        *error = QStringLiteral("Could not store the request.");
        *httpStatus = 500;
        return {};
    }
    *httpStatus = 201;
    return request(id);
}

static const QString kRequestCols = QStringLiteral(
    "r.id, r.request_no AS requestNo, r.request_date AS requestDate, r.service_engineer AS serviceEngineer,"
    " r.customer_type AS customerType, r.crm_ticket AS crmTicket, r.priority, r.delivery_location AS deliveryLocation,"
    " r.remarks, r.status, r.officer_note AS officerNote, r.courier, r.tracking_no AS trackingNo,"
    " r.handled_by AS handledBy, r.created_at AS createdAt, r.updated_at AS updatedAt, r.sent_at AS sentAt,"
    " r.completed_at AS completedAt, u.id AS customerId, u.full_name AS customerName, u.username AS customerUsername,"
    " u.company AS customerCompany,"
    " (SELECT COUNT(*) FROM request_items i WHERE i.request_id=r.id) AS itemCount,"
    " (SELECT COALESCE(SUM(i.qty),0) FROM request_items i WHERE i.request_id=r.id) AS totalQty,"
    " (SELECT group_concat(i.part_name, ', ') FROM request_items i WHERE i.request_id=r.id) AS itemSummary");

QJsonObject Database::requests(const User &viewer, const QUrlQuery &f)
{
    QStringList where;       // every filter except status
    QVariantList binds;
    auto get = [&](const char *key) { return f.queryItemValue(QLatin1String(key), QUrl::FullyDecoded).trimmed(); };

    if (!viewer.isOfficer()) { // customers can only ever see their own requests
        where << QStringLiteral("r.user_id=?");
        binds << viewer.id;
    } else if (const qint64 customerId = get("customerId").toLongLong()) {
        where << QStringLiteral("r.user_id=?");
        binds << customerId;
    }
    if (const QString v = get("customerType"); !v.isEmpty()) {
        where << QStringLiteral("r.customer_type=?");
        binds << v;
    }
    if (const QString v = get("priority"); !v.isEmpty()) {
        where << QStringLiteral("r.priority=?");
        binds << v;
    }
    if (const QString v = get("engineer"); !v.isEmpty()) {
        where << QStringLiteral("r.service_engineer LIKE ? ESCAPE '\\'");
        binds << like(v);
    }
    if (const QString v = get("from"); !v.isEmpty()) {
        where << QStringLiteral("r.request_date>=?");
        binds << v;
    }
    if (const QString v = get("to"); !v.isEmpty()) {
        where << QStringLiteral("r.request_date<=?");
        binds << v;
    }
    if (const qint64 partId = get("partId").toLongLong()) {
        where << QStringLiteral("EXISTS(SELECT 1 FROM request_items i WHERE i.request_id=r.id AND i.part_id=?)");
        binds << partId;
    }
    if (const QString v = get("search"); !v.isEmpty()) {
        where << QStringLiteral("(r.request_no LIKE ? ESCAPE '\\' OR r.crm_ticket LIKE ? ESCAPE '\\'"
                                " OR r.service_engineer LIKE ? ESCAPE '\\' OR u.full_name LIKE ? ESCAPE '\\'"
                                " OR u.company LIKE ? ESCAPE '\\' OR r.delivery_location LIKE ? ESCAPE '\\'"
                                " OR EXISTS(SELECT 1 FROM request_items i WHERE i.request_id=r.id AND"
                                " (i.part_name LIKE ? ESCAPE '\\' OR i.part_no LIKE ? ESCAPE '\\')))");
        for (int i = 0; i < 8; ++i)
            binds << like(v);
    }
    const QString base = QStringLiteral(" FROM requests r JOIN users u ON u.id=r.user_id ")
                         + (where.isEmpty() ? QString() : QStringLiteral("WHERE ") + where.join(QStringLiteral(" AND ")));

    // Counts per status for the current filter (drives the status chips).
    QJsonObject counts;
    int all = 0;
    for (const QString &s : kStatuses)
        counts.insert(s, 0);
    QSqlQuery cq = run(QStringLiteral("SELECT r.status, COUNT(*)") + base + QStringLiteral(" GROUP BY r.status"), binds);
    while (cq.next()) {
        counts.insert(cq.value(0).toString(), cq.value(1).toInt());
        all += cq.value(1).toInt();
    }
    counts.insert(QStringLiteral("ALL"), all);

    QString sql = QStringLiteral("SELECT ") + kRequestCols + base;
    QVariantList listBinds = binds;
    const QString status = get("status");
    if (kStatuses.contains(status)) {
        sql += where.isEmpty() ? QStringLiteral("WHERE ") : QStringLiteral(" AND ");
        sql += QStringLiteral("r.status=?");
        listBinds << status;
    }
    static const QHash<QString, QString> kSort{
        {"newest", "r.id DESC"},
        {"oldest", "r.id ASC"},
        {"date", "r.request_date DESC, r.id DESC"},
        {"customer", "u.full_name COLLATE NOCASE ASC, r.id DESC"},
        {"priority", "CASE r.priority WHEN 'Urgent' THEN 0 WHEN 'High' THEN 1 ELSE 2 END, r.id DESC"},
        {"status", "CASE r.status WHEN 'PENDING' THEN 0 WHEN 'PROCESSING' THEN 1 WHEN 'DISPATCHED' THEN 2"
                   " WHEN 'COMPLETED' THEN 3 ELSE 4 END, r.id DESC"},
    };
    sql += QStringLiteral(" ORDER BY ") + kSort.value(get("sort"), kSort.value("newest"));
    sql += QStringLiteral(" LIMIT ? OFFSET ?");
    listBinds << qBound(1, get("limit").isEmpty() ? 200 : get("limit").toInt(), 500) << qMax(0, get("offset").toInt());

    return {{"rows", rows(sql, listBinds)}, {"counts", counts}};
}

QJsonObject Database::request(qint64 id)
{
    const QJsonArray r = rows(QStringLiteral("SELECT ") + kRequestCols
                                  + QStringLiteral(", r.payload, hex(r.signature) AS signatureHex,"
                                                   " hex(u.public_key) AS publicKeyHex"
                                                   " FROM requests r JOIN users u ON u.id=r.user_id WHERE r.id=?"),
                              {id});
    if (r.isEmpty())
        return {};
    QJsonObject o = r.first().toObject();
    o.insert("items", rows(QStringLiteral("SELECT i.part_id AS partId, i.part_no AS partNo, i.part_name AS partName,"
                                          " i.unit, i.qty, p.stock_qty AS stockQty, p.updated_at AS partUpdatedAt"
                                          " FROM request_items i JOIN parts p ON p.id=i.part_id"
                                          " WHERE i.request_id=? ORDER BY i.id"),
                           {id}));
    o.insert("events", rows(QStringLiteral("SELECT at, actor, from_status AS fromStatus, to_status AS toStatus, note"
                                           " FROM request_events WHERE request_id=? ORDER BY id"),
                            {id}));
    return o;
}

QJsonObject Database::changeStatus(qint64 id, const User &officer, const QJsonObject &body, QString *error)
{
    const QString to = body.value("status").toString();
    const QString from = scalar(QStringLiteral("SELECT status FROM requests WHERE id=?"), {id}).toString();
    if (from.isEmpty()) {
        *error = QStringLiteral("Request not found.");
        return {};
    }
    if (!kStatuses.contains(to) || !transitionAllowed(from, to)) {
        *error = QStringLiteral("A %1 request cannot be changed to %2.").arg(from, to);
        return {};
    }
    const QString note = body.value("note").toString().trimmed().left(500);
    const QString courier = body.value("courier").toString().trimmed().left(80);
    const QString tracking = body.value("trackingNo").toString().trimmed().left(80);
    if (to == QLatin1String("REJECTED") && note.isEmpty()) {
        *error = QStringLiteral("Please give the customer a reason for the rejection.");
        return {};
    }
    const QString now = nowIso();
    const bool leavesStore = to == QLatin1String("DISPATCHED") || to == QLatin1String("COMPLETED");

    m_db.transaction();
    if (leavesStore && scalar(QStringLiteral("SELECT stock_deducted FROM requests WHERE id=?"), {id}).toInt() == 0) {
        // Items physically leave the store exactly once.
        run(QStringLiteral("UPDATE parts SET stock_qty = MAX(0, stock_qty - (SELECT i.qty FROM request_items i "
                           "WHERE i.request_id=? AND i.part_id=parts.id)), updated_at=? "
                           "WHERE id IN (SELECT part_id FROM request_items WHERE request_id=?)"),
            {id, now, id});
        run(QStringLiteral("UPDATE requests SET stock_deducted=1, sent_at=? WHERE id=?"), {now, id});
    }
    run(QStringLiteral("UPDATE requests SET status=?, updated_at=?, handled_by=?,"
                       " officer_note=CASE WHEN ?<>'' THEN ? ELSE officer_note END,"
                       " courier=CASE WHEN ?<>'' THEN ? ELSE courier END,"
                       " tracking_no=CASE WHEN ?<>'' THEN ? ELSE tracking_no END,"
                       " completed_at=CASE WHEN ?='COMPLETED' THEN ? ELSE completed_at END WHERE id=?"),
        {to, now, officer.fullName, note, note, courier, courier, tracking, tracking, to, now, id});
    run(QStringLiteral("INSERT INTO request_events(request_id,at,actor,from_status,to_status,note) VALUES(?,?,?,?,?,?)"),
        {id, now, officer.fullName, from, to, note});
    if (!m_db.commit()) {
        m_db.rollback();
        *error = QStringLiteral("Could not update the request.");
        return {};
    }
    return request(id);
}

QJsonObject Database::sentItems(const QUrlQuery &f)
{
    QStringList where{QStringLiteral("r.stock_deducted=1")};
    QVariantList binds;
    auto get = [&](const char *key) { return f.queryItemValue(QLatin1String(key), QUrl::FullyDecoded).trimmed(); };
    if (const QString v = get("from"); !v.isEmpty()) {
        where << QStringLiteral("substr(r.sent_at,1,10)>=?");
        binds << v;
    }
    if (const QString v = get("to"); !v.isEmpty()) {
        where << QStringLiteral("substr(r.sent_at,1,10)<=?");
        binds << v;
    }
    if (const qint64 v = get("customerId").toLongLong()) {
        where << QStringLiteral("r.user_id=?");
        binds << v;
    }
    if (const QString v = get("category"); !v.isEmpty()) {
        where << QStringLiteral("p.category=?");
        binds << v;
    }
    if (const QString v = get("search"); !v.isEmpty()) {
        where << QStringLiteral("(i.part_name LIKE ? ESCAPE '\\' OR i.part_no LIKE ? ESCAPE '\\' OR r.request_no LIKE ? ESCAPE '\\'"
                                " OR u.full_name LIKE ? ESCAPE '\\' OR u.company LIKE ? ESCAPE '\\'"
                                " OR r.crm_ticket LIKE ? ESCAPE '\\' OR r.tracking_no LIKE ? ESCAPE '\\')");
        for (int i = 0; i < 7; ++i)
            binds << like(v);
    }
    const QString base = QStringLiteral(" FROM request_items i JOIN requests r ON r.id=i.request_id"
                                        " JOIN users u ON u.id=r.user_id JOIN parts p ON p.id=i.part_id WHERE ")
                         + where.join(QStringLiteral(" AND "));
    QJsonObject out;
    out.insert("rows", rows(QStringLiteral("SELECT r.id AS requestId, r.request_no AS requestNo, r.sent_at AS sentAt,"
                                           " r.status, r.crm_ticket AS crmTicket, r.service_engineer AS serviceEngineer,"
                                           " r.courier, r.tracking_no AS trackingNo, r.delivery_location AS deliveryLocation,"
                                           " u.full_name AS customerName, u.company AS customerCompany,"
                                           " i.part_id AS partId, i.part_no AS partNo, i.part_name AS partName,"
                                           " p.category, i.unit, i.qty, p.updated_at AS partUpdatedAt")
                                + base + QStringLiteral(" ORDER BY r.sent_at DESC, i.id LIMIT 2000"),
                            binds));
    out.insert("byPart", rows(QStringLiteral("SELECT i.part_id AS partId, i.part_no AS partNo, i.part_name AS partName,"
                                             " SUM(i.qty) AS qty, COUNT(DISTINCT r.id) AS requests")
                                  + base + QStringLiteral(" GROUP BY i.part_id ORDER BY qty DESC"),
                              binds));
    QSqlQuery t = run(QStringLiteral("SELECT COALESCE(SUM(i.qty),0), COUNT(DISTINCT r.id), COUNT(DISTINCT i.part_id),"
                                     " COUNT(DISTINCT r.user_id)") + base, binds);
    if (t.next())
        out.insert("totals", QJsonObject{{"qty", t.value(0).toInt()}, {"requests", t.value(1).toInt()},
                                         {"parts", t.value(2).toInt()}, {"customers", t.value(3).toInt()}});
    return out;
}

QJsonObject Database::dashboard()
{
    QJsonObject out;
    QJsonObject counts;
    for (const QString &s : kStatuses)
        counts.insert(s, 0);
    QSqlQuery cq = run(QStringLiteral("SELECT status, COUNT(*) FROM requests GROUP BY status"));
    int total = 0;
    while (cq.next()) {
        counts.insert(cq.value(0).toString(), cq.value(1).toInt());
        total += cq.value(1).toInt();
    }
    counts.insert("ALL", total);
    out.insert("statusCounts", counts);

    const QString today = QDate::currentDate().toString(Qt::ISODate);
    const QString monthStart = QDate::currentDate().toString(QStringLiteral("yyyy-MM-01"));
    QJsonObject k;
    k.insert("newToday", scalar(QStringLiteral("SELECT COUNT(*) FROM requests WHERE substr(created_at,1,10)=?"), {today}).toInt());
    k.insert("completedThisMonth",
             scalar(QStringLiteral("SELECT COUNT(*) FROM requests WHERE status='COMPLETED' AND substr(completed_at,1,10)>=?"),
                    {monthStart}).toInt());
    k.insert("itemsSent", scalar(QStringLiteral("SELECT COALESCE(SUM(i.qty),0) FROM request_items i JOIN requests r "
                                                "ON r.id=i.request_id WHERE r.stock_deducted=1")).toInt());
    k.insert("itemsSentThisMonth",
             scalar(QStringLiteral("SELECT COALESCE(SUM(i.qty),0) FROM request_items i JOIN requests r ON r.id=i.request_id "
                                   "WHERE r.stock_deducted=1 AND substr(r.sent_at,1,10)>=?"), {monthStart}).toInt());
    k.insert("customers", scalar(QStringLiteral("SELECT COUNT(*) FROM users WHERE role='customer'")).toInt());
    k.insert("urgentOpen", scalar(QStringLiteral("SELECT COUNT(*) FROM requests WHERE priority='Urgent' AND status IN "
                                                 "('PENDING','PROCESSING')")).toInt());
    k.insert("avgTurnaroundHours",
             scalar(QStringLiteral("SELECT COALESCE(AVG((julianday(completed_at)-julianday(created_at))*24),0) "
                                   "FROM requests WHERE status='COMPLETED'")).toDouble());
    k.insert("oldestPendingDays",
             scalar(QStringLiteral("SELECT COALESCE(MAX(julianday('now')-julianday(created_at)),0) FROM requests "
                                   "WHERE status='PENDING'")).toDouble());
    out.insert("kpi", k);

    // Requests received vs. items sent for each of the last 14 days.
    QJsonArray daily;
    const QDate start = QDate::currentDate().addDays(-13);
    QHash<QString, int> received, sent;
    QSqlQuery dq = run(QStringLiteral("SELECT substr(created_at,1,10), COUNT(*) FROM requests WHERE substr(created_at,1,10)>=? GROUP BY 1"),
                       {start.toString(Qt::ISODate)});
    while (dq.next())
        received.insert(dq.value(0).toString(), dq.value(1).toInt());
    QSqlQuery sq = run(QStringLiteral("SELECT substr(sent_at,1,10), COUNT(*) FROM requests WHERE stock_deducted=1 AND "
                                      "substr(sent_at,1,10)>=? GROUP BY 1"), {start.toString(Qt::ISODate)});
    while (sq.next())
        sent.insert(sq.value(0).toString(), sq.value(1).toInt());
    for (int i = 0; i < 14; ++i) {
        const QDate d = start.addDays(i);
        const QString key = d.toString(Qt::ISODate);
        daily.append(QJsonObject{{"date", key}, {"label", d.toString(QStringLiteral("dd MMM"))},
                                 {"received", received.value(key)}, {"sent", sent.value(key)}});
    }
    out.insert("daily", daily);

    out.insert("topParts", rows(QStringLiteral(
        "SELECT i.part_id AS partId, i.part_no AS partNo, i.part_name AS name, SUM(i.qty) AS qty, p.updated_at AS partUpdatedAt"
        " FROM request_items i JOIN requests r ON r.id=i.request_id JOIN parts p ON p.id=i.part_id"
        " WHERE r.stock_deducted=1 GROUP BY i.part_id ORDER BY qty DESC LIMIT 8")));
    out.insert("mostRequested", rows(QStringLiteral(
        "SELECT i.part_id AS partId, i.part_no AS partNo, i.part_name AS name, SUM(i.qty) AS qty"
        " FROM request_items i JOIN requests r ON r.id=i.request_id WHERE r.status IN ('PENDING','PROCESSING')"
        " GROUP BY i.part_id ORDER BY qty DESC LIMIT 8")));
    out.insert("byCustomer", rows(QStringLiteral(
        "SELECT u.id AS customerId, u.full_name AS name, u.company, COUNT(*) AS requests,"
        " SUM(CASE WHEN r.status='PENDING' THEN 1 ELSE 0 END) AS pending"
        " FROM requests r JOIN users u ON u.id=r.user_id GROUP BY u.id ORDER BY requests DESC LIMIT 8")));
    out.insert("byCustomerType", rows(QStringLiteral(
        "SELECT customer_type AS name, COUNT(*) AS requests FROM requests GROUP BY customer_type ORDER BY requests DESC")));
    out.insert("lowStock", rows(QStringLiteral(
        "SELECT id AS partId, part_no AS partNo, name, stock_qty AS stockQty, reorder_level AS reorderLevel,"
        " updated_at AS partUpdatedAt FROM parts WHERE active=1 AND stock_qty<=reorder_level"
        " ORDER BY (stock_qty*1.0/MAX(reorder_level,1)) LIMIT 12")));
    out.insert("recent", rows(QStringLiteral(
        "SELECT e.at, e.actor, e.from_status AS fromStatus, e.to_status AS toStatus, e.note, r.id AS requestId,"
        " r.request_no AS requestNo, u.full_name AS customerName FROM request_events e"
        " JOIN requests r ON r.id=e.request_id JOIN users u ON u.id=r.user_id ORDER BY e.id DESC LIMIT 12")));
    return out;
}

QJsonObject Database::customerSummary(const User &user)
{
    QJsonObject counts;
    for (const QString &s : kStatuses)
        counts.insert(s, 0);
    QSqlQuery cq = run(QStringLiteral("SELECT status, COUNT(*) FROM requests WHERE user_id=? GROUP BY status"), {user.id});
    while (cq.next())
        counts.insert(cq.value(0).toString(), cq.value(1).toInt());
    return counts;
}
