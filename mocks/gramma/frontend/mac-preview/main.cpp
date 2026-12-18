#include "PreviewMailbox.h"
#include "MailLanguage.h"
#include <QActionGroup>
#include <QApplication>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMenuBar>
#include <QMimeDatabase>
#include <QHash>
#include <QProcess>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>

#include <memory>

void installMacWindowMaterial(QQuickWindow &window, qreal radius);
void showMacCharacterPalette();
void dragMacWindow(QQuickWindow &window);
void setMacPointingCursor(bool pointing);

class PreviewWindow : public QQuickWindow {
    Q_OBJECT

public:
    Q_INVOKABLE void dragBackground() { dragMacWindow(*this); }
    Q_INVOKABLE void setPointingCursor(bool pointing) { setMacPointingCursor(pointing); }
};

class PreviewFiles : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    QString error() const { return message; }

    Q_INVOKABLE bool copy(const QUrl &source, const QUrl &destination)
    {
        QFile input(source.toLocalFile());
        QSaveFile output(destination.toLocalFile());
        if (!input.open(QIODevice::ReadOnly))
            return fail(input.errorString());
        if (!output.open(QIODevice::WriteOnly))
            return fail(output.errorString());

        while (!input.atEnd()) {
            const auto bytes = input.read(64 * 1024);
            if (bytes.isEmpty() && input.error() != QFileDevice::NoError)
                return fail(input.errorString());
            if (output.write(bytes) != bytes.size())
                return fail(output.errorString());
        }
        return output.commit() || fail(output.errorString());
    }

signals:
    void errorChanged();

private:
    bool fail(const QString &error)
    {
        message = error;
        emit errorChanged();
        return false;
    }

    QString message;
};

