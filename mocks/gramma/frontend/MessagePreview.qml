import QtQuick
import "mail-labels.js" as Labels
import QtQuick.Layouts
import Tacit.Kit as K

K.ListRow {
    id: preview
    required property var modelData
    required property var controller
    readonly property bool noSubject: !(modelData.subject ?? "").trim()
    readonly property string displaySubject: noSubject ? qsTr("No subject") : modelData.subject
    readonly property var t: K.Kit.tokens
    function dateLabel(timestamp, now = new Date(), locale = Qt.locale(Qt.uiLanguage || Qt.locale().name)) {
        if (timestamp === undefined || timestamp === null) return preview.modelData.draft ? Labels.display(preview.modelData.time) : preview.modelData.time;
        const date = new Date(timestamp);
        if (isNaN(date.getTime())) return preview.modelData.draft ? Labels.display(preview.modelData.time) : preview.modelData.time;
        if (date.getFullYear() === now.getFullYear()
                && date.getMonth() === now.getMonth() && date.getDate() === now.getDate())
            return Qt.formatTime(date, locale.timeFormat(Locale.ShortFormat));
        if (date.getFullYear() === now.getFullYear())
            return locale.toString(date, qsTranslate("MailTimes", "d MMM"));
        return Qt.formatDate(date, locale.dateFormat(Locale.ShortFormat).replace(/y+/g, "yy"));
    }
    signal messageRequested(string messageId)
    signal contextRequestedForMessage(string messageId, point position)
    signal rowClicked(int modifiers)
    readonly property bool chosen: modelData.id === preview.controller.ui.selected || modelData.id === preview.controller.ui.draftId && preview.controller.ui.view !== "read"
    readonly property bool hasAgent: !!preview.controller.agentDraft(modelData.id)
    implicitHeight: previewContent.implicitHeight + preview.t.space.m * 2
    height: implicitHeight
    name: ""
    glyph: ""
    facts: []
    selected: chosen
    focusable: false
    Accessible.selected: chosen
    Accessible.name: qsTr("%1, %2, %3").arg(modelData.draft ? Labels.display(modelData.from) : modelData.from).arg(displaySubject).arg(modelData.unread ? qsTr("unread") : qsTr("read"))
    onClicked: modifiers => {
        const messageId = preview.modelData.id;
        preview.rowClicked(modifiers);
        preview.messageRequested(messageId);
    }
    onActivated: preview.messageRequested(preview.modelData.id)
    onContextRequested: position => preview.contextRequestedForMessage(preview.modelData.id, position)
    Rectangle {
        visible: preview.chosen
        x: preview.t.space.xs / 2
        y: preview.t.space.m + preview.t.space.xs / 2
        width: preview.t.state.focusRing
        height: preview.height - 2 * y
        // Place, in the accent, as the chosen tab's line above it.
        color: preview.t.accent
        Accessible.ignored: true
    }

    ColumnLayout {
        id: previewContent
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: preview.t.space.l + preview.t.space.xs
        anchors.rightMargin: preview.t.space.l + preview.t.space.xs
        anchors.topMargin: preview.t.space.m
        spacing: preview.t.space.xs
        RowLayout {
            Layout.fillWidth: true
            spacing: preview.t.space.s
            K.TacitText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: preview.controller.highlight(preview.modelData.draft ? Labels.display(preview.modelData.from) : preview.modelData.from)
                textFormat: Text.StyledText
                weight: preview.modelData.unread ? "strong" : "medium"
                ink: preview.modelData.unread ? "main" : "sec"
                elide: Text.ElideRight
            }
            K.Symbol {
                objectName: "messageImportant"
                visible: preview.modelData.important === true
                text: "priority_high"
                size: preview.t.icon.rail
                Layout.preferredHeight: preview.t.icon.rail
                color: preview.t.inkMeta
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Important")
                HoverHandler { id: importantHover }
                K.Tooltip { text: qsTr("Important"); shown: importantHover.hovered }
            }
            K.Symbol {
                objectName: "messageStarred"
                visible: preview.modelData.starred === true
                // A state, not a button: the filled star in the date's ink.
                text: "star"
                filled: true
                size: preview.t.icon.rail
                Layout.preferredHeight: preview.t.icon.rail
                color: preview.t.quiet
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Starred")
                HoverHandler { id: starredHover }
                K.Tooltip { text: qsTr("Starred"); shown: starredHover.hovered }
            }
            K.TacitText {
                objectName: "messageListMetadata"
                text: [
                    preview.controller.signedInAccountCount > 1 ? preview.modelData.account : "",
                    preview.dateLabel(preview.modelData.timestamp)
                ].filter(Boolean).join("  ·  ")
                size: "meta"
                ink: "quiet"
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: preview.t.space.s
            K.TacitText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                objectName: "messageListSubject"
                text: preview.controller.highlight(preview.displaySubject)
                textFormat: Text.StyledText
                ink: preview.noSubject ? "quiet" : preview.modelData.unread ? "main" : "sec"
                elide: Text.ElideRight
            }
            K.TacitText {
                readonly property int messageCount: preview.modelData.folderMessageCount
                    ?? ((preview.modelData.history?.length ?? 0) + (preview.modelData.replies?.length ?? 0) + 1)
                visible: messageCount > 1
                text: qsTr("%1 messages").arg(messageCount)
                size: "meta"
                ink: "quiet"
            }
            // Attachments as their kind and how many: the clip and the number.
            RowLayout {
                objectName: "messageAttachments"
                visible: preview.modelData.files.length > 0
                spacing: preview.t.space.xs / 2
                Accessible.role: Accessible.StaticText
                Accessible.name: preview.modelData.files.length === 1 ? qsTr("1 attachment") : qsTr("%1 attachments").arg(preview.modelData.files.length)
                K.Symbol {
                    text: "attach_file"
                    size: preview.t.icon.rail
                    // As high as it is drawn, so a row with symbols is as high as one without.
                    Layout.preferredHeight: preview.t.icon.rail
                    color: preview.t.quiet
                }
                K.TacitText {
                    text: Number(preview.modelData.files.length).toLocaleString(Qt.locale(Qt.uiLanguage || Qt.locale().name), "f", 0)
                    size: "meta"
                    ink: "quiet"
                }
            }
        }
        RowLayout {
            visible: preview.hasAgent
            Layout.fillWidth: true
            spacing: preview.t.space.s
            // The agent's tick, as the thread's in the reader: its lines as thick as the words' strokes.
            Item {
                readonly property real stroke: Math.max(1, Math.round(agentWords.font.pixelSize / 8 * 2) / 2)
                implicitWidth: preview.t.space.s
                implicitHeight: agentWords.font.pixelSize
                Layout.alignment: Qt.AlignVCenter
                Rectangle {
                    width: parent.stroke
                    height: parent.height
                    color: preview.controller.agentInk
                }
                Rectangle {
                    y: (parent.height - height) / 2
                    width: parent.width
                    height: parent.stroke
                    color: preview.controller.agentInk
                }
            }
            K.TacitText {
                id: agentWords
                objectName: "messageAgentLine"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: qsTr("Reply drafted: answers both of Mara's questions")
                size: "meta"
                color: preview.controller.agentInk
                elide: Text.ElideRight
            }
        }
    }
}
