#pragma once

#include <QCoreApplication>
#include <QLocale>
#include <memory>
#include <QQmlEngine>
#include <QTranslator>
#include <QtQml/qqmlregistration.h>

class MailLanguage : public QObject {
    Q_OBJECT
    QML_ELEMENT

public:
    using QObject::QObject;

    Q_INVOKABLE void select(const QString &choice)
    {
        apply(choice, qmlEngine(this));
    }

    void apply(const QString &choice, QQmlEngine *engine)
    {
        const QString tag = choice == "auto" ? QLocale::system().uiLanguages().value(0) : choice;
        const auto code = QLocale::languageToCode(QLocale(tag).language());
        const auto supported = code == "de" || code == "hi" || code == "id";
        const QString language = supported ? code : QStringLiteral("en");
        if (language != currentLanguage) {
            if (translator) {
                QCoreApplication::removeTranslator(translator.get());
                translator.reset();
            }
            if (supported) {
                auto catalogue = std::make_unique<QTranslator>();
                if (!catalogue->load(QStringLiteral(":/gramma/i18n/gramma_%1.qm").arg(language))) {
                    qWarning() << "Could not load gramma catalogue for" << language;
                    return;
                }
                translator = std::move(catalogue);
                QCoreApplication::installTranslator(translator.get());
            }
            currentLanguage = language;
        }
        if (engine) {
            engine->setUiLanguage(language);
            engine->retranslate();
        }
    }

private:
    QString currentLanguage;
    std::unique_ptr<QTranslator> translator;
};
