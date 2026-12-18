import QtQuick
import QtQuick.Layouts
import Tacit.Kit as K

Item {
    id:editor
    required property var controller
    readonly property var senderAccounts: controller.connectedAccounts ?? controller.accounts
    readonly property var draft:controller.draft
    readonly property var t:K.Kit.tokens
    property alias animationsPaused: body.animationsPaused
    property bool newMessage:false
    property string replySourceName
    readonly property real fromCenter: content.y + fields.y + fromRow.y + fromRow.height / 2
    readonly property real writingBottom: content.y + body.y + body.height
    property Component footerComponent
    property real availableHeight:0
    property alias maximumImageHeight: body.maximumImageHeight
    property real maximumWritingHeight: 480
    readonly property real labelWidth: t.space.page + t.space.s
    readonly property real labelGap: t.space.s
    // An account as the From menu names it: "Work, lorenz@moss.example", or the address alone when the account is
    // named by it.
    function senderLabel(account) {
        return account.name && account.name !== account.email ? qsTr("%1, %2").arg(account.name).arg(account.email)
            : account.email;
    }
    signal bodyEdited()
    signal insertionFinished(Item input)
    signal attachRequested()
    readonly property real panelPadding: newMessage ? 0 : t.space.l
    implicitHeight: content.implicitHeight + 2 * panelPadding + t.space.l

    Rectangle {
        visible: !editor.newMessage
        width: editor.width
        height: editor.height - editor.t.space.l
        color: Qt.alpha(editor.t.inkMain, editor.t.wash.action)
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: editor.t.radius.panel
        bottomRightRadius: editor.t.radius.panel
        Accessible.ignored: true
    }
    Rectangle {
        visible: !editor.newMessage
        width: editor.width
        height: 1
        color: editor.t.hairline
        Accessible.ignored: true
    }

    function sendDraft() {
        controller.act("send", body.snapshot());
    }

    function focusBody(){if(newMessage&&!draft.to.includes("@"))recipients.focusIn();else body.focusIn();}
    component Label: K.TacitText {
        Layout.preferredWidth: editor.labelWidth
        size: "meta"
        ink: "faint"
    }
    component FieldRule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.alpha(editor.t.inkMain, editor.t.wash.current)
        Accessible.ignored: true
    }

    ColumnLayout {
        id: content
        x: editor.panelPadding
        y: editor.panelPadding
        width: Math.max(0, editor.width - 2 * editor.panelPadding)
        height: Math.max(implicitHeight, editor.availableHeight - 2 * editor.panelPadding - editor.t.space.l)
        spacing: editor.t.space.s

        ColumnLayout {
            id:fields
            Layout.fillWidth:true;spacing:0
            RowLayout {
                Layout.fillWidth:true;spacing:editor.labelGap
                id: fromRow
                Label {id: fromLabel; text:qsTr("From")}
                GrammaMenuButton {
                    id: fromButton
                    objectName: "draftFrom"
                    Layout.leftMargin: -editor.t.space.m
                    // A long sender would widen the fields past the panel: it gives way, then it is cut.
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: implicitWidth
                    Layout.fillWidth: true
                    clip: true
                    // The account's name and address while they fit beside the reply mode, else the name alone.
                    readonly property real room: content.width - editor.labelWidth
                        - (replyModeButton.visible ? replyModeButton.implicitWidth : 0) - 2 * editor.labelGap + editor.t.space.m
                    text: {
                        const account = editor.senderAccounts.find(entry => (entry.id || entry.name) === (editor.draft?.backendAccount || editor.draft?.account));
                        if (!account)
                            return "";
                        const whole = editor.senderLabel(account);
                        return editor.width < editor.t.width.panel + editor.t.space.page
                            || senderWords.advanceWidth(whole) + 42 > room ? (account.name || account.email) : whole;
                    }
                    K.TacitText { id: senderFace; visible: false }      // the face the button sets its words in
                    FontMetrics { id: senderWords; font: senderFace.font }
                    items: editor.senderAccounts.map(account => ({
                        label: editor.senderLabel(account),
                        checked: (account.id || account.name) === (editor.draft?.backendAccount || editor.draft?.account)
                    }))
                    onPicked: index => {
                        const account = editor.senderAccounts[index];
                        editor.controller.act("draft", {account: account.name, backendAccount: account.id});
                    }
                }
                Item { Layout.fillWidth: true }
                GrammaMenuButton {
                    id: replyModeButton
                    visible: !editor.newMessage
                    text: items.find(item => item.mode === editor.draft?.mode)?.label ?? qsTr("Reply")
                    items: [{label: qsTr("Reply"), mode: "Reply"}]
                        .concat(editor.controller.canReplyAll ? [{label: qsTr("Reply all"), mode: "Reply all"}] : [])
                        .concat([{label: qsTr("Forward"), mode: "Forward"}])
                    onPicked: index => editor.controller.act("mode", {value: items[index].mode})
                }
            }
            FieldRule {}
            RowLayout {
                Layout.fillWidth:true;spacing:editor.labelGap
                Label {text:qsTr("To")}
                EditorField {
                    id:recipients;objectName:"draftTo"
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    label:qsTr("To recipients");hint:qsTr("Name or email address");text:editor.draft?.to ?? ""
                    error:!input.activeFocus&&text!==""&&!editor.controller.addressesValid(text)
                    onEdited:editor.controller.act("draft",{to:text})
                }
                RowLayout {
                    Layout.leftMargin: editor.t.space.s
                    Layout.rightMargin: editor.t.space.m
                    spacing: editor.t.space.xxl

                    GrammaAction {
                        text: editor.draft?.showCc ? qsTr("Hide Cc") : qsTr("Cc")
                        onActivated: editor.controller.act("draft", {showCc: !editor.draft.showCc})
                    }
                    GrammaAction {
                        text: editor.draft?.showBcc ? qsTr("Hide Bcc") : qsTr("Bcc")
                        onActivated: editor.controller.act("draft", {showBcc: !editor.draft.showBcc})
                    }
                }
            }
            FieldRule {}
            K.Menu {
                id: recipientSuggestions
                objectName: "recipientSuggestions"
                readonly property var client: editor.controller.mailboxClient
                readonly property string account: editor.draft?.backendAccount
                    || editor.senderAccounts.find(row => row.name === editor.draft?.account)?.id || ""
                readonly property int start: recipients.input.cursorPosition > 0
                    ? recipients.text.lastIndexOf(",", recipients.input.cursorPosition - 1) + 1 : 0
                readonly property int end: {
                    const next = recipients.text.indexOf(",", recipients.input.cursorPosition);
                    return next < 0 ? recipients.text.length : next;
                }
                readonly property string query: recipients.input.activeFocus
                    ? recipients.text.slice(start, end).trim() : ""
                property int revision: 0
                parent: recipients
                y: recipients.height + editor.t.space.xs
                focus: false
                margins: editor.t.space.s
                closePolicy: K.Menu.CloseOnPressOutsideParent

                function refresh() {
                    ++revision;
                    close();
                    suggestionDelay.restart();
                }
                onQueryChanged: refresh()
                onAccountChanged: refresh()
                onClientChanged: refresh()
                function show(addresses) {
                    const entered = new Set((recipients.text.slice(0, start)
                        + "," + recipients.text.slice(end)).toLowerCase().split(",").map(value => value.trim()));
                    items = addresses.filter(row => !entered.has(row.email.toLowerCase())
                        && row.email.toLowerCase() !== query.toLowerCase())
                        .map(row => ({label: row.name || row.email, detail: row.name ? row.email : "", email: row.email}));
                    if (items.length && recipients.input.activeFocus) {
                        open();
                        cursor = 0;
                    }
                }
                Timer {
                    id: suggestionDelay
                    interval: 45
                    onTriggered: {
                        const menu = recipientSuggestions;
                        if (menu.query.length < 2)
                            return;
                        if (menu.client && menu.account)
                            menu.client.suggestAddresses?.(menu.account, menu.query, menu.revision);
                        if (!menu.client)
                            menu.show(editor.controller.previewAddressSuggestions(menu.query));
                    }
                }
                Connections {
                    target: recipientSuggestions.client
                    ignoreUnknownSignals: true
                    function onAddressSuggestionsLoaded(revision, addresses) {
                        if (revision === recipientSuggestions.revision && recipients.input.activeFocus)
                            recipientSuggestions.show(addresses);
                    }
                }
                onPicked: index => {
                    const address = items[index].email;
                    const prefix = recipients.text.slice(0, start);
                    const suffix = recipients.text.slice(end);
                    const insertion = (start ? " " : "") + address;
                    editor.controller.act("draft", {to: prefix + insertion + suffix});
                    recipients.input.cursorPosition = prefix.length + insertion.length;
                    refresh();
                }

                Shortcut {
                    sequence: "Escape"
                    enabled: recipientSuggestions.visible
                    onActivated: recipientSuggestions.refreshAndDismiss()
                }
                function refreshAndDismiss() {
                    refresh();
                    suggestionDelay.stop();
                }

                Shortcut {
                    sequence: "Down"
                    enabled: recipientSuggestions.visible
                    onActivated: recipientSuggestions.step(1)
                }
                Shortcut {
                    sequence: "Up"
                    enabled: recipientSuggestions.visible
                    onActivated: recipientSuggestions.step(-1)
                }
                Shortcut {
                    sequences: ["Return", "Enter"]
                    enabled: recipientSuggestions.visible
                    onActivated: recipientSuggestions.pick(recipientSuggestions.cursor)
                }
            }
            RowLayout {
                visible: editor.draft?.showCc ?? false
                Layout.fillWidth: true
                spacing: editor.labelGap

                Label { text: qsTr("Cc") }
                EditorField {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    label: qsTr("Cc recipients")
                    text: editor.draft?.cc ?? ""
                    error: !input.activeFocus && text !== "" && !editor.controller.addressesValid(text)
                    onEdited: editor.controller.act("draft", {cc: text})
                }
            }
            FieldRule { visible: editor.draft?.showCc ?? false }
            RowLayout {
                visible: editor.draft?.showBcc ?? false
                Layout.fillWidth: true
                spacing: editor.labelGap

                Label { text: qsTr("Bcc") }
                EditorField {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    label: qsTr("Bcc recipients")
                    text: editor.draft?.bcc ?? ""
                    error: !input.activeFocus && text !== "" && !editor.controller.addressesValid(text)
                    onEdited: editor.controller.act("draft", {bcc: text})
                }
            }
            FieldRule { visible: editor.draft?.showBcc ?? false }
            RowLayout {
                Layout.fillWidth:true;spacing:editor.labelGap
                Label {text:qsTr("Subject")}
                EditorField {objectName:"draftSubject";Layout.fillWidth:true;Layout.minimumWidth:0;label:qsTr("Message subject");hint:qsTr("Add a subject");text:editor.draft?.subject ?? "";onEdited:editor.controller.act("draft",{subject:text})}
            }
            FieldRule {}
        }
        EditorBody {
            id:body;objectName:"draftBody"
            Layout.fillWidth: true
            Layout.fillHeight: editor.newMessage
            Layout.minimumHeight: implicitHeight
            growWithContent: !editor.newMessage
            maximumWritingHeight: editor.maximumWritingHeight
            onDropFinished: editor.insertionFinished(body.input)
            onFileDropped: (file, position) => {
                const path = String(file);
                editor.controller.act("attach", {
                    url: path,
                    inline: true,
                    name: decodeURIComponent(path.split("/").pop())
                });
                body.insertAttachment(file, editor.draft.files[editor.draft.files.length - 1], position);
            }
            draftId: editor.draft?.id ?? ""
            draftText: editor.draft?.body ?? ""
            draftHtml: editor.draft?.bodyHtml ?? ""
            onEdited: {
                editor.bodyEdited();
                const id = draftId;
                const c = editor.controller;
                const value = body.snapshot();
                Qt.callLater(function() {
                    if (id && c.draft?.id === id)
                        c.act("draft", value);
                });
            }
            onSubmitted: editor.sendDraft()
            onDismissed:editor.controller.act("keepDraft")
        }
        Flow {
            Layout.fillWidth: true
            spacing: editor.t.space.s
            Repeater {
                model: Array.from(editor.draft?.files ?? []).filter(file => !file.inline)
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    width: Math.min(parent.width, chipRow.implicitWidth + editor.t.space.m)
                    height: chipRow.implicitHeight
                    radius: height / 2
                    color: Qt.alpha(editor.t.inkMain, editor.t.wash.current)

                    RowLayout {
                        id: chipRow
                        anchors.fill: parent
                        anchors.leftMargin: editor.t.space.m
                        spacing: editor.t.space.xs

                        GrammaAction {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: chip.modelData.name
                            enabled: !!chip.modelData.url
                            clip: true
                            onActivated: Qt.openUrlExternally(chip.modelData.url)
                        }
                        K.IconButton {
                            symbol: "close"
                            label: qsTr("Remove %1").arg(chip.modelData.name)
                            onActivated: {
                                const id = chip.modelData.id;
                                editor.controller.act("detach", {id: id});
                            }
                        }
                    }
                }
            }
        }
        Loader {
            Layout.fillWidth: true
            visible: status === Loader.Ready
            sourceComponent: editor.footerComponent
        }
    }
}
