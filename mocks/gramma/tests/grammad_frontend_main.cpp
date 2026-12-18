#include "PreviewMailbox.h"

#include <QFile>
#include <QJsonDocument>
#include <QQmlContext>
#include <QQmlEngine>
#include <memory>
#include <QtQuickTest/quicktest.h>

class IntegrationSetup : public QObject {
    Q_OBJECT
public slots:
    void qmlEngineAvailable(QQmlEngine *engine)
    {
        QFile contract(qEnvironmentVariable("GRAMMA_TEST_CONTRACT"));
        if (!contract.open(QIODevice::ReadOnly)) qFatal("Cannot open list contract fixture");
        engine->rootContext()->setContextProperty("testListContract", QJsonDocument::fromJson(contract.readAll()).object().toVariantMap());
        // Created here, not with this object: its network manager needs the application, which starts later.
        // Every test file gets a new engine; they keep sharing one mailbox, as before.
        if (!mailbox)
            mailbox = std::make_unique<PreviewMailbox>();
        engine->rootContext()->setContextProperty("testMailbox", mailbox.get());
        engine->rootContext()->setContextProperty("testPhase", qEnvironmentVariable("GRAMMA_TEST_PHASE"));
    }

private:
    std::unique_ptr<PreviewMailbox> mailbox;
};

QUICK_TEST_MAIN_WITH_SETUP(grammad_frontend, IntegrationSetup)
#include "grammad_frontend_main.moc"
