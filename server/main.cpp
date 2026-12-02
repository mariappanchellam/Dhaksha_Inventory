// Dhaksha Inventory - server executable.
#include "ApiServer.h"
#include "Database.h"
#include "crypto.h"

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonObject>
#include <QTextStream>

int main(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("dhaksha-inventory-server"));
    QCoreApplication::setApplicationVersion(QStringLiteral("1.0"));

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Dhaksha Inventory request server"));
    parser.addHelpOption();
    parser.addVersionOption();
    parser.addOptions({
        {{"p", "port"}, "Port to listen on (default 8080).", "port", "8080"},
        {{"a", "address"}, "Address to listen on (default 0.0.0.0).", "address", "0.0.0.0"},
        {{"d", "database"}, "SQLite database file (default ./dhaksha_inventory.db).", "file", "dhaksha_inventory.db"},
        {{"w", "web-root"}, "Folder with the WebAssembly client (index.html ...).", "dir"},
        {"cert", "TLS certificate chain in PEM format (enables HTTPS).", "file"},
        {"key", "TLS private key in PEM format.", "file"},
        {"origin", "Allowed CORS origin (default *).", "origin", "*"},
        {"import-parts", "Import a price list (.xlsx or .csv) into the catalogue at start-up.", "file"},
        {"print-setup-code", "Print the officer setup code stored in the database and exit."},
    });
    parser.process(app);

    QTextStream out(stdout);
    Database db;
    QString error;
    if (!db.open(parser.value("database"), &error)) {
        out << "Cannot open database: " << error << Qt::endl;
        return 1;
    }
    if (db.setting("officerInviteCode").isEmpty())
        db.setSetting("officerInviteCode", QString::fromLatin1(dcrypto::randomBytes(9).toBase64(QByteArray::Base64UrlEncoding)));

    if (parser.isSet("print-setup-code")) {
        out << db.setting("officerInviteCode") << Qt::endl;
        return 0;
    }

    if (parser.isSet("import-parts")) {
        QFile f(parser.value("import-parts"));
        if (!f.open(QIODevice::ReadOnly)) {
            out << "Cannot read " << parser.value("import-parts") << Qt::endl;
            return 1;
        }
        const QByteArray content = f.readAll();
        const QJsonObject r = parser.value("import-parts").endsWith(QLatin1String(".xlsx"), Qt::CaseInsensitive)
                                  ? db.importPartsXlsx(content, false)
                                  : db.importPartsCsv(QString::fromUtf8(content), false);
        if (r.contains("error")) {
            out << "Import failed: " << r.value("error").toString() << Qt::endl;
            return 1;
        }
        out << "Imported price list: " << r.value("created").toInt() << " new, " << r.value("updated").toInt()
            << " updated, " << r.value("skipped").toInt() << " skipped" << Qt::endl;
    }

    ServerOptions options;
    options.port = parser.value("port").toUShort();
    options.address = parser.value("address");
    options.webRoot = parser.isSet("web-root") ? QDir(parser.value("web-root")).absolutePath() : QString();
    options.certFile = parser.value("cert");
    options.keyFile = parser.value("key");
    options.allowedOrigin = parser.value("origin");

    ApiServer server(&db, options);
    if (!server.start(&error)) {
        out << error << Qt::endl;
        return 1;
    }
    const QString scheme = options.certFile.isEmpty() ? QStringLiteral("http") : QStringLiteral("https");
    out << "Dhaksha Inventory server running on " << scheme << "://" << options.address << ":" << options.port << Qt::endl;
    out << "  database : " << QDir().absoluteFilePath(parser.value("database")) << Qt::endl;
    out << "  web root : " << (options.webRoot.isEmpty() ? QStringLiteral("(not served)") : options.webRoot) << Qt::endl;
    if (db.officerCount() == 0) {
        out << "\n  No inventory officer exists yet. Open the site, choose 'Inventory Officer' >\n"
               "  'Create account' and enter this one-time setup code:\n\n      "
            << db.setting("officerInviteCode") << "\n" << Qt::endl;
    }
    if (options.certFile.isEmpty())
        out << "  NOTE: running without TLS. Put HTTPS in front of this server before using it on the internet." << Qt::endl;
    return app.exec();
}
