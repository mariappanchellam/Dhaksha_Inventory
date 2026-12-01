// Dhaksha Inventory - QML client. Builds as a desktop app and, with the
// Qt for WebAssembly kit, as the web site served by dhaksha_server.
#include <QApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>

int main(int argc, char *argv[])
{
    QApplication app(argc, argv); // QApplication: the native/browser file dialogs need QtWidgets
    QCoreApplication::setOrganizationName(QStringLiteral("Dhaksha"));
    QCoreApplication::setApplicationName(QStringLiteral("DhakshaInventory"));
    QQuickStyle::setStyle(QStringLiteral("Material"));

    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("DhakshaInventory", "Main");
    return app.exec();
}
