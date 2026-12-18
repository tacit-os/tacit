import QtQuick
import "mail-labels.js" as Labels
import QtQuick.Layouts
import Tacit.Kit as K
import "mail-store.js" as MailStore

Column {
    id: message

    required property var controller
    property Item scrollViewport
    required property var entry
    required property real textInset
    onExpandedChanged: if (quotedTextBody) quotedTextBody.userToggled = false
    required property bool expanded
    required property bool hasPrevious
    required property bool hasNext
    required property bool actionsVisible
    // The mail lies in Trash and can be brought back on its own; noted when the conversation is read from elsewhere.
    property bool restorable: false
    property bool trashNoted: false
    signal toggleRequested()
    property alias replySlot: replySlot
    property Component replyEditorComponent

    readonly property var t: K.Kit.tokens
    component TimelineMark: Item {
        id: mark
        property real lineLength: 0
        property bool showEnd: false
        property real tickWidth: message.t.space.s
        property color tickColor: message.t.inkMeta
        readonly property color lineColor: Qt.alpha(message.t.inkMain, message.t.wash.current + 0.04)
        width: 1
        height: Math.max(1, lineLength)
        Accessible.ignored: true
        Rectangle {
            width: 1
            height: mark.lineLength
            color: mark.lineColor
        }
        Rectangle {
            objectName: "timelineStartTick"
            x: Math.round(-(width - 1) / 2)
            width: mark.tickWidth
            height: 1
            color: mark.tickColor
        }
        Rectangle {
            objectName: "timelineEndTick"
            visible: mark.showEnd
            x: Math.round(-(width - 1) / 2)
            y: mark.lineLength - height
            width: mark.tickWidth
            height: 1
            color: mark.tickColor
        }
    }
    readonly property real textWidth: Math.max(0, width - textInset)
    readonly property real timelineTextGap: textInset - t.space.l
    property real followingTickOffset: -1
    readonly property real expansionProgress: messageBody.expandedHeight > 0
        ? Math.max(0, Math.min(1, messageBody.height / messageBody.expandedHeight)) : (expanded ? 1 : 0)
    readonly property real senderRowHeight: t.space.page + t.space.m * expansionProgress

    property bool animateExpansion: true
    readonly property string renderId: entry.renderId ?? entry.id
    readonly property var renderedBody: entry.presentation?.draft ?? entry
    readonly property string plainBodyInk: controller.settings.bodyInk === "smart" ? "meta" : controller.settings.bodyInk
    readonly property bool quotedHistoryExpanded: controller.quotedHistoryExpansion?.[renderId] === true
    readonly property var bodyParts: renderedBody.bodyParts ?? renderedBody.body_parts ?? null
    readonly property string preparedHTML: MailStore.quotedBodyHTML(bodyParts?.html,
        renderedBody.bodyHtml ?? renderedBody.body_html ?? "")
    readonly property string preparedText: MailStore.quotedBodyText(bodyParts?.text,
        renderedBody.body ?? "", false)
    // A plain-text mail shows its pictures where they were sent, between pieces of its own text.
    readonly property var plainSegments: htmlBody.active && !htmlBody.failed ? []
        : MailStore.textWithPictures(preparedText, renderedBody.body ?? "", renderedBody.files ?? [])
    readonly property var placedPictures: plainSegments.filter(segment => segment.picture).map(segment => segment.picture.id)
    // Pictures in the text that could not be loaded go back to the attachments, where they can still be opened or saved.
    property var failedPictures: []
    onRenderIdChanged: failedPictures = []
    readonly property bool hasQuotedHistory: (htmlBody.active && !htmlBody.failed
        ? bodyParts?.html : bodyParts?.text)?.some(part => part.kind === "quotedHistory") ?? false
    readonly property bool layoutPending: htmlBody.loading
    readonly property real tickY: senderRowHeight / 2
    readonly property string senderInk: expanded ? "main" : "meta"
    readonly property string recipientAddresses: {
        const mailbox = controller.accounts.find(account =>
            (account.id || account.name) === MailStore.accountKey(entry));
        const to = entry.to || (!entry.outgoing ? mailbox?.email : "");
        return [to, entry.cc].filter(Boolean).join(", ");
    }
    readonly property string recipientText: {
        const recipients = entry.to ? controller.names(entry.to) : qsTr("you");
        const cc = entry.cc ? controller.names(entry.cc) : "";
        return qsTr("To %1").arg(cc ? qsTr("%1, %2").arg(recipients).arg(cc) : recipients);
    }

    Item {
        id: header

        x: message.textInset
        width: message.textWidth
        height: message.t.space.page + message.expansionProgress * (Math.max(
            message.t.space.page + message.t.space.m,
            (message.t.space.page + message.t.space.m) / 2 + message.t.space.m + recipients.implicitHeight) - message.t.space.page)
        objectName: (message.entry.historical ? "history-" : "messageHeader-") + message.entry.id
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: (message.expanded ? qsTr("Collapse %1") : qsTr("Expand %1")).arg(message.entry.from)
        Accessible.onPressAction: message.toggleRequested()

        Rectangle {
            anchors.fill: parent
            radius: message.t.radius.row
            color: message.t.inkMain
            opacity: headerTap.pressed ? message.t.wash.pressed : 0
            Behavior on opacity {
                NumberAnimation { duration: K.Kit.ms(message.t.motion.hover.ms) }
            }
            Accessible.ignored: true
        }

        K.FocusRing { shown: header.activeFocus && K.Kit.focusVisible }
        Keys.onPressed: event => {
            K.Kit.focusVisible = true;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                message.toggleRequested();
                event.accepted = true;
            }
        }

        TimelineMark {
            x: message.t.space.l - header.x
            y: message.tickY
            lineLength: message.followingTickOffset < 0 ? 0
                : Math.max(0, message.height + message.followingTickOffset - message.tickY)
            tickWidth: message.hasNext ? message.t.space.s : message.t.space.l
            tickColor: message.hasNext ? message.t.inkMeta : message.t.inkMain
        }

        RowLayout {
            z: 1
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: message.senderRowHeight
            anchors.rightMargin: message.t.space.s
            spacing: message.t.space.m

            Item {
                id: senderName
                objectName: "senderName-" + message.entry.id
                readonly property alias addressTooltip: senderTooltip
                Layout.preferredWidth: message.expanded ? implicitWidth : Math.min(message.t.width.rail / 2 - message.t.space.l, message.textWidth / 3)
                Layout.maximumWidth: message.textWidth / 2
                Layout.minimumWidth: 0
                implicitWidth: senderText.implicitWidth
                implicitHeight: senderText.implicitHeight

                K.TacitText {
                    id: senderText
                    anchors.fill: parent
                    text: message.entry.from
                    weight: message.entry.primary || message.entry.unread ? "strong" : "medium"
                    ink: message.senderInk
                    elide: Text.ElideRight
                }
                HoverHandler { id: senderHover }

                K.Tooltip {
                    id: senderTooltip
                    parent: senderName
                    text: message.entry.address ?? ""
                    shown: text.length > 0 && senderHover.hovered
                }
            }

            HeaderDetails {
                objectName: "headerDetails-" + message.entry.id
                visible: message.expanded
                Layout.preferredHeight: message.senderRowHeight
                Layout.leftMargin: -message.t.space.s
                client: message.controller.mailboxClient
                entry: message.entry
            }

            K.TacitText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                objectName: "collapsedPreview-" + message.entry.id
                horizontalAlignment: Text.AlignLeft
                text: message.expanded ? "" : message.controller.highlight((message.entry.body ?? "").replace(/\s+/g, " "))
                textFormat: Text.StyledText
                ink: "quiet"
                elide: Text.ElideRight
            }

            K.TacitText {
                objectName: "deliveryStatus-" + message.entry.id
                text: {
                    switch (message.entry.status) {
                    case "queued":
                    case "sending": return qsTr("Sending…");
                    case "sent": return Number.isFinite(message.entry.timestamp)
                        ? Qt.formatTime(new Date(message.entry.timestamp), Qt.locale().timeFormat(Locale.ShortFormat))
                        : qsTr("%1 · Sent").arg(message.entry.date);
                    default: {
                        if (!Number.isFinite(message.entry.timestamp))
                            return message.entry.date ?? "";
                        const date = new Date(message.entry.timestamp);
                        const now = new Date();
                        const day = MailStore.threadDay(date, now);
                        const locale = Qt.locale(Qt.uiLanguage || "en");
                        const label = ["Today", "Yesterday"].includes(day) ? Labels.display(day)
                            : locale.toString(date, day.includes(" ") ? (date.getFullYear() === now.getFullYear() ? "dddd d MMMM" : "dddd d MMMM yyyy") : "dddd");
                        return label + " " + Qt.formatTime(date, "HH:mm");
                    }
                    }
                }
                size: "meta"
                ink: ["queued", "sending"].includes(message.entry.status) ? "main" : "meta"
            }

            K.Symbol {
                text: message.expanded ? "expand_less" : "expand_more"
                size: message.t.icon.rail
                color: message.t.inkMeta
                Accessible.ignored: true
            }
        }
        Item {
            id: recipients
            objectName: "recipients-" + message.entry.id
            readonly property alias addressTooltip: recipientTooltip
            z: 1
            visible: message.expansionProgress > 0
            y: message.tickY + message.t.space.m
            width: Math.min(recipientLabel.implicitWidth, message.textWidth - message.t.space.s)
            implicitHeight: recipientLabel.implicitHeight
            height: implicitHeight

            K.TacitText {
                id: recipientLabel
                width: parent.width
                text: message.recipientText
                size: "meta"
                ink: "quiet"
                wrapMode: Text.Wrap
            }
            HoverHandler { id: recipientHover }
            K.Tooltip {
                id: recipientTooltip
                parent: recipients
                text: message.recipientAddresses
                shown: recipientHover.hovered && text.length > 0
            }
        }

        MouseArea {
            id: headerTap
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            // AppKit can restore the arrow during pointer movement over the native preview.
            onContainsMouseChanged: {
                if (typeof previewWindow !== "undefined" && previewWindow.setPointingCursor)
                    previewWindow.setPointingCursor(containsMouse);
            }
            onPositionChanged: {
                if (containsMouse && typeof previewWindow !== "undefined" && previewWindow.setPointingCursor)
                    previewWindow.setPointingCursor(true);
            }
            onClicked: {
                K.Kit.focusVisible = false;
                header.forceActiveFocus(Qt.MouseFocusReason);
                message.toggleRequested();
            }
        }
    }

    MessageBody {
        id: messageBody
        objectName: (message.entry.historical ? "historyBody-" : "messageBody-") + message.entry.id
        preparing: message.expanded && htmlBody.active && !htmlBody.item?.displayReady && !htmlBody.failed
        expanded: message.expanded && !preparing
        animateExpansion: message.animateExpansion && !quotedTextBody.userToggled

        Column {
            id: bodyContents
            x: message.textInset
            width: message.textWidth
            spacing: message.t.space.m

            Item {
                width: parent.width
                height: message.t.space.m
            }

            InvitationCard {
                width: parent.width
                invitation: message.entry.invitation ?? null
                senderAddress: message.entry.address ?? ""
            }

            GrammaAction {
                visible: message.entry.bodyPreview === true
                text: qsTr("Could not load the full message. Try again")
                onActivated: message.controller.threadQuery.refresh()
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: imageActions.implicitWidth + 2 * message.t.space.l
                height: imageActions.implicitHeight + 2 * message.t.space.l
                radius: message.t.radius.slab
                color: Qt.alpha(message.t.inkMain, message.t.wash.hover)
                visible: message.expanded && htmlPresentation.policy === "ask_first"
                    && !!htmlBody.item?.imagePromptReady && !!htmlBody.item?.hasExternalImages
                    && (!!htmlPresentation.client || !htmlPresentation.imagesAllowed)

                Column {
                    id: imageActions
                    anchors.centerIn: parent
                    spacing: message.t.space.s

                    K.TacitText {
                        text: qsTr("External images")
                        size: "row"
                        ink: "meta"
                    }
                    Row {
                        leftPadding: message.t.space.m
                        rightPadding: message.t.space.m
                        spacing: 2 * message.t.space.m + message.t.space.s
                        GrammaAction {
                            objectName: "loadImages-" + message.entry.id
                            text: qsTr("Load images")
                            onActivated: message.controller.allowRemoteImages(message.entry.id)
                        }
                        GrammaAction {
                            text: qsTr("Always")
                            onActivated: htmlPresentation.requestPolicy("always")
                        }
                        GrammaAction {
                            text: qsTr("Never")
                            onActivated: htmlPresentation.requestPolicy("never")
                        }
                    }
                }
            }

            Item {
                id: htmlPresentation
                objectName: "htmlPresentation-" + message.entry.id

                readonly property var client: message.controller.mailboxClient
                // grammad decides permission. These values only serve the standalone demo.
                readonly property string policy: client ? "ask_first"
                    : ({"Always": "always", "Never": "never"})[message.controller.settings.pictures] || "ask_first"
                readonly property bool imagesAllowed: !client && (policy === "always"
                    || (policy === "ask_first" && message.controller.approvedRemoteImages[message.entry.id] === true))

                function requestPolicy(value) {
                    if (client) client.imagePolicy(message.entry.id, value, 0);
                }

                Connections {
                    target: htmlPresentation.client
                    function onImagePolicyLoaded(id, revision, result, ok) {
                        if (id === message.entry.id && !ok)
                            message.controller.act("notice", {text: qsTr("Could not save image preferences.")});
                    }
                }
                property real reveal: 0
                width: message.textWidth
                height: 0
                visible: state !== ""
                clip: true
                state: htmlBody.item?.displayReady && htmlBody.implicitHeight > 0 ? "ready"
                    : htmlBody.loading ? "loading" : ""

                Item {
                    id: htmlBody
                    objectName: "htmlSurface-" + message.entry.id
                    property var lease: null
                    readonly property var item: lease?.item ?? null
                    readonly property Item scrollViewport: message.scrollViewport
                    readonly property string html: message.preparedHTML
                    readonly property bool loading: !!lease && (lease.status === Loader.Loading || !!item?.loading)
                    readonly property bool failed: !!lease && (lease.status === Loader.Error
                        || (lease.status === Loader.Ready && !!item && !item.loading && !item.ready))
                    property string retainedMessageId: ""
                    readonly property bool active: html.trim() !== ""
                        && (message.expanded || retainedMessageId === message.renderId)
                    readonly property var documentData: ({html, messageId: message.renderId,
                        searchTerm: message.controller.ui.searching ? message.controller.ui.query : "",
                        background: message.controller.settings.htmlBackground ?? "none",
                        smartInk: message.controller.settings.bodyInk === "smart",
                        attachments: message.renderedBody.files ?? [], client: message.controller.mailboxClient,
                        savePicture: file => message.controller.saveAttachment([file]),
                        sources: message.renderedBody.remoteImages ?? [], allowed: htmlPresentation.imagesAllowed,
                        historyExpanded: message.quotedHistoryExpanded, quoteInset: message.timelineTextGap,
                        quoteEndGap: message.t.height.action + message.t.space.m - Math.round(quotedHistoryAction.height / 2)})
                    property var cache: message.controller.htmlCache
                    property bool initialized: false
                    implicitHeight: item?.implicitHeight ?? 0
                    width: parent.width
                    // Keep the mail's own background below the remote progress surface.
                    opacity: item?.displayReady ? 1 : 0
                    enabled: htmlPresentation.reveal === 1

                    function syncDocument() {
                        if (!initialized || !cache) return;
                        if (lease && (!active || lease.discard || lease.messageKey !== message.renderId)) {
                            cache.release(lease, htmlBody);
                            lease = null;
                        }
                        if (active) {
                            lease = cache.acquire(message.renderId, documentData, htmlBody);
                            retainedMessageId = message.renderId;
                        }
                    }
                    onDocumentDataChanged: syncDocument()
                    onActiveChanged: syncDocument()
                    onCacheChanged: syncDocument()
                    Component.onCompleted: { initialized = true; syncDocument(); }
                    Component.onDestruction: if (cache && lease) cache.release(lease, htmlBody)
                }

                Column {
                    id: htmlProgress
                    readonly property real loadValue: htmlBody.item?.progress ?? 0
                    readonly property int imageCount: htmlBody.item?.imageCount ?? -1
                    readonly property int finishedImages: htmlBody.item?.finishedImages ?? 0
                    readonly property bool countingImages: imageCount > 0 && finishedImages < imageCount
                    width: parent.width
                    z: 2
                    spacing: message.t.space.s
                    visible: htmlBody.loading && countingImages

                    K.TacitText {
                        text: qsTr("Loading images… %1 of %2 finished").arg(htmlProgress.finishedImages).arg(htmlProgress.imageCount)
                        size: "meta"
                        ink: "sec"
                        Accessible.ignored: true
                    }

                    K.Progress {
                        objectName: "htmlLoadProgress"
                        width: parent.width
                        value: htmlProgress.loadValue
                        label: qsTr("Loading images")
                    }
                }

                states: [
                    State {
                        name: "loading"
                        PropertyChanges { htmlPresentation.height: htmlProgress.visible ? htmlProgress.implicitHeight : 0 }
                    },
                    State {
                        name: "ready"
                        PropertyChanges { htmlPresentation.height: htmlBody.implicitHeight }
                        PropertyChanges { htmlPresentation.reveal: 1 }
                    }
                ]


            }

            Repeater {
                model: message.plainSegments
                delegate: Column {
                    id: segment
                    required property var modelData
                    width: message.textWidth

                    SelectableMailText {
                        objectName: visible ? "plainMailParagraph" : ""
                        width: parent.width
                        source: segment.modelData.text ?? ""
                        query: message.controller.ui.searching ? message.controller.ui.query : ""
                        bodyWeight: message.controller.settings.bodyWeight ?? message.t.weight.regular
                        ink: message.plainBodyInk
                    }
                    Loader {
                        active: !!segment.modelData.picture
                        width: parent.width
                        sourceComponent: Item {
                            id: pictureSlot
                            readonly property var picture: segment.modelData.picture
                            readonly property bool arrived: pictureView.ready
                                && pictureView.resolvedImages.includes("cid:" + picture.id)
                            readonly property bool failed: !arrived && pictureView.failedImages.includes("cid:" + picture.id)
                            onFailedChanged: message.failedPictures = failed
                                ? message.failedPictures.concat([picture.id])
                                : message.failedPictures.filter(id => id !== picture.id)
                            // The room the picture takes once it arrives, so the text below it never moves.
                            readonly property real roomWidth: picture.width > 0 ? Math.min(picture.width, width) : width
                            readonly property real roomHeight: picture.width > 0 && picture.height > 0
                                ? Math.round(roomWidth * picture.height / picture.width) : roomWidth * 3 / 4
                            width: segment.width
                            height: arrived ? pictureView.implicitHeight : failed ? failure.implicitHeight : roomHeight

                            LiteHtmlView {
                                id: pictureView
                                objectName: "plainMailPicture"
                                width: parent.width
                                opacity: pictureSlot.arrived ? 1 : 0
                                documentData: ({html: '<img src="cid:' + pictureSlot.picture.id + '">',
                                    messageId: message.renderId, client: message.controller.mailboxClient,
                                    attachments: [Object.assign({}, pictureSlot.picture, {inline: true})],
                                    savePicture: file => message.controller.saveAttachment([file])})
                            }
                            K.TacitText {
                                id: failure
                                objectName: "plainMailPictureFailure"
                                visible: pictureSlot.failed
                                width: parent.width
                                text: qsTr("Could not load %1. It is with the attachments.").arg(pictureSlot.picture.name)
                                size: "meta"
                                ink: "sec"
                                wrapMode: Text.Wrap
                            }
                            Rectangle {
                                objectName: "plainMailPicturePlaceholder"
                                visible: !pictureSlot.arrived && !pictureSlot.failed
                                width: pictureSlot.roomWidth
                                height: pictureSlot.roomHeight
                                radius: message.t.radius.slab
                                color: Qt.alpha(message.t.inkMain, message.t.wash.hover)
                                clip: true

                                Column {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 2 * message.t.space.m, 240)
                                    spacing: message.t.space.s

                                    K.TacitText {
                                        width: parent.width
                                        text: qsTr("Loading picture…")
                                        size: "meta"
                                        ink: "sec"
                                        elide: Text.ElideRight
                                        Accessible.ignored: true
                                    }
                                    K.Progress {
                                        width: parent.width
                                        going: true
                                        label: qsTr("Loading picture")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            K.IconButton {
                id: quotedHistoryAction
                objectName: "quotedHistory-" + message.entry.id
                parent: htmlBody.active && !htmlBody.failed ? htmlBody : bodyContents
                anchors.left: parent.left
                anchors.leftMargin: message.timelineTextGap - (width - size) / 2
                anchors.top: htmlBody.active && !htmlBody.failed ? parent.top : undefined
                anchors.topMargin: htmlBody.item?.quotedHistoryToggleY ?? 0
                z: 1
                visible: message.hasQuotedHistory
                label: message.quotedHistoryExpanded ? qsTr("Hide expanded content") : qsTr("Show clipped content")
                tip: label
                onActivated: { quotedTextBody.userToggled = true; message.controller.setQuotedHistoryExpanded(message.renderId, !message.quotedHistoryExpanded); }

                K.Symbol {
                    objectName: "quotedHistoryChevron-" + message.entry.id
                    anchors.centerIn: parent
                    size: quotedHistoryAction.size
                    text: message.quotedHistoryExpanded ? "expand_less" : "expand_more"
                    color: message.t.past
                }
            }

            TimelineMark {
                objectName: "quotedHistoryTimeline-" + message.entry.id
                parent: header
                readonly property bool inHtml: quotedHistoryAction.parent === htmlBody
                visible: message.expanded && quotedHistoryAction.visible && (!inHtml || !!htmlBody.item?.displayReady)
                z: 1
                tickColor: message.t.past
                x: 0
                y: messageBody.y + (inHtml ? htmlPresentation.y : 0) + quotedHistoryAction.y
                    + Math.round(quotedHistoryAction.height / 2)
                lineLength: message.quotedHistoryExpanded ? Math.max(0, (inHtml
                    ? htmlPresentation.y + htmlPresentation.height
                    : quotedTextBody.y + quotedTextBody.height) + messageBody.y - y) : 0
                showEnd: message.quotedHistoryExpanded && lineLength > 0
            }

            MessageBody {
                id: quotedTextBody
                property bool userToggled: false
                Connections {
                    target: message
                    function onRenderIdChanged() { quotedTextBody.userToggled = false; }
                }
                animateExpansion: userToggled
                objectName: "quotedHistoryBlock-" + message.entry.id
                width: parent.width
                expanded: message.quotedHistoryExpanded && quotedTextBody.expandedHeight > 0
                visible: message.quotedHistoryExpanded || height > 0

                Item {
                    width: parent.width
                    // As much room under the quote, to the end of its line, as above it from the start of its line.
                    height: plainQuoteContent.height + (plainQuoteContent.source === "" ? 0
                        : Math.max(0, quotedTextBody.y - quotedHistoryAction.y - Math.round(quotedHistoryAction.height / 2)))

                    SelectableMailText {
                        id: plainQuoteContent
                        objectName: visible ? "plainMailParagraph" : ""
                        x: message.timelineTextGap
                        width: parent.width - x
                        source: (!htmlBody.active || htmlBody.failed)
                            && (message.quotedHistoryExpanded || quotedTextBody.height > 0)
                            ? (message.bodyParts?.text ?? []).filter(part => part.kind === "quotedHistory")
                                .map(part => part.content).join("") : ""
                        query: message.controller.ui.searching ? message.controller.ui.query : ""
                        bodyWeight: message.controller.settings.bodyWeight ?? message.t.weight.regular
                        ink: message.plainBodyInk
                    }
                }
            }

            AttachmentStrip {
                width: parent.width
                files: Array.from(message.entry.files ?? []).filter(file => !file.inline
                    && (!message.placedPictures.includes(file.id) || message.failedPictures.includes(file.id)))
                onPreviewRequested: file => message.controller.act("preview", {file: file})
                onSaveRequested: files => message.controller.saveAttachment(files)
                visible: files.length > 0
            }

            K.TacitText {
                visible: !!message.entry.agent
                text: message.entry.edited ? qsTr("↳ Drafted by your agent, edited by you") : qsTr("↳ Drafted by your agent")
                size: "meta"
                color: message.controller.agentInk
            }

            RowLayout {
                visible: message.expanded && (message.actionsVisible || message.restorable)
                opacity: htmlPresentation.visible ? htmlPresentation.reveal : 1
                enabled: opacity === 1
                Accessible.ignored: opacity === 0
                anchors.left: parent.left
                spacing: message.t.space.xl

                K.TacitText {
                    visible: message.restorable && message.trashNoted
                    text: qsTr("In Trash")
                    size: "meta"
                    ink: "meta"
                }

                GrammaAction {
                    objectName: "restore-" + message.entry.id
                    visible: message.restorable
                    text: qsTr("Restore")
                    onActivated: message.controller.act("restoreTrashMessage", {id: message.entry.id})
                }

                GrammaAction {
                    id: replyAction
                    visible: message.actionsVisible
                    objectName: message.entry.primary ? "reply" : "reply-" + message.entry.id
                    text: qsTr("Reply")
                    onActivated: message.controller.reply("Reply", false, message.entry.id)
                }

                GrammaAction {
                    id: replyAllAction
                    visible: message.actionsVisible && message.controller.canReplyAll
                    objectName: message.entry.primary ? "replyAll" : "replyAll-" + message.entry.id
                    text: qsTr("Reply all")
                    onActivated: message.controller.reply("Reply all", false, message.entry.id)
                }

                GrammaAction {
                    id: forwardAction
                    visible: message.actionsVisible
                    objectName: message.entry.primary ? "forward" : "forward-" + message.entry.id
                    text: qsTr("Forward")
                    onActivated: message.controller.reply("Forward", false, message.entry.id)
                }
            }

            Item { width: 1; height: message.t.space.s }
        }
    }

    Loader {
        id: replySlot
        x: message.textInset
        width: message.textWidth
        visible: status === Loader.Ready
        sourceComponent: message.replyEditorComponent
    }

    Rectangle {
        objectName: message.entry.historical ? "historyDivider-" + message.entry.id : ""
        visible: message.hasNext
        x: message.textInset
        width: message.textWidth
        height: 1
        color: Qt.alpha(message.t.inkMain, message.t.wash.hover + 0.02)
        Accessible.ignored: true
    }
}