static QVariantMap readJson(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(file.readAll()).toVariant().toMap();
}

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    QQuickStyle::setStyle("Basic");
    const QDir source(PREVIEW_SOURCE_DIR);
    const QDir mail(source.absoluteFilePath(".."));
    const QDir imports(PREVIEW_IMPORT_DIR);
    const auto palettePath = [&](const QString &name) {
        return name == "dusk" || name == "moss" ? imports.filePath(name + ".json")
                                                : QFileInfo(name).absoluteFilePath();
    };
    auto palette = palettePath(qEnvironmentVariable("GRAMMA_PALETTE", "dusk"));

    QQuickWindow::setDefaultAlphaBuffer(true);
    PreviewWindow window;
    window.setColor(Qt::transparent);
    window.setTitle(QStringLiteral("gràmma · Mac preview"));
    window.setMinimumSize(QSize(400, 400));
    window.resize(1320, 780);

    MailLanguage language;
    QString languageChoice = QStringLiteral("auto");
    language.apply(languageChoice, nullptr);
    PreviewFiles files;
    PreviewMailbox mailbox;
    std::unique_ptr<QQmlEngine> engine;
    std::unique_ptr<QQuickItem> scene;
    const auto resizeScene = [&] {
        if (scene)
            scene->setSize(QSizeF(window.width(), window.height()));
    };
    QObject::connect(&window, &QWindow::widthChanged, &window, resizeScene);
    QObject::connect(&window, &QWindow::heightChanged, &window, resizeScene);

    const auto loadScene = [&](bool keepState) {
        auto nextEngine = std::make_unique<QQmlEngine>();
        language.apply(languageChoice, nextEngine.get());
        nextEngine->addImportPath(imports.absolutePath());
        auto *context = nextEngine->rootContext();
        context->setContextProperty("previewFiles", &files);
        context->setContextProperty("previewMailbox", &mailbox);
        context->setContextProperty("previewWindow", &window);
        context->setContextProperty("previewPalette", readJson(palette));
        context->setContextProperty("previewScale",
            readJson(QFileInfo(palette).dir().filePath("seethrough.json")).value("scale", 1.0));

        QQmlComponent component(nextEngine.get(), QUrl::fromLocalFile(source.filePath("PreviewScene.qml")));
        std::unique_ptr<QObject> object(component.create());
        auto *next = qobject_cast<QQuickItem *>(object.get());
        if (!next) {
            qWarning().noquote() << component.errorString();
            return false;
        }

        if (scene && keepState) {
            QVariant state;
            QMetaObject::invokeMethod(scene.get(), "snapshot", Q_RETURN_ARG(QVariant, state));
            if (state.isValid())
                QMetaObject::invokeMethod(next, "restore", Q_ARG(QVariant, state));
        }
        object.release();
        scene.reset(next);
        engine = std::move(nextEngine);
        scene->setParentItem(window.contentItem());
        resizeScene();
        scene->forceActiveFocus();
        return true;
    };

    QFileSystemWatcher watcher;
    const auto refreshWatch = [&] {
        QStringList paths{source.absolutePath(), mail.absolutePath(), QFileInfo(palette).absolutePath()};
        const auto addFiles = [&](const QDir &dir) {
            for (const auto &name : dir.entryList({"*.qml", "*.js"}, QDir::Files))
                paths.append(dir.absoluteFilePath(name));
        };
        addFiles(source);
        addFiles(mail);
        for (const auto &path : {palette, QFileInfo(palette).dir().absoluteFilePath("seethrough.json")}) {
            if (QFileInfo::exists(path))
                paths.append(path);
        }
        paths.removeDuplicates();
        const auto current = watcher.files() + watcher.directories();
        for (const auto &path : current) {
            if (!paths.contains(path))
                watcher.removePath(path);
        }
        for (const auto &path : paths) {
            if (!current.contains(path))
                watcher.addPath(path);
        }
    };

    QTimer debounce;
    debounce.setInterval(150);
    debounce.setSingleShot(true);
    QObject::connect(&watcher, &QFileSystemWatcher::fileChanged, &debounce, qOverload<>(&QTimer::start));
    QObject::connect(&watcher, &QFileSystemWatcher::directoryChanged, &debounce, qOverload<>(&QTimer::start));
    QObject::connect(&debounce, &QTimer::timeout, &window, [&] {
        refreshWatch();
        if (loadScene(true))
            qInfo("Reloaded gràmma QML");
    });

    if (!loadScene(false))
        return 1;
    if (app.arguments().contains("--check"))
        return 0;
    refreshWatch();

    QMenuBar menuBar;
    auto *edit = menuBar.addMenu(QObject::tr("Edit"));
    auto *emoji = edit->addAction(QObject::tr("Emoji && Symbols"), &window, showMacCharacterPalette);
    emoji->setShortcut(QKeySequence(Qt::CTRL | Qt::META | Qt::Key_Space));
    auto *preview = menuBar.addMenu(QObject::tr("Preview"));
    const auto simulate = [&](const QString &label, const QString &action) {
        return preview->addAction(label, &window, [&, action] {
            QMetaObject::invokeMethod(scene.get(), "simulate", Q_ARG(QVariant, QVariant(action)));
        });
    };
    auto *settingsAction = simulate(QObject::tr("Settings"), "settings");

    auto *languages = preview->addMenu(QObject::tr("Language"));
    auto *languageGroup = new QActionGroup(languages);
    const auto addLanguage = [&](const QString &label, const QString &choice) {
        auto *action = languages->addAction(label);
        languageGroup->addAction(action);
        action->setCheckable(true);
        action->setChecked(choice == languageChoice);
        QObject::connect(action, &QAction::triggered, &window, [&, choice] {
            languageChoice = choice;
            language.apply(choice, engine.get());
        });
        return action;
    };
    auto *systemLanguage = addLanguage(QObject::tr("System language"), "auto");
    addLanguage(QStringLiteral("Deutsch"), "de");
    addLanguage(QStringLiteral("English"), "en");

    addLanguage(QStringLiteral("Bahasa Indonesia"), "id");
    addLanguage(QStringLiteral("हिन्दी"), "hi");

    auto *palettes = preview->addMenu(QObject::tr("Palette"));
    const auto selectPalette = [&](const QString &name) {
        palette = palettePath(name);
        refreshWatch();
        loadScene(true);
    };
    auto *dusk = palettes->addAction(QObject::tr("Dusk"), &window, [&] { selectPalette("dusk"); });
    auto *moss = palettes->addAction(QObject::tr("Moss"), &window, [&] { selectPalette("moss"); });
    auto *openColors = palettes->addAction(QObject::tr("Open colors.json…"), &window, [&] {
        const auto path = QFileDialog::getOpenFileName(nullptr, QObject::tr("Open palette"), {}, "JSON (*.json)");
        if (!path.isEmpty())
            selectPalette(path);
    });

    const auto translateMenu = [&] {
        edit->setTitle(QObject::tr("Edit"));
        emoji->setText(QObject::tr("Emoji && Symbols"));
        preview->setTitle(QObject::tr("Preview"));
        settingsAction->setText(QObject::tr("Settings"));
        languages->setTitle(QObject::tr("Language"));
        systemLanguage->setText(QObject::tr("System language"));
        palettes->setTitle(QObject::tr("Palette"));
        dusk->setText(QObject::tr("Dusk"));
        moss->setText(QObject::tr("Moss"));
        openColors->setText(QObject::tr("Open colors.json…"));
        window.setTitle(QObject::tr("gràmma · Mac preview"));
    };
    QObject::connect(languageGroup, &QActionGroup::triggered, &window, translateMenu, Qt::QueuedConnection);
    translateMenu();

    window.show();
    installMacWindowMaterial(window, scene->property("groundRadius").toReal());
    qInfo("Watching gràmma QML and JavaScript");
    return app.exec();
}

#include "main.moc"
