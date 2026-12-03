#include "Database.h"

#include "XlsxReader.h"

#include <QDate>
#include <QDateTime>
#include <QJsonDocument>
#include <QRegularExpression>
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
// The delimiter (comma, semicolon or tab) is detected from the header line.
QList<QStringList> parseCsv(QString text)
{
    if (text.startsWith(QChar(0xFEFF)))
        text.remove(0, 1);
    const QString firstLine = text.left(text.indexOf(QLatin1Char('\n')));
    QChar sep = QLatin1Char(',');
    for (const QChar candidate : {QLatin1Char(';'), QLatin1Char('\t')})
        if (firstLine.count(candidate) > firstLine.count(sep))
            sep = candidate;

    QList<QStringList> out;
    QStringList row;
    QString field;
    bool quoted = false;
    auto endRow = [&] {
        row << field.trimmed();
        field.clear();
        if (row.size() > 1 || !row.first().isEmpty())
            out << row;
        row.clear();
    };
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
        } else if (c == sep) {
            row << field.trimmed();
            field.clear();
        } else if (c == QLatin1Char('\n')) {
            endRow();
        } else if (c != QLatin1Char('\r')) {
            field += c;
        }
    }
    endRow();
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
            {"createdAt", createdAt}, {"approved", approved}};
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

    // Columns added after the first release (keeps existing databases working).
    auto addColumn = [this](const char *table, const char *column, const char *decl) {
        const int exists = scalar(QStringLiteral("SELECT COUNT(*) FROM pragma_table_info('%1') WHERE name=?")
                                      .arg(QLatin1String(table)), {QLatin1String(column)}).toInt();
        if (!exists)
            run(QStringLiteral("ALTER TABLE %1 ADD COLUMN %2 %3").arg(QLatin1String(table), QLatin1String(column), QLatin1String(decl)));
    };
    addColumn("parts", "hsn", "TEXT NOT NULL DEFAULT ''");
    addColumn("parts", "gst_rate", "REAL NOT NULL DEFAULT 0");        // percent, e.g. 18
    addColumn("parts", "dealer_price", "REAL NOT NULL DEFAULT 0");    // excl. GST
    addColumn("parts", "customer_price", "REAL NOT NULL DEFAULT 0");  // customer sale price incl. GST
    addColumn("parts", "mrp", "REAL NOT NULL DEFAULT 0");             // excl. GST
    addColumn("parts", "activity", "TEXT NOT NULL DEFAULT ''");
    addColumn("parts", "hours", "REAL NOT NULL DEFAULT 0");
    addColumn("parts", "store_location", "TEXT NOT NULL DEFAULT ''");
    addColumn("requests", "drone_serial", "TEXT NOT NULL DEFAULT ''");
    addColumn("users", "approved", "INTEGER NOT NULL DEFAULT 1");   // existing accounts stay usable
    addColumn("request_items", "unit_price", "REAL NOT NULL DEFAULT 0");

    // Database-level guarantee for "a submitted request cannot be modified":
    // the customer-entered columns and the line items are frozen forever.
    addColumn("requests", "delivery_address", "TEXT NOT NULL DEFAULT ''");
    addColumn("requests", "contact_phone", "TEXT NOT NULL DEFAULT ''");
    // ZA = free of cost (warranty), ZB = paid. Decided by the inventory officer per line.
    addColumn("request_items", "warranty_type", "TEXT NOT NULL DEFAULT 'ZB'");

    run(QStringLiteral("DROP TRIGGER IF EXISTS trg_requests_immutable"));
    run(QStringLiteral("DROP TRIGGER IF EXISTS trg_requests_locked"));
    run(QStringLiteral("CREATE TRIGGER IF NOT EXISTS trg_requests_locked2 BEFORE UPDATE OF "
                       "client_uuid,user_id,request_date,service_engineer,customer_type,crm_ticket,priority,"
                       "delivery_location,delivery_address,contact_phone,drone_serial,remarks,payload,signature,"
                       "created_at ON requests "
                       "BEGIN SELECT RAISE(ABORT,'submitted requests are immutable'); END"));
    // What the customer asked for (part, quantity, price snapshot) stays frozen;
    // only the officer's warranty decision on a line may change.
    run(QStringLiteral("DROP TRIGGER IF EXISTS trg_items_no_update"));
    run(QStringLiteral("CREATE TRIGGER IF NOT EXISTS trg_items_locked BEFORE UPDATE OF "
                       "request_id,part_id,part_no,part_name,unit,qty,unit_price ON request_items "
                       "BEGIN SELECT RAISE(ABORT,'submitted request items are immutable'); END"));
    return true;
}

