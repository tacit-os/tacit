import QtQuick
import QtQuick.Layouts
import Tacit.Kit as K

// The Outbox: each message that has not gone yet, to whom and about what, and how it stands. One that failed, or may
// not have gone, can be sent again or taken back to Drafts to be changed.
ListView {
    id: outbox
    required property var controller
    readonly property var t: K.Kit.tokens
    objectName: "outboxList"
    clip: true
    spacing: t.space.s
    boundsBehavior: Flickable.StopAtBounds
    Accessible.role: Accessible.List
    Accessible.name: qsTr("Messages in the Outbox")
    model: controller.outboxRows(controller.ui.account)
    delegate: Item {
        id: entry
        required property var modelData
        readonly property var job: modelData
        readonly property bool stopped: ["failed", "uncertain"].includes(job.state)
        // Mail waiting for a connection goes by itself; it waits on no one.
        readonly property bool waiting: job.state === "failed" && job.retry_at > 0
        objectName: "outbox-" + job.id
        width: outbox.width
        implicitHeight: content.implicitHeight + 2 * outbox.t.space.m
        Accessible.role: Accessible.ListItem
        Accessible.name: qsTr("%1, %2, %3").arg(recipients.text).arg(subject.text).arg(status.text)

        ColumnLayout {
            id: content
            x: outbox.t.space.m
            y: outbox.t.space.m
            width: parent.width - 2 * x
            spacing: outbox.t.space.xs
            K.TacitText {
                id: recipients
                Layout.fillWidth: true
                weight: "strong"
                elide: Text.ElideRight
                text: entry.job.message.to.join(", ")
            }
            K.TacitText {
                id: subject
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: (entry.job.message.subject ?? "").trim() || qsTr("No subject")
            }
            K.TacitText {
                Layout.fillWidth: true
                visible: !!entry.job.message.preview
                ink: "meta"
                size: "meta"
                elide: Text.ElideRight
                text: entry.job.message.preview
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: outbox.t.space.s
                // A message waiting on the person says so in the main ink after the warning symbol.
                K.Symbol {
                    visible: entry.stopped && !entry.waiting
                    text: "warning"
                    size: outbox.t.icon.rail
                    color: outbox.t.risk
                    Accessible.ignored: true
                }
                K.TacitText {
                    id: status
                    objectName: "outboxStatus"
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    size: "meta"
                    ink: entry.stopped && !entry.waiting ? "main" : "sec"
                    text: entry.waiting ? qsTr("Waiting for a connection. It will go by itself.")
                        : entry.job.state === "failed" ? qsTr("Not sent.")
                        : entry.job.state === "uncertain" ? qsTr("It may have gone already. Check Sent before you send it again.")
                        : entry.job.state === "sending" ? qsTr("Sending…")
                        : entry.job.undo_until > Date.now() ? qsTr("Sending soon")
                        : qsTr("Waiting to send.")
                }
            }
            Row {
                visible: entry.stopped
                spacing: outbox.t.space.s
                GrammaAction {
                    objectName: "outboxSendAgain"
                    text: qsTr("Send again")
                    onActivated: outbox.controller.retryOutbox(entry.job)
                }
                GrammaAction {
                    objectName: "outboxEdit"
                    text: qsTr("Edit")
                    onActivated: outbox.controller.editOutbox(entry.job)
                }
            }
        }
    }
}
