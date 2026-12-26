// SPDX-License-Identifier: GPL-3.0-or-later
#include <Plasma/ContainmentActions>
#include <KPluginFactory>
#include <QAction>
#include <QDBusConnection>
#include <QDBusMessage>

class StageShelfDesktop final : public Plasma::ContainmentActions
{
    Q_OBJECT
    QAction *const reveal;
public:
    StageShelfDesktop(QObject *parent, const QVariantList &args)
        : Plasma::ContainmentActions(parent, args),
          reveal(new QAction(QStringLiteral("Reveal or restore desktop"),this))
    {
        connect(reveal, &QAction::triggered, this, [] {
            auto request = QDBusMessage::createMethodCall(
                QStringLiteral("org.kde.kglobalaccel"), QStringLiteral("/component/kwin"),
                QStringLiteral("org.kde.kglobalaccel.Component"), QStringLiteral("invokeShortcut"));
            request << QStringLiteral("StageShelfDesktop");
            QDBusConnection::sessionBus().send(request);
        });
    }
    QList<QAction *> contextualActions() override { return {reveal}; }
};
K_PLUGIN_CLASS_WITH_JSON(StageShelfDesktop,"metadata.json")
#include "reveal.moc"