void Database::seed()
{
    const QJsonArray customerTypes{"Direct Customer", "Dealer/Distributor", "IFFCO", "C12", "C12-DIDI", "DHQ4"};
    const QJsonArray oldDefault{"Direct Customer", "Dealer / Distributor", "Service Center", "Warranty", "AMC", "Internal"};
    // also replaces the list of the first release, unless the officer has edited it
    if (setting(QStringLiteral("customerTypes")).isEmpty() || listSetting(QStringLiteral("customerTypes")) == oldDefault)
        setListSetting(QStringLiteral("customerTypes"), customerTypes);
    if (setting(QStringLiteral("serviceEngineers")).isEmpty())
        setListSetting(QStringLiteral("serviceEngineers"), {});

    if (setting(QStringLiteral("requireApproval")).isEmpty())
        setSetting(QStringLiteral("requireApproval"), QStringLiteral("1"));
    if (setting(QStringLiteral("trackStock")).isEmpty())
        setSetting(QStringLiteral("trackStock"), QStringLiteral("0"));
    if (setting(QStringLiteral("showMrpToCustomers")).isEmpty())
        setSetting(QStringLiteral("showMrpToCustomers"), QStringLiteral("0"));
    // The parts catalogue is NOT shipped with the program. Load the company price list
    // with "Parts > Import price list" in the officer login (or --import-parts on the server).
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
    QStringLiteral("u.id,u.username,u.full_name,u.company,u.email,u.phone,u.role,u.status,u.public_key,u.created_at,u.approved");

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
    u.approved = q.value(10).toInt() != 0;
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
    QSqlQuery q = run(QStringLiteral("INSERT INTO users(username,full_name,company,email,phone,role,status,public_key,created_at,approved) "
                                     "VALUES(?,?,?,?,?,?,'active',?,?,?)"),
                      {user.username, user.fullName, user.company, user.email, user.phone, user.role, user.publicKey,
                       user.createdAt, user.approved ? 1 : 0},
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
        " , u.approved"
        " FROM users u ORDER BY u.approved ASC, u.role DESC, u.full_name COLLATE NOCASE"));
}

bool Database::approveUser(qint64 id)
{
    return run(QStringLiteral("UPDATE users SET approved=1 WHERE id=?"), {id}).numRowsAffected() > 0;
}

int Database::pendingUserCount()
{
    return scalar(QStringLiteral("SELECT COUNT(*) FROM users WHERE approved=0 AND status='active'")).toInt();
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
                                     "WHERE s.token_hash=? AND s.expires_at>? AND u.status='active' AND u.approved=1")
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
    " reorder_level AS reorderLevel, active, (image IS NOT NULL) AS hasImage, updated_at AS updatedAt,"
    " hsn, gst_rate AS gstRate, dealer_price AS dealerPrice, customer_price AS customerPrice, mrp,"
    " activity, hours, store_location AS storeLocation");

