import QtQuick
import QtQuick.Layouts
import Tacit.Kit as K
import "mail-labels.js" as Labels
import "mail-store.js" as MailStore

Item {
    id:reader
    required property var controller
    readonly property var t:K.Kit.tokens
    readonly property var message:controller.selected
    readonly property bool inTrash: message?.folder === "Trash"
    readonly property bool inSpam: message?.folder === "Spam"
    readonly property bool restrictedFolder: inTrash || inSpam
    // The mail of this conversation that lies in Trash. Each can be restored on its own when there is more than one,
    // or when the conversation is read from another folder.
    readonly property int trashedCount: entries.filter(entry => entry.folder === "Trash").length
    readonly property bool composing:controller.ui.view==="compose"
    readonly property bool showConversationHeader: !!message && !composing && !controller.ui.attachment
    readonly property bool editing:controller.ui.view==="draft"||composing
    property bool compact:false
    signal backRequested()
    readonly property real pageMargin:width>t.width.list?t.space.page:t.space.l
    readonly property real columnWidth: Math.max(0, Math.floor(Math.min(
        width - 2 * Math.max(pageMargin, textInset / 2 + focusRoom),
        contentStart + 80 * bodyMetrics.averageCharacterWidth)))
    readonly property real focusRoom:t.state.focusGap+t.state.focusRing
    readonly property real textInset:width<t.width.panel+t.space.page*2?t.space.xl:t.space.page
    readonly property real textWidth:columnWidth-textInset
    readonly property bool timelineVisible: !!message && !composing && !controller.ui.attachment
    readonly property real contentStart: timelineVisible
        ? Math.round(t.space.l - (t.space.l - 1) / 2) : textInset
    readonly property real columnX: (width - columnWidth - contentStart) / 2
    readonly property real textX:columnX+textInset

    K.TacitText {
        id: bodyTypography
        visible: false
        size: "body"
    }
    FontMetrics {
        id: bodyMetrics
        font: bodyTypography.font
    }
    // The newest mail in the conversation from a list that can be left, unless it was left already.
    readonly property var listMail: {
        const mail = [message].concat(message?.history ?? []).filter(entry => entry?.unsubscribe && !entry.outgoing)
            .sort((a, b) => (b.timestamp ?? 0) - (a.timestamp ?? 0))[0];
        return mail && !mail.unsubscribed && !controller.leftLists?.[controller.listKey(mail)] ? mail : null;
    }
    readonly property var entries: {
        if (!message)
            return [];
        const optimistic = Object.entries(controller.optimisticReplies ?? {}).filter(([, reply]) =>
            reply.draft.backendAccount === message.backendAccount && reply.conversation === message.backendConversation);
        const pendingById = new Map(optimistic.map(([id, reply]) =>
            [controller.savedDraftIds[id] || reply.draft.backendId, Object.assign({id}, reply)]));
        const confirmed = controller.confirmedReplyPresentations ?? {};
        const history = [];
        for (const entry of message.history ?? []) {
            const pending = pendingById.get(entry.id);
            const sent = entry.folder === "Sent" || entry.sentCopy;
            if (pending && !sent)
                continue;
            const presentation = sent ? pending ?? confirmed[entry.id] : null;
            history.push(presentation ? Object.assign({}, entry, {
                presentation, renderId: presentation.id, sortTimestamp: presentation.startedAt,
                timestamp: presentation.sentAt || entry.timestamp, status: "sent", from: qsTr("You"), outgoing: true,
                to: presentation.draft.to, cc: presentation.draft.cc,
                agent: presentation.draft.agent, edited: presentation.draft.edited
            }) : Object.assign({historical: true}, entry));
        }
        if (!message.outgoing) {
            history.push(Object.assign({}, message, {
                primary: true,
                date: [message.day, message.time].filter(Boolean).join(" ")
            }));
        }
        history.push(...(message.replies ?? []).map(entry => Object.assign({outgoing: true, from: qsTr("You")}, entry)));
        for (const [id, reply] of optimistic) {
            const savedId = controller.savedDraftIds[id] || reply.draft.backendId;
            if (history.some(entry => entry.id === savedId))
                continue;
            history.push(Object.assign({}, reply.draft, {
                id, sortTimestamp: reply.startedAt, timestamp: reply.sentAt ?? reply.startedAt, from: qsTr("You"), outgoing: true,
                status: reply.sentAt ? "sent" : "sending", optimistic: true
            }));
        }
        if (message.backendAccount)
            history.sort((left, right) => (left.sortTimestamp ?? left.timestamp) - (right.sortTimestamp ?? right.timestamp));
        return history;
    }
    readonly property int replySourceIndex: !editing || composing || controller.draft?.agent ? -1
        : entries.findIndex(entry => entry.id === controller.draft?.sourceId && entry.historical)
    readonly property Item inlineReplySlot: replySourceIndex >= 0 && threadRows.revision > 0
        ? (threadRows.itemAt(replySourceIndex)?.replySlot ?? null) : null
    readonly property Item editor: inlineReplySlot?.item ?? footerEditor.item
    readonly property string replySourceName: entries.find(entry => entry.id === controller.draft?.sourceId)?.from
        ?? message?.from ?? ""
    property string shownMessage:message?.id ?? ""
    readonly property string threadKey: {
        if (composing) return "";
        const row = controller.selectedRow ?? message;
        return row ? (row.backendAccount ?? row.account ?? "") + "\u0000"
            + (row.backendConversation || row.id) : "";
    }
    property bool initialized: false
    property string activeThreadKey: ""
    property real lastReadingY: 0
    property bool restoringPosition: false
    property real restoredPosition: 0
    property bool applyingOpeningPosition: false
    onThreadKeyChanged: if (initialized) openSelectedMessage()

    function beginUserScroll() {
        followOpeningPosition = false;
        editorRevealPending = false;
        restoringPosition = false;
        rememberScrollPosition();
    }

    function rememberScrollPosition() {
        if (!activeThreadKey || activeThreadKey !== threadKey || controller.ui.attachment
                || editorRevealPending || applyingOpeningPosition) return;
        lastReadingY = paper.contentY;
        controller.threadScrollPositions.set(activeThreadKey, lastReadingY);
    }

    readonly property var expandedMessages: controller.messageExpansion
    function initializeExpansion() {
        const next = Object.assign({}, expandedMessages);
        let changed = false;
        entries.forEach((entry, index) => {
            const id = entry.renderId ?? entry.id;
            if (next[id] !== undefined)
                return;
            next[id] = entry.backendAccount ? index === entries.length - 1
                : entry.historical ? !!entry.expanded : true;
            changed = true;
        });
        if (changed)
            controller.messageExpansion = next;
    }
    property string animatingMessageId: ""
    function toggleMessage(id) {
        animatingMessageId = id;
        followOpeningPosition = false;
        controller.messageExpansion = Object.assign({}, expandedMessages, {[id]: !expandedMessages[id]});
    }
    property bool attachmentDialogOpen: false
    signal attachRequested()
    onShownMessageChanged: Qt.callLater(openSelectedMessage)

    function openSelectedMessage() {
        if (!initialized || activeThreadKey === threadKey) return;
        if (activeThreadKey) controller.threadScrollPositions.set(activeThreadKey, lastReadingY);
        animatingMessageId = "";
        activeThreadKey = threadKey;
        restoringPosition = !!threadKey && controller.threadScrollPositions.has(threadKey);
        restoredPosition = restoringPosition ? controller.threadScrollPositions.get(threadKey) : 0;
        lastReadingY = restoredPosition;
        returnToReading.stop();
        paper.cancelFlick();
        editorRevealPending = true;
        paper.contentY = 0;
        focusEditor();
    }
    property real readingPosition: 0
    property bool editorRevealPending: false
    property bool followOpeningPosition: false
    function openingDraftPosition() {
        return editor.mapToItem(paper.contentItem, 0, 0).y - t.space.l;
    }
    function openingMessagePosition() {
        if (entries.length <= 1) return 0;
        const row = threadRows.itemAt(entries.length - 1);
        return row ? row.mapToItem(paper.contentItem, 0, 0).y - t.space.l : 0;
    }

    function maintainOpeningPosition() {
        if (!followOpeningPosition || editorRevealPending) return;
        const limit = Math.max(0, paper.contentHeight - paper.height);
        const target = restoringPosition ? restoredPosition
            : editing && editor ? openingDraftPosition() : openingMessagePosition();
        applyingOpeningPosition = true;
        paper.contentY = Math.max(0, Math.min(limit, target));
        applyingOpeningPosition = false;
        lastReadingY = restoringPosition ? restoredPosition : paper.contentY;
        if (activeThreadKey && !restoringPosition)
            controller.threadScrollPositions.set(activeThreadKey, lastReadingY);
    }
    readonly property bool preparingReply: editing && !composing && editorRevealPending
    readonly property bool threadLayoutPending: {
        if (composing)
            return false;
        if (controller.threadQuery?.loading)
            return true;
        const revision = threadRows.revision;
        for (let index = 0; index < threadRows.count; ++index) {
            if (threadRows.itemAt(index)?.layoutPending)
                return true;
        }
        return false;
    }
    onThreadLayoutPendingChanged: {
        if (!threadLayoutPending) Qt.callLater(editorRevealPending ? revealEditor : maintainOpeningPosition);
    }
    onEditorChanged: if (editorRevealPending) Qt.callLater(revealEditor)
    onEntriesChanged: {
        initializeExpansion();
        Qt.callLater(maintainOpeningPosition);
    }

    onEditingChanged: {
        if (editing) {
            readingPosition = paper.contentY;
            if (activeThreadKey === threadKey) focusEditor();
        } else {
            editorRevealPending = false;
            followOpeningPosition = false;
            returnToReading.stop();
        }
    }

    function discardDraft() {
        if (returnToReading.running)
            return;
        if (composing || !K.Kit.ms(K.Kit.motion("arrive").ms)) {
            controller.act("discard");
            return;
        }
        returnToReading.from = paper.contentY;
        returnToReading.to = Math.min(paper.contentY, readingPosition);
        returnToReading.start();
    }

    NumberAnimation {
        id: returnToReading
        target: paper
        property: "contentY"
        duration: K.Kit.ms(K.Kit.motion("arrive").ms)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: K.Kit.motion("arrive").curve
        onFinished: reader.controller.act("discard")
    }
    Component.onCompleted: {
        initialized = true;
        openSelectedMessage();
    }
    Component.onDestruction: {
        if (activeThreadKey && controller?.threadScrollPositions)
            controller.threadScrollPositions.set(activeThreadKey, lastReadingY);
    }

    property string revealedReplyId: ""
    property string sendOriginId: ""
    property real sendOriginY: 0
    property string restoreDraftId: ""
    property real restoreOriginY: 0
    function revealPendingReply() {
        Qt.callLater(function () {
            if (reader.editing || reader.controller.ui.attachment)
                return;
            let index = reader.entries.length - 1;
            while (index >= 0 && !["queued", "sending"].includes(reader.entries[index].status))
                --index;
            const entry = reader.entries[index];
            if (!entry || entry.id === reader.revealedReplyId)
                return;
            const row = threadRows.itemAt(index);
            if (!row)
                return;
            reader.revealedReplyId = entry.id;
            messageBlocks.forceLayout();
            thread.forceLayout();
            const top = row.mapToItem(thread, 0, 0).y + thread.y;
            if (top >= paper.contentY && top < paper.contentY + paper.height)
                return;
            const limit = Math.max(0, paper.contentHeight - paper.height);
            paper.contentY = Math.min(limit, Math.max(0, top - reader.t.space.m));
        });
    }
    function focusEditor(forceDraft = false) {
        if (forceDraft) restoringPosition = false;
        followOpeningPosition = !composing;
        editorRevealPending = true;
        Qt.callLater(revealEditor);
    }

    function revealEditor() {
        if (!editorRevealPending || (editing && !editor?.visible))
            return;
        editorRevealPending = false;
        if (!editing && entries.length <= 1) {
            maintainOpeningPosition();
            return;
        }
        paper.cancelFlick();
        messageBlocks.forceLayout();
        thread.forceLayout();
        if (editing)
            editor.focusBody();
        if (composing) paper.contentY = 0;
        else maintainOpeningPosition();
    }
    Connections {
        target: reader.controller
        function onEditorRequested() { reader.focusEditor(true); }
        function onSendStatusChanged() { reader.revealPendingReply(); }
        function onReplySubmitting(draftId) {
            reader.sendOriginId = reader.editor ? draftId : "";
            reader.sendOriginY = reader.editor?.mapToItem(messageBlocks, 0, 0).y ?? 0;
        }
        function onReplyRestoring(draftId) {
            const index = reader.entries.findIndex(entry => entry.id === draftId);
            const row = index < 0 ? null : threadRows.itemAt(index);
            reader.restoreDraftId = row ? draftId : "";
            reader.restoreOriginY = row?.mapToItem(messageBlocks, 0, 0).y ?? 0;
        }
    }
    component Rule:Rectangle {height:1;color:Qt.alpha(reader.t.inkMain,reader.t.wash.hover+0.02)}

    ColumnLayout {
        id:readingLayout
        x: reader.columnX - reader.focusRoom
        y: reader.t.space.m
        width:reader.columnWidth+reader.focusRoom*2;height:Math.max(0,reader.height-y)
        spacing: reader.showConversationHeader ? 0 : (reader.composing ? reader.t.space.xs : reader.t.space.l)
        RowLayout {
            id: messageToolbar
            objectName: "messageToolbar"
            visible: (reader.compact && !reader.showConversationHeader) || (reader.editing && !reader.showConversationHeader) || !!reader.controller.ui.attachment
            Layout.fillWidth: true
            Layout.leftMargin: reader.textInset + reader.focusRoom
            Layout.rightMargin: reader.focusRoom
            spacing: reader.t.space.xxl
            GrammaAction {objectName:visible ? "backToInbox" : "";visible:reader.compact;text:qsTr("Inbox");onActivated:reader.backRequested()}
            GrammaAction {objectName:visible ? "keepDraft" : "";visible:reader.editing && !reader.showConversationHeader;text:qsTr("Close, keep the draft");onActivated:reader.controller.act("keepDraft")}
            GrammaAction {visible:!!reader.controller.ui.attachment;text:qsTr("Back to message");onActivated:reader.controller.act("closePreview")}
        }
        Rule {
            visible: reader.composing
            Layout.fillWidth: true
            Layout.leftMargin: reader.textInset + reader.focusRoom
            Layout.rightMargin: reader.focusRoom
        }
        ColumnLayout {
            visible: reader.showConversationHeader
            Layout.fillWidth: true
            Layout.topMargin: messageToolbar.visible ? reader.t.space.l : 0
            spacing: reader.t.space.xs
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: reader.textInset + reader.focusRoom
                Layout.rightMargin: reader.focusRoom + reader.t.space.m
                spacing: reader.t.space.xl
                K.IconButton {
                    objectName: visible ? "backToInbox" : ""
                    visible: reader.compact && reader.showConversationHeader
                    symbol: "chevron_left"
                    label: qsTr("Back to Inbox")
                    tip: label
                    onActivated: reader.backRequested()
                }
                Item { Layout.fillWidth: true }
                GrammaAction {
                    objectName: "unsubscribe"
                    visible: !reader.restrictedFolder && !!reader.listMail && !reader.controller.ui.attachment
                    text: qsTr("Unsubscribe")
                    onActivated: reader.controller.unsubscribe(reader.listMail, reader.listMail.from)
                }
                GrammaAction {id:archiveAction;objectName:"archive";visible:!reader.restrictedFolder && !!reader.message&&!reader.controller.ui.attachment;text:qsTr("Archive");onActivated:reader.controller.act("move",{folder:"Archive"})}
                GrammaAction {objectName:"messageMore";visible:!reader.restrictedFolder && !!reader.message&&!reader.controller.ui.attachment;text:qsTr("More");onActivated:more.openAt(this,reach-more.implicitWidth,height)}
                GrammaAction {
                    objectName: "restoreTrash"
                    visible: reader.inTrash
                    text: reader.controller.wholeThreadTrashed ? qsTr("Restore thread") : qsTr("Restore deleted mail")
                    onActivated: reader.controller.act("restoreTrash")
                }
                GrammaAction {
                    visible: reader.inSpam
                    text: qsTr("Mark as no spam")
                    onActivated: reader.controller.act("move", {folder: "Inbox"})
                }
                GrammaAction {
                    visible: reader.restrictedFolder
                    enabled: targets.length > 0 && !reader.controller.threadQuery?.loading
                    readonly property var targets: reader.entries.filter(entry => entry.folder === reader.message?.folder).map(entry => entry.id)
                    text: qsTr("Remove from Tacit")
                    confirm: qsTr("Remove %n message(s) from Tacit? Mail at your provider won’t change.", "", targets.length)
                    risk: true
                    onActivated: reader.controller.act("deleteFolderThread", {ids: targets})
                }
            }
            Rule {
                Layout.fillWidth: true
                Layout.leftMargin: reader.textInset + reader.focusRoom
                Layout.rightMargin: reader.focusRoom
            }
        }
    Item {
        Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumHeight:0
        Layout.topMargin: reader.composing ? reader.t.space.l - reader.t.space.xs : 0
    Flickable {
        id:paper;objectName:"readingScroll"
        interactive: false
        anchors.fill:parent
        contentWidth: width
        contentHeight: {
            const naturalHeight = thread.y + thread.height + reader.t.space.l;
            if (!reader.editing) {
                const latest = reader.entries[reader.entries.length - 1];
                const row = latest && (latest.optimistic || latest.presentation || ["queued", "sending"].includes(latest.status))
                    ? threadRows.itemAt(reader.entries.length - 1) : null;
                return row ? Math.max(naturalHeight, row.mapToItem(thread, 0, 0).y + thread.y + height)
                    : naturalHeight;
            }
            if (reader.composing || !footerEditor.visible)
                return naturalHeight;
            if (reader.controller.draft?.agent)
                return Math.max(naturalHeight, thread.y + footerEditor.y + height);
            const headingEnd = thread.y + conversationHeading.height;
            if (!reader.compact && naturalHeight - height > thread.y && naturalHeight - height < headingEnd)
                return headingEnd + height;
            return naturalHeight;
        }
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        onMovementStarted: reader.beginUserScroll()
        onContentYChanged: {
            if (!reader.followOpeningPosition) reader.rememberScrollPosition();
        }
        onContentHeightChanged: Qt.callLater(reader.maintainOpeningPosition)
        onHeightChanged: Qt.callLater(reader.maintainOpeningPosition)
        Column {
            id:thread
            onHeightChanged: Qt.callLater(reader.maintainOpeningPosition)
            x: reader.focusRoom
            y: reader.showConversationHeader ? reader.t.space.l : reader.t.space.xs
            width: reader.columnWidth
            spacing: 0
            Column {
                id: conversationHeading
                x: reader.textInset
                width: reader.textWidth
                spacing: reader.t.space.l
                ColumnLayout {
                    width: parent.width
                    spacing: reader.t.space.xs
                    Headline {
                        objectName: "messageSubject"
                        // A mail sent without a subject says so, quieter than a subject would.
                        readonly property bool noSubject: !reader.controller.ui.attachment && !reader.composing
                            && !!reader.message && !(reader.message.subject ?? "").trim()
                        Layout.fillWidth: true
                        text:reader.controller.ui.attachment?reader.controller.ui.attachment.name:reader.composing?qsTr("New message"):noSubject?qsTr("No subject"):reader.message?.subject ?? qsTr("Choose a message")
                        ink: noSubject ? "quiet" : "main"
                    }
                    K.TacitText {
                        visible: reader.showConversationHeader
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        objectName: "conversationSummary"
                        readonly property int count: (reader.message?.history?.length ?? 0) + (reader.message?.outgoing ? 0 : 1) + (reader.message?.replies?.length ?? 0)
                        text: (count === 1 ? qsTr("1 message") : qsTr("%1 messages").arg(count)) + "  ·  " + (reader.message?.account ?? "")
                        size: "meta"
                        ink: "quiet"
                    }

                }
                Rule {
                    visible: reader.showConversationHeader
                    width: parent.width
                }
            }
            Loader {
                x: reader.textInset
                width: reader.textWidth
                active: !!reader.controller.ui.attachment
                visible: active
                sourceComponent: AttachmentPreview {
                    controller: reader.controller
                }
            }
            Item {
                visible:!!reader.message&&!reader.composing&&!reader.controller.ui.attachment
                width:parent.width;height:messageBlocks.height
                Column {
                    id: messageBlocks
                    width: parent.width
                    spacing: 0

                    Repeater {
                        id: threadRows
                        property int revision: 0
                        onItemAdded: revision++
                        onItemRemoved: revision++
                        model: reader.entries.length
                        delegate: ThreadMessage {
                            required property int index
                            readonly property var modelData: reader.entries[index]

                            width: messageBlocks.width
                            controller: reader.controller
                            scrollViewport: paper
                            entry: modelData
                            opacity: modelData.optimistic ? sendArrivalState.value : 1
                            transform: Translate {
                                y: modelData.optimistic && modelData.id === reader.sendOriginId
                                    ? (reader.sendOriginY - sendArrivalState.destinationY) * (1 - sendArrivalState.value) : 0
                            }
                            onYChanged: if (!sendArrival.running) sendArrivalState.destinationY = y
                            Component.onCompleted: {
                                sendArrivalState.destinationY = y;
                                if (modelData.optimistic)
                                    Qt.callLater(() => {
                                        sendArrivalState.destinationY = y;
                                        sendArrival.start();
                                    });
                            }
                            NumberAnimation {
                                id: sendArrival
                                target: sendArrivalState
                                property: "value"
                                from: 0
                                to: 1
                                duration: K.Kit.ms(K.Kit.motion("arriveSmall").ms)
                                easing.bezierCurve: K.Kit.motion("arriveSmall").curve
                                easing.type: Easing.BezierSpline
                            }
                            QtObject {
                                id: sendArrivalState
                                property real value: 1
                                property real destinationY: 0
                            }
                            textInset: reader.textInset
                            expanded: !!reader.expandedMessages[modelData.renderId ?? modelData.id]
                            animateExpansion: reader.animatingMessageId === (modelData.renderId ?? modelData.id)
                                && !reader.preparingReply && !reader.followOpeningPosition
                            hasPrevious: index > 0
                            hasNext: index + 1 < reader.entries.length
                            followingTickOffset: {
                                if (hasNext) {
                                    const next = threadRows.revision > 0 ? threadRows.itemAt(index + 1) : null;
                                    return next?.tickY ?? -1;
                                }
                                return agentEntry.visible ? agentEntry.tickOffset : draftTimeline.visible ? footerEditor.item.fromCenter : -1;
                            }
                            replyEditorComponent: index === reader.replySourceIndex && !reader.controller.ui.attachment ? editorComponent : null
                            actionsVisible: !reader.restrictedFolder && !reader.editing
                                && !["queued", "sending"].includes(modelData.status)
                            restorable: modelData.folder === "Trash" && !reader.editing
                                && (!reader.inTrash || reader.trashedCount > 1)
                            trashNoted: !reader.inTrash
                            onToggleRequested: reader.toggleMessage(entry.renderId ?? entry.id)
                        }
                    }
                    Item {
                        id: agentEntry
                        readonly property real tickOffset: Math.round(agentLayout.y + agentTitle.y + agentTitle.height / 2)
                        visible:!!reader.controller.agentDraft(reader.message?.id ?? "")&&!reader.editing
                        width:parent.width;height:agentLayout.implicitHeight+reader.t.space.l
                        Rectangle {
                            x: Math.round(reader.t.space.l - (width - 1) / 2)
                            y: agentEntry.tickOffset
                            width: reader.t.space.l
                            height: 1
                            color: reader.controller.agentInk
                            Accessible.ignored: true
                        }
                        ColumnLayout {
                            id:agentLayout
                            x:reader.textInset;width:reader.textWidth;spacing:reader.t.space.s
                            Rule {Layout.fillWidth:true}
                            K.TacitText {
                                id: agentTitle
                                Layout.fillWidth: true
                                Layout.topMargin: reader.t.space.s
                                wrapMode: Text.Wrap
                                text: qsTr("Your agent drafted a reply")
                                weight: "strong"
                                color: reader.controller.agentInk
                            }
                            AgentReason {
                                Layout.fillWidth: true
                                Layout.topMargin: reader.t.space.xs - agentLayout.spacing - leadingInset
                                controller: reader.controller
                                conversationId: reader.message?.id ?? ""
                            }
                            K.Slab {
                                tone: "default"
                                filled: true
                                objectName: "reviewReply"
                                text: qsTr("Review reply")
                                onActivated: reader.controller.reply("Reply all", true)
                            }
                        }
                    }
                }
            }
            Rectangle {
                id: draftTimeline
                parent: paper.contentItem
                objectName: "draftTimeline"
                visible: reader.timelineVisible && footerEditor.visible && !!footerEditor.item
                x: thread.x + reader.t.space.l
                y: thread.y + footerEditor.y + Math.round(footerEditor.item?.fromCenter ?? 0)
                width: 1
                height: Math.max(0, (footerEditor.item?.writingBottom ?? 0) - Math.round(footerEditor.item?.fromCenter ?? 0))
                color: reader.t.accent
                Accessible.ignored: true

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: reader.t.space.l
                    height: draftTimeline.width
                    color: draftTimeline.color
                    Accessible.ignored: true
                }
            }
            Loader {
                id: footerEditor
                x: reader.textInset
                width: reader.textWidth
                active: reader.editing && reader.replySourceIndex < 0 && !reader.controller.ui.attachment
                visible: active
                sourceComponent: editorComponent
            }
        }
    }
    Connections {
        target: readingGlide
        function onWheel(event) {
            if (readingGlide.routeHorizontalWheel(event)) {
                event.accepted = true;
                return;
            }
            if (Math.abs(event.pixelDelta.x) + Math.abs(event.angleDelta.x)
                    <= Math.abs(event.pixelDelta.y) + Math.abs(event.angleDelta.y))
                reader.beginUserScroll();
        }
    }
    K.Glide {
        id: readingGlide
        objectName: "readingGlide"
        view: paper
        onActiveChanged: if (active) reader.beginUserScroll()
        // The outer reader handles vertical gestures. Route horizontal pixel
        // deltas explicitly: a trackpad gesture may already belong to this area
        // after its zero-delta ScrollBegin, so rejecting it is not sufficient.
        function routeHorizontalWheel(event) {
            if (Math.abs(event.pixelDelta.x) + Math.abs(event.angleDelta.x)
                    <= Math.abs(event.pixelDelta.y) + Math.abs(event.angleDelta.y)) return false;
            for (const slot of reader.controller.htmlCache.slots) {
                const html = slot.item;
                if (!slot.owner || !html?.visible || !html.ready) continue;
                const point = readingGlide.mapToItem(html, event.x, event.y);

                if (point.x < 0 || point.x >= html.width || point.y < 0 || point.y >= html.height) continue;
                const delta = event.pixelDelta.x !== 0 ? -event.pixelDelta.x
                    : -event.angleDelta.x / 120 * readingGlide.mouseStep;
                html.scrollHorizontally(delta);
                return true;
            }
            return false;
        }
    }
    Item {
        anchors.fill: paper
        WheelHandler {
            objectName: "htmlHorizontalWheel"
            target: null
            orientation: Qt.Horizontal
            onWheel: event => { event.accepted = readingGlide.routeHorizontalWheel(event); }
        }
    }
    K.ScrollBar {
        objectName: "readingScrollBar"
        view: paper
        onDraggingChanged: if (dragging) reader.beginUserScroll()
        anchors.fill: paper
        anchors.rightMargin: -reader.t.space.m
    }
    }

    }

    Component {
        id: editorFooterComponent
        ColumnLayout {
            id: editorFooter
            objectName:"editorFooter"
            readonly property real availableWidth: Math.max(0, (reader.editor?.width ?? reader.textWidth)
                - 2 * (reader.editor?.panelPadding ?? 0))
            // The long words while they all fit on one line beside each other ("Move draft to Trash"); the short ones
            // before the actions break onto two lines. Measured apart from the labels shown, which depend on it.
            readonly property real longRow: reader.t.space.m + longWords.advanceWidth(qsTr("Attach a file"))
                + (agentDraftAction.visible ? agentDraftAction.implicitWidth + reader.t.space.xxl + reader.t.space.xs : 0)
                + longWords.advanceWidth(qsTr("Move draft to Trash"))
                + reader.t.space.xxl + sendDraftSlab.implicitWidth + 2 * reader.t.space.xxl
            readonly property bool narrow: availableWidth < reader.t.width.panel + reader.t.space.page * 3
            readonly property bool shortLabels: narrow || availableWidth < longRow
            K.TacitText { id: actionWords; visible: false }        // the face a WordAction sets its words in
            FontMetrics { id: longWords; font: actionWords.font }
            readonly property real actionSpacing: narrow ? reader.t.space.m : reader.t.space.xxl
            spacing:reader.t.space.s
            GridLayout {
                objectName: "editorFooterActions"
                Layout.fillWidth:true;Layout.minimumWidth:0
                // One line while both groups fit beside each other, as wide as they are.
                columns: editorFooter.availableWidth >= attachActions.Layout.leftMargin + attachActions.implicitWidth + sendActions.implicitWidth + columnSpacing * 2 ? 3 : 1
                columnSpacing:editorFooter.actionSpacing;rowSpacing:reader.t.space.s
                RowLayout {id: attachActions; Layout.leftMargin: reader.t.space.m; spacing:editorFooter.actionSpacing + reader.t.space.xs
                GrammaAction {id: attachFileAction; objectName:"attachFile";text:editorFooter.shortLabels ? qsTr("Attach file") : qsTr("Attach a file");onActivated:reader.attachRequested()}
                GrammaAction {
                    id: agentDraftAction
                    visible: !!reader.controller.mailboxClient && reader.controller.settings.agentDrafts
                        && !reader.controller.draft?.agent
                    enabled: !reader.controller.pendingDraftSuggestion
                    text: enabled ? qsTr("Draft with agent") : qsTr("Preparing suggestion…")
                    onActivated: reader.controller.suggestDraft()
                }
                }
                Item {visible:parent.columns===3;Layout.fillWidth:true}
                // On a line of its own it takes the whole width and keeps the actions at its right end.
                RowLayout {id: sendActions; Layout.alignment:Qt.AlignRight;Layout.fillWidth:parent.columns===1;spacing:editorFooter.actionSpacing
                Item {Layout.fillWidth:true}
                GrammaAction {objectName:"discardDraft";text:editorFooter.shortLabels ? qsTr("Move to trash") : qsTr("Move draft to Trash");onActivated:reader.discardDraft()}
                K.Slab {id:sendDraftSlab;tone:"default";filled:true;objectName:"sendDraft";text:qsTr("Send");waiting:!reader.controller.canSend;opacity:waiting ? 0.62 : 1;onActivated: reader.editor?.sendDraft()}
                }
            }
        }
    }

    Component {
        id: editorComponent
        Editor {
            id: draftEditor
            objectName: "mailEditor"
            controller: reader.controller
            newMessage: reader.composing
            animationsPaused: reader.attachmentDialogOpen
            replySourceName: reader.replySourceName
            footerComponent: editorFooterComponent
            availableHeight: newMessage ? Math.max(0, paper.height - thread.y - footerEditor.y - reader.t.space.l) : 0
            maximumImageHeight: Math.max(1, paper.height * 0.45)
            maximumWritingHeight: Math.max(120, availableHeight - 160)
            height: Math.max(implicitHeight, availableHeight)
            transform: Translate { id: editorRestoreOffset }
            NumberAnimation {
                id: editorRestoreMotion
                target: editorRestoreOffset
                property: "y"
                to: 0
                duration: K.Kit.ms(K.Kit.motion("arriveSmall").ms)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: K.Kit.motion("arriveSmall").curve
            }
            Component.onCompleted: {
                if (reader.restoreDraftId && reader.restoreDraftId === reader.controller.draft?.id) {
                    const originY = reader.restoreOriginY;
                    reader.restoreDraftId = "";
                    Qt.callLater(() => {
                        editorRestoreMotion.from = originY - draftEditor.mapToItem(messageBlocks, 0, 0).y;
                        editorRestoreMotion.start();
                    });
                }
            }
            onBodyEdited: {
                if (!reader.composing && reader.editor === draftEditor && !reader.inlineReplySlot) {
                    reader.followOpeningPosition = false;
                    reader.editorRevealPending = false;
                }
            }
            onInsertionFinished: input => Qt.callLater(() => {
                if (reader.editor !== draftEditor || reader.composing)
                    return;
                messageBlocks.forceLayout();
                thread.forceLayout();
                const caret = input.cursorRectangle;
                const top = input.mapToItem(paper.contentItem, 0, caret.y).y;
                const bottom = top + caret.height + reader.t.space.m;
                if (top < paper.contentY || bottom > paper.contentY + paper.height) {
                            const target = top < paper.contentY ? top : bottom - paper.height;
                    paper.contentY = Math.max(0, Math.min(target, paper.contentHeight - paper.height));
                }
            })
            onAttachRequested: reader.attachRequested()
        }
    }
    GrammaMenu {
        id: more
        objectName: "messageMoreMenu"
        items: [
            {label: reader.message?.unread ? qsTr("Mark read") : qsTr("Mark unread"), action: "unread"},
            {label: reader.message?.starred ? qsTr("Remove star") : qsTr("Star"), action: "star"},
            {label: qsTr("Move to Inbox"), action: "move", folder: "Inbox", available: reader.message?.folder !== "Inbox"},
            {label: qsTr("Move to Spam"), action: "move", folder: "Spam"},
            {rule: true, available: !reader.controller.threadQuery?.loading},
            {label: qsTr("Move to Trash"), action: "move", folder: "Trash", risk: true,
                available: reader.entries.length === 1 && !reader.controller.threadQuery?.loading},
            {label: qsTr("Move conversation to Trash"), action: "trashConversation", risk: true,
                available: reader.entries.length > 1 && !!reader.message?.backendConversation && !reader.controller.threadQuery?.loading}
        ].filter(item => item.available !== false)
        onPicked: index => {
            const item = items[index];
            reader.controller.act(item.action, {folder: item.folder});
        }
    }
}