QJsonArray Database::parts(bool includeInactive)
{
    return rows(QStringLiteral("SELECT %1 FROM parts %2 ORDER BY id")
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

// Groups a spare by key words in its description (the price list has no category column).
QString Database::guessCategory(const QString &description)
{
    const QString d = QLatin1Char(' ') + description.toLower() + QLatin1Char(' ');
    struct Rule { const char *category; const char *words; };
    static const Rule kRules[] = {
        {"Propellers", "propeller| prop "},
        {"Batteries & Charging", "battery|lithium|lipo|charger|mah "},
        {"Spraying System", "tank|nozzle|pump|festo|spray|spary|flow sensor|drain|level guage|shutoff|pesticide"},
        {"Fasteners", " ss ahs|screw|lock nut| nut |washer|rivet|spacer|grommet|m6 nut"},
        {"Tools", "allen key|plier|piller|driver|tool|multimeter|drill|dremel|cutter|gun|knife|socket|sprit level|checker|anemometer|ph meter|tripod"},
        {"Consumables", "tape|glue|gloves|thinner|paste|wd40|solder|sticker|marker|sand paper|locktite|thread locker|ipa |cable tie|flim|velcro"},
        {"Radio & Camera", "transmit|receiver|antenna|mk15|t12|rf cable|camera|gimbal|filter (lw|video"},
        {"Navigation & Sensors", "gps|gnss|emlid|sensor|autopilot|autopiltot|auto pilot|flight controller|terrain|obstacle"},
        {"Motors & ESC", "motor| esc|servo"},
        {"Electrical", " awg|connector|xt60|xt 60|xt90|xt 90|as150|cable|wire|pdb|power module|power cube|bec |relay|buck|shrink|plug|sleeve|spiral|copper"},
        {"Frame & Structure", "plate|arm |arm-|clamp|landing|canopy|frame|holder|carbon|skit|tube|closer|quick release|coupling|damper|cushion|stand"},
        {"Manuals & Packing", "manual| lb |box|bag|foam|pouch|case"},
    };
    for (const Rule &rule : kRules) {
        const QStringList words = QString::fromLatin1(rule.words).split(QLatin1Char('|'));
        for (const QString &w : words)
            if (d.contains(w))
                return QString::fromLatin1(rule.category);
    }
    return QStringLiteral("General");
}

qint64 Database::savePart(qint64 id, const QJsonObject &d, QString *error)
{
    const QString partNo = d.value("partNo").toVariant().toString().trimmed().left(60);
    const QString name = d.value("name").toString().simplified().left(160);
    if (partNo.isEmpty() || name.isEmpty()) {
        *error = QStringLiteral("Part code and description are required.");
        return 0;
    }
    QString category = d.value("category").toString().trimmed().left(60);
    if (category.isEmpty())
        category = guessCategory(name);
    QString unit = d.value("unit").toString().trimmed().left(20);
    if (unit.isEmpty())
        unit = QStringLiteral("Nos");
    auto money = [&](const char *key) { return qMax(0.0, d.value(QLatin1String(key)).toDouble()); };
    // a null QString would be stored as SQL NULL, the columns are NOT NULL
    auto text = [&](const char *key, int max) {
        const QString v = d.value(QLatin1String(key)).toVariant().toString().trimmed().left(max);
        return v.isNull() ? QStringLiteral("") : v;
    };
    const QVariantList common{partNo, name, category, text("description", 500), unit,
                              qMax(0, d.value("stockQty").toInt()), qMax(0, d.value("reorderLevel").toInt()),
                              d.value("active").toBool(true) ? 1 : 0, nowIso(),
                              text("hsn", 20), qBound(0.0, d.value("gstRate").toDouble(), 100.0),
                              money("dealerPrice"), money("customerPrice"), money("mrp"),
                              text("activity", 120), qBound(0.0, d.value("hours").toDouble(), 999.0),
                              text("storeLocation", 40)};
    bool ok = false;
    if (id == 0) {
        QSqlQuery q = run(QStringLiteral("INSERT INTO parts(part_no,name,category,description,unit,stock_qty,reorder_level,"
                                         "active,updated_at,hsn,gst_rate,dealer_price,customer_price,mrp,activity,hours,"
                                         "store_location) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)"),
                          common, &ok);
        id = q.lastInsertId().toLongLong();
    } else {
        QVariantList binds = common;
        binds << id;
        run(QStringLiteral("UPDATE parts SET part_no=?,name=?,category=?,description=?,unit=?,stock_qty=?,"
                           "reorder_level=?,active=?,updated_at=?,hsn=?,gst_rate=?,dealer_price=?,customer_price=?,"
                           "mrp=?,activity=?,hours=?,store_location=? WHERE id=?"),
            binds, &ok);
    }
    if (!ok) {
        *error = QStringLiteral("Could not save the part. Is the part code already used?");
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

// Imports the price list. Works directly with the CSV export of the company sheet
// ("Material", "Material Description", "HSN", "GST Rate", "MRP ..." columns) and with the
// simple part_no,name,... layout. Existing parts (same code) are updated, photos are kept.
QJsonObject Database::importPartsCsv(const QString &csv, bool hideMissing)
{
    return importPartsTable(parseCsv(csv), hideMissing);
}

static QString normalizedHeader(const QString &text)
{
    QString h = text.toLower();
    h.remove(QRegularExpression(QStringLiteral("[^a-z0-9]")));
    return h;
}

bool Database::hasPartColumns(const QStringList &header)
{
    bool code = false, name = false;
    for (const QString &cell : header) {
        const QString h = normalizedHeader(cell);
        code = code || h == "material" || h == "materialcode" || h == "partno" || h == "partnumber" || h == "partcode" || h == "itemcode" || h == "code";
        name = name || h == "materialdescription" || h == "name" || h == "partname" || h == "itemname" || h == "item" || h == "description";
    }
    return code && name;
}

QJsonObject Database::importPartsXlsx(const QByteArray &fileContent, bool hideMissing)
{
    QString error;
    const QList<XlsxSheet> sheets = readXlsx(fileContent, &error);
    if (sheets.isEmpty())
        return {{"error", error}};
    for (const XlsxSheet &sheet : sheets) {
        // the heading row is not always the very first row
        for (int r = 0; r < qMin(10, int(sheet.rows.size())); ++r) {
            if (hasPartColumns(sheet.rows.at(r))) {
                QJsonObject result = importPartsTable(sheet.rows.mid(r), hideMissing);
                result.insert("sheet", sheet.name.trimmed());
                return result;
            }
        }
    }
    return {{"error", "No sheet with a part code column ('Material') and a description column ('Material Description') was found in this Excel file."}};
}

QJsonObject Database::importPartsTable(const QList<QStringList> &table, bool hideMissing)
{
    if (table.size() < 2)
        return {{"error", "The file needs a header row and at least one part row."}};

    QHash<QString, int> col;
    const QStringList header = table.first();
    auto put = [&](const char *key, int i) { if (!col.contains(key)) col.insert(key, i); };
    for (int i = 0; i < header.size(); ++i) {
        const QString h = normalizedHeader(header.at(i));
        if (h == "material" || h == "materialcode" || h == "partno" || h == "partnumber" || h == "partcode" || h == "itemcode" || h == "code")
            put("partNo", i);
        else if (h == "materialdescription" || h == "name" || h == "partname" || h == "itemname" || h == "item")
            put("name", i);
        else if (h == "description" || h == "details")
            put(col.contains("name") ? "description" : "name", i);
        else if (h == "category" || h == "group")
            put("category", i);
        else if (h == "unit" || h == "uom")
            put("unit", i);
        else if (h == "stockqty" || h == "stock" || h == "qty" || h == "quantity" || h == "available")
            put("stockQty", i);
        else if (h.startsWith("reorder") || h == "minstock" || h == "minqty")
            put("reorderLevel", i);
        else if (h == "hsn" || h == "hsncode" || h == "controlcode")
            put("hsn", i);
        else if (h == "gstrate" || h == "gst" || h == "taxpercentage" || h == "tax")
            put("gstRate", i);
        else if (h.startsWith("delaerpricedp") || h.startsWith("dealerpricedp") || h == "dealerprice" || h == "dp")
            put("dealerPrice", i);
        else if (h.startsWith("customersaleprice") || h == "customerprice")
            put("customerPrice", i);
        else if (h.startsWith("mrp"))
            put("mrp", i);
        else if (h.startsWith("activity"))
            put("activity", i);
        else if (h == "hours" || h == "hour")
            put("hours", i);
        else if (h == "slocation" || h == "storelocation" || h == "storagelocation")
            put("storeLocation", i);
    }
    if (!col.contains("partNo") || !col.contains("name"))
        return {{"error", "The header row must contain the part code ('Material' or 'part_no') and the description ('Material Description' or 'name')."}};

    auto number = [](QString text) {
        const bool percent = text.contains(QLatin1Char('%'));
        text.remove(QRegularExpression(QStringLiteral("[^0-9.\\-]")));
        double v = text.toDouble();
        Q_UNUSED(percent)
        return v;
    };
    int created = 0, updated = 0, skipped = 0, hidden = 0;
    QSet<QString> seen;
    m_db.transaction();
    for (int r = 1; r < table.size(); ++r) {
        const QStringList &row = table.at(r);
        auto cell = [&](const char *key) { return col.contains(key) ? row.value(col.value(key)).trimmed() : QString(); };
        QString partNo = cell("partNo");
        if (partNo.endsWith(QLatin1String(".0"))) // Excel sometimes exports whole numbers as 17250.0
            partNo.chop(2);
        if (partNo.isEmpty() || cell("name").isEmpty() || seen.contains(partNo)) {
            if (!partNo.isEmpty() || !cell("name").isEmpty())
                ++skipped;
            continue;
        }
        seen.insert(partNo);
        const qint64 existing = scalar(QStringLiteral("SELECT id FROM parts WHERE part_no=?"), {partNo}).toLongLong();
        QJsonObject d = existing ? part(existing) : QJsonObject();   // keep values the file does not carry
        d.insert("partNo", partNo);
        d.insert("name", cell("name"));
        d.insert("active", true);
        for (const char *key : {"category", "description", "unit", "hsn", "activity", "storeLocation"})
            if (col.contains(key))
                d.insert(QLatin1String(key), cell(key) == QLatin1String("0") && QLatin1String(key) == QLatin1String("activity") ? QString() : cell(key));
        for (const char *key : {"dealerPrice", "customerPrice", "mrp", "hours"})
            if (col.contains(key))
                d.insert(QLatin1String(key), number(cell(key)));
        for (const char *key : {"stockQty", "reorderLevel"})
            if (col.contains(key))
                d.insert(QLatin1String(key), int(number(cell(key))));
        if (col.contains("gstRate")) {
            double rate = number(cell("gstRate"));
            if (rate > 0 && rate < 1)      // 0.18 -> 18 %
                rate *= 100;
            d.insert("gstRate", rate);
        }
        if (!existing && !col.contains("category"))
            d.remove("category");
        QString err;
        if (savePart(existing, d, &err) == 0)
            ++skipped;
        else if (existing)
            ++updated;
        else
            ++created;
    }
    if (hideMissing && !seen.isEmpty()) {
        // Parts that are no longer in the price list are hidden from customers (never deleted:
        // old requests still refer to them).
        QSqlQuery q = run(QStringLiteral("SELECT id, part_no FROM parts WHERE active=1"));
        QList<qint64> toHide;
        while (q.next())
            if (!seen.contains(q.value(1).toString()))
                toHide << q.value(0).toLongLong();
        for (qint64 id : toHide)
            run(QStringLiteral("UPDATE parts SET active=0, updated_at=? WHERE id=?"), {nowIso(), id});
        hidden = toHide.size();
    }
    m_db.commit();
    return {{"created", created}, {"updated", updated}, {"skipped", skipped}, {"hidden", hidden}};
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
    const QString priority = p.value("urgency").toString() == QLatin1String("Urgent") ? QStringLiteral("Urgent")
                                                                                      : QStringLiteral("Normal");
    const QString location = p.value("location").toString().trimmed();
    const QString droneSerial = p.value("droneSerial").toString().trimmed();
    const QString remarks = p.value("remarks").toString().trimmed();
    const QString address = p.value("deliveryAddress").toString().trimmed();
    const QString phone = p.value("contactPhone").toString().trimmed();
    if (crm.isEmpty() || engineer.isEmpty() || droneSerial.isEmpty() || location.isEmpty()) {
        *error = QStringLiteral("Enter ticket number, engineer name, drone serial no. and location.");
        return {};
    }
    if (address.size() < 10) {
        *error = QStringLiteral("Enter the full delivery address (door no., street, area, city, state, PIN code) "
                                "so the parts can be dispatched to the right place.");
        return {};
    }
    if (address.size() > 600 || phone.size() > 30) {
        *error = QStringLiteral("One of the fields is too long.");
        return {};
    }
    if (customerType.isEmpty()) {
        *error = QStringLiteral("Choose the customer type.");
        return {};
    }
    if (engineer.size() > 80 || customerType.size() > 80 || crm.size() > 60 || location.size() > 300
        || droneSerial.size() > 60 || remarks.size() > 1000) {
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
                                       "crm_ticket,priority,delivery_location,drone_serial,remarks,delivery_address,contact_phone,"
                                       "status,payload,signature,created_at,updated_at) "
                                       "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'PENDING',?,?,?,?)"),
                        {uuid, user.id, date, engineer, customerType, crm, priority, location, droneSerial, remarks,
                         address, phone,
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
        QSqlQuery pq = run(QStringLiteral("SELECT part_no,name,unit,mrp FROM parts WHERE id=? AND active=1"), {partId});
        if (!pq.next() || qty < 1 || qty > 9999 || seen.contains(partId)) {
            m_db.rollback();
            *error = QStringLiteral("The selected parts list is not valid. Please refresh and try again.");
            return {};
        }
        seen.insert(partId);
        // the MRP of today is stored with the line, later price changes do not alter old requests
        run(QStringLiteral("INSERT INTO request_items(request_id,part_id,part_no,part_name,unit,qty,unit_price) VALUES(?,?,?,?,?,?,?)"),
            {id, partId, pq.value(0), pq.value(1), pq.value(2), qty, pq.value(3)});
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
    " r.customer_type AS customerType, r.crm_ticket AS crmTicket, r.priority AS urgency, r.delivery_location AS location,"
    " r.drone_serial AS droneSerial, r.delivery_address AS deliveryAddress, r.contact_phone AS contactPhone,"
    " (SELECT COUNT(*) FROM request_items i WHERE i.request_id=r.id AND i.warranty_type='ZA') AS freeItemCount,"
    " r.remarks, r.status, r.officer_note AS officerNote, r.courier, r.tracking_no AS trackingNo,"
    " r.handled_by AS handledBy, r.created_at AS createdAt, r.updated_at AS updatedAt, r.sent_at AS sentAt,"
    " r.completed_at AS completedAt, u.id AS customerId, u.full_name AS customerName, u.username AS customerUsername,"
    " u.company AS customerCompany,"
    " (SELECT COUNT(*) FROM request_items i WHERE i.request_id=r.id) AS itemCount,"
    " (SELECT COALESCE(SUM(i.qty),0) FROM request_items i WHERE i.request_id=r.id) AS totalQty,"
    " (SELECT COALESCE(SUM((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)),0) FROM request_items i WHERE i.request_id=r.id) AS totalValue,"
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
                                " OR r.drone_serial LIKE ? ESCAPE '\\'"
                                " OR EXISTS(SELECT 1 FROM request_items i WHERE i.request_id=r.id AND"
                                " (i.part_name LIKE ? ESCAPE '\\' OR i.part_no LIKE ? ESCAPE '\\')))");
        for (int i = 0; i < 9; ++i)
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
        {"priority", "CASE r.priority WHEN 'Urgent' THEN 0 ELSE 1 END, r.id DESC"},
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
                                          " i.unit, i.qty, i.unit_price AS unitPrice, i.warranty_type AS warrantyType, p.hsn, p.stock_qty AS stockQty,"
                                          " p.updated_at AS partUpdatedAt"
                                          " FROM request_items i JOIN parts p ON p.id=i.part_id"
                                          " WHERE i.request_id=? ORDER BY i.id"),
                           {id}));
    o.insert("events", rows(QStringLiteral("SELECT at, actor, from_status AS fromStatus, to_status AS toStatus, note"
                                           " FROM request_events WHERE request_id=? ORDER BY id"),
                            {id}));
    return o;
}

// The officer decides for every line whether it is ZA (free of cost) or ZB (paid).
// partId 0 = all lines of the request.
QJsonObject Database::setWarrantyType(qint64 id, qint64 partId, const QString &type, const User &officer, QString *error)
{
    const QString status = scalar(QStringLiteral("SELECT status FROM requests WHERE id=?"), {id}).toString();
    if (status.isEmpty()) {
        *error = QStringLiteral("Request not found.");
        return {};
    }
    if (type != QLatin1String("ZA") && type != QLatin1String("ZB")) {
        *error = QStringLiteral("The warranty type must be ZA or ZB.");
        return {};
    }
    if (status == QLatin1String("COMPLETED") || status == QLatin1String("REJECTED")) {
        *error = QStringLiteral("This request is closed; the warranty type can no longer be changed.");
        return {};
    }
    m_db.transaction();
    QSqlQuery q = partId ? run(QStringLiteral("UPDATE request_items SET warranty_type=? WHERE request_id=? AND part_id=? AND warranty_type<>?"),
                               {type, id, partId, type})
                         : run(QStringLiteral("UPDATE request_items SET warranty_type=? WHERE request_id=? AND warranty_type<>?"),
                               {type, id, type});
    if (q.numRowsAffected() > 0) {
        const QString what = partId ? scalar(QStringLiteral("SELECT part_no || ' ' || part_name FROM request_items WHERE request_id=? AND part_id=?"),
                                             {id, partId}).toString()
                                    : QStringLiteral("all items");
        run(QStringLiteral("INSERT INTO request_events(request_id,at,actor,from_status,to_status,note) VALUES(?,?,?,?,?,?)"),
            {id, nowIso(), officer.fullName, status, status,
             QStringLiteral("Warranty type of %1 set to %2").arg(what, type == QLatin1String("ZA") ? QStringLiteral("ZA (free of cost)")
                                                                                                    : QStringLiteral("ZB (paid)"))});
        run(QStringLiteral("UPDATE requests SET updated_at=? WHERE id=?"), {nowIso(), id});
    }
    m_db.commit();
    return request(id);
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
        if (setting(QStringLiteral("trackStock")) == QLatin1String("1"))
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
                                " OR r.crm_ticket LIKE ? ESCAPE '\\' OR r.tracking_no LIKE ? ESCAPE '\\'"
                                " OR r.drone_serial LIKE ? ESCAPE '\\')");
        for (int i = 0; i < 8; ++i)
            binds << like(v);
    }
    const QString base = QStringLiteral(" FROM request_items i JOIN requests r ON r.id=i.request_id"
                                        " JOIN users u ON u.id=r.user_id JOIN parts p ON p.id=i.part_id WHERE ")
                         + where.join(QStringLiteral(" AND "));
    QJsonObject out;
    out.insert("rows", rows(QStringLiteral("SELECT r.id AS requestId, r.request_no AS requestNo, r.sent_at AS sentAt,"
                                           " r.status, r.crm_ticket AS crmTicket, r.service_engineer AS serviceEngineer,"
                                           " r.courier, r.tracking_no AS trackingNo, r.delivery_location AS location,"
                                           " r.drone_serial AS droneSerial, r.priority AS urgency, p.hsn, p.gst_rate AS gstRate,"
                                           " r.delivery_address AS deliveryAddress, r.contact_phone AS contactPhone,"
                                           " r.customer_type AS customerType, i.warranty_type AS warrantyType,"
                                           " i.unit_price AS unitPrice, ((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)) AS lineValue,"
                                           " u.full_name AS customerName, u.company AS customerCompany,"
                                           " i.part_id AS partId, i.part_no AS partNo, i.part_name AS partName,"
                                           " p.category, i.unit, i.qty, p.updated_at AS partUpdatedAt")
                                + base + QStringLiteral(" ORDER BY r.sent_at DESC, i.id LIMIT 2000"),
                            binds));
    out.insert("byPart", rows(QStringLiteral("SELECT i.part_id AS partId, i.part_no AS partNo, i.part_name AS partName,"
                                             " SUM(i.qty) AS qty, SUM((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)) AS value, COUNT(DISTINCT r.id) AS requests")
                                  + base + QStringLiteral(" GROUP BY i.part_id ORDER BY qty DESC"),
                              binds));
    QSqlQuery t = run(QStringLiteral("SELECT COALESCE(SUM(i.qty),0), COUNT(DISTINCT r.id), COUNT(DISTINCT i.part_id),"
                                     " COUNT(DISTINCT r.user_id), COALESCE(SUM((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)),0)") + base, binds);
    if (t.next())
        out.insert("totals", QJsonObject{{"qty", t.value(0).toInt()}, {"requests", t.value(1).toInt()},
                                         {"parts", t.value(2).toInt()}, {"customers", t.value(3).toInt()},
                                         {"value", t.value(4).toDouble()}});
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
    k.insert("valueSent", scalar(QStringLiteral("SELECT COALESCE(SUM((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)),0) FROM request_items i JOIN requests r "
                                                "ON r.id=i.request_id WHERE r.stock_deducted=1")).toDouble());
    k.insert("valueSentThisMonth",
             scalar(QStringLiteral("SELECT COALESCE(SUM((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)),0) FROM request_items i JOIN requests r ON r.id=i.request_id "
                                   "WHERE r.stock_deducted=1 AND substr(r.sent_at,1,10)>=?"), {monthStart}).toDouble());
    k.insert("valueOpen", scalar(QStringLiteral("SELECT COALESCE(SUM((CASE WHEN i.warranty_type='ZA' THEN 0 ELSE i.qty*i.unit_price END)),0) FROM request_items i JOIN requests r "
                                                "ON r.id=i.request_id WHERE r.status IN ('PENDING','PROCESSING')")).toDouble());
    k.insert("parts", scalar(QStringLiteral("SELECT COUNT(*) FROM parts WHERE active=1")).toInt());
    k.insert("customers", scalar(QStringLiteral("SELECT COUNT(*) FROM users WHERE role='customer'")).toInt());
    k.insert("pendingUsers", pendingUserCount());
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
    const bool trackStock = setting(QStringLiteral("trackStock")) == QLatin1String("1");
    out.insert("trackStock", trackStock);
    out.insert("lowStock", !trackStock ? QJsonArray() : rows(QStringLiteral(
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
