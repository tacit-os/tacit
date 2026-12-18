import QtQuick
import "mail-labels.js" as Labels
import QtQuick.Layouts
import QtQuick.Dialogs
import QtCore
import Tacit.Kit as K

FocusScope {
    id: workspace
    readonly property string noticeText: (controller.ui.notice || "").startsWith("Moved to ")
        ? qsTr("Moved to %1").arg(Labels.display(controller.ui.notice.slice(9))) : Labels.display(controller.ui.notice || "")
    property var mailboxClient: null
    // Where the app keeps the person's settings; empty keeps nothing (tests).
    property string settingsFile: ""
    property var controller: localSession
    WorkspaceSession {
        id: localSession
        mailboxClient: workspace.mailboxClient
        settingsFile: workspace.settingsFile
    }
    // Reduce motion in Settings turns the kit's motion off for the app; off, the kit follows the system again.
    Binding {
        target: K.Kit
        property: "reducedMotion"
        value: true
        when: !!workspace.controller.settings.reducedMotion
    }
    readonly property var t: K.Kit.tokens
    readonly property real listMinimum: t.width.rail + t.space.xl
    readonly property real readerMinimum: t.width.panel + t.space.page * 2
    readonly property bool compact: width < listMinimum + readerMinimum
    readonly property bool railFits: width >= listMinimum + readerMinimum + t.width.rail
    readonly property real railWidth: controller.ui.rail && railFits ? t.width.rail - t.space.xl - t.space.l : 0
    readonly property real listWidth: t.width.panel + t.space.page + t.space.m
    readonly property bool firstImport: !!controller.firstImportAccount
    readonly property bool managingImport: firstImport && controller.firstImportInterrupted
        && ["settings", "setup"].includes(controller.ui.view)
    readonly property bool waitingForStartupAccounts: !!controller.mailboxClient && !controller.hasLoadedAccounts
    readonly property bool selectingProvider: controller.ui.view === "setup"
        || (!!controller.mailboxClient && controller.signedInAccountCount === 0 && controller.ui.view !== "settings")
    readonly property bool fullPage: waitingForStartupAccounts || firstImport
        || selectingProvider || controller.ui.view === "settings"
    property bool compactReading: true
    property string selection: controller.ui.selected
    property string activeView: controller.ui.view
    onSelectionChanged: if (selection)
        compactReading = true
    onActiveViewChanged: if (["draft", "compose"].includes(activeView))
        compactReading = true

    // The Outbox lists what waits to be sent in its own list, not as mail in the message list.
    readonly property bool inOutbox: controller.ui.folder === "Outbox" && !controller.ui.searching
    readonly property bool listCountsKnown: !controller.mailboxClient || !!controller.railQuery.displayedKey
    readonly property bool listLoading: controller.ui.searching ? controller.searchQuery.loading : controller.folderQuery.loading
    readonly property string listError: controller.ui.searching ? controller.searchQuery.error
        : controller.folderQuery.folder === controller.ui.folder ? controller.folderQuery.error : ""
    readonly property bool listImportInterrupted: !controller.ui.searching && !listLoading && controller.ui.folder === "Inbox"
        && !controller.rows.length && controller.accounts.some(account => account.importPending
            && controller.syncStatusByAccount[account.id]?.failed)
    readonly property string listCategoryName: controller.inboxCategories.find(
        category => category.id === controller.activeCategory)?.label ?? ""

    property int readerSwitchRevision: 0
    property string readerCaptureTarget: ""

    function openMessage(id) {
        compactReading = true;
        if (readerCaptureTarget === id)
            return;
        readerCaptureTarget = "";
        const revision = ++readerSwitchRevision;
        if (id === controller.ui.selected)
            return;
        if (!compact && reader.visible && controller.ui.view === "read" && !controller.ui.attachment
                && K.Kit.ms(t.motion.fadeFast.ms) > 0 && !readerSnapshot.visible) {
            const previous = controller.ui.selected;
            readerCaptureTarget = id;
            if (reader.grabToImage(result => {
                if (revision !== readerSwitchRevision)
                    return;
                readerCaptureTarget = "";
                if (controller.ui.selected !== previous
                        || controller.ui.view !== "read" || !controller.rows.some(row => row.id === id))
                    return;
                readerSnapshot.capture = result;
                readerSnapshot.source = result.url;
                reader.opacity = 0;
                controller.act("select", {id: id});
                readerSnapshot.reveal();
            }))
                return;
        }
        readerCaptureTarget = "";
        readerSnapshot.clear();
        controller.act("select", {id: id});
    }

    function showMailboxes() {
        if (compact || !railFits)
            folderPicker.openAt(folderTitle, 0, folderTitle.height);
        else
            controller.act("rail");
    }

    Item { id: pointerFocus }

    TapHandler {
        gesturePolicy: TapHandler.DragThreshold
        onTapped: point => {
            if (search.activeFocus && !search.contains(search.mapFromItem(workspace, point.position)))
                pointerFocus.forceActiveFocus(Qt.MouseFocusReason);
        }
    }

    HtmlCache { id: renderedMail }
    Component.onCompleted: controller.htmlCache = renderedMail
    Component.onDestruction: { controller.visibleMessageRows = []; controller.htmlCache = null; }

    focus: true

    component Rule: Rectangle {
        height: 1
        color: K.Kit.tokens.hairline
    }
    FileDialog {
        id: files
        title: qsTr("Attach files to this local draft")
        fileMode: FileDialog.OpenFiles
        onAccepted: {
            for (var url of selectedFiles) {
                var path = String(url);
                workspace.controller.act("attach", {
                    url: path,
                    name: decodeURIComponent(path.split("/").pop())
                });
            }
        }
    }
    FileDialog {
        id: saveFile
        property var attachment
        property var pending: []
        function openNext() {
            if (!pending.length)
                return;
            attachment = pending[0];
            pending = pending.slice(1);
            selectedFile = String(currentFolder) + "/" + encodeURIComponent(attachment.name);
            open();
        }
        onRejected: pending = []
        title: qsTr("Save attachment")
        fileMode: FileDialog.SaveFile
        currentFolder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)
        onAccepted: {
            if (attachment.messageId && workspace.controller.mailboxClient) {
                workspace.controller.mailboxClient.saveAttachment(attachment.messageId, attachment.id, selectedFile);
                Qt.callLater(openNext);
                return;
            }
            const source = attachment.url || Qt.resolvedUrl(attachment.path || "");
            if (typeof previewFiles !== "undefined" && previewFiles.copy(source, selectedFile))
                workspace.controller.act("notice", {
                    text: qsTr("Saved %1").arg(attachment.name)
                });
            else
                workspace.controller.act("notice", {
                    text: typeof previewFiles !== "undefined" ? previewFiles.error : qsTr("Open the attachment in its default app to save a copy.")
                });
            Qt.callLater(openNext);
        }
    }
    Connections {
        target: workspace.controller

        function onSaveRequested(file) {
            const files = file && typeof file.length === "number" ? Array.from(file) : [file];
            saveFile.pending = files.filter(item => item && (item.url || item.path || item.messageId));
            if (saveFile.pending.length)
                saveFile.openNext();
            else
                workspace.controller.act("notice", {text: qsTr("No attachment is available to save.")});
        }
    }
    Shortcut {
        sequences: [StandardKey.New]
        enabled: workspace.controller.signedInAccountCount > 0 && workspace.controller.ui.folder !== "Trash"
        onActivated: workspace.controller.act("new")
    }
    Shortcut {
        sequences: [StandardKey.Find]
        onActivated: {
            workspace.compactReading = false;
            search.forceActiveFocus();
        }
    }
    Shortcut {
        sequence: "Ctrl+Return"
        enabled: workspace.controller.canSend
        onActivated: workspace.controller.act("send")
    }
    Shortcut {
        sequence: "Meta+Return"
        enabled: workspace.controller.canSend
        onActivated: workspace.controller.act("send")
    }
    Shortcut {
        sequences: [StandardKey.Undo]
        enabled: !["draft", "compose"].includes(workspace.controller.ui.view) && (workspace.controller.undoAvailable || !!workspace.controller.ui.undo || !!workspace.controller.conversationUndoToken)
        onActivated: workspace.controller.undoAvailable ? workspace.controller.act("undoSend") : workspace.controller.act("undo")
    }
    // Commands on the mail in view go through Ctrl, as in Tacit's other apps (Super is the system's), so typing never
    // sets one off: Ctrl+R replies, Ctrl+Shift+R replies to all, Ctrl+Shift+F forwards.
    readonly property bool mailCommands: workspace.controller.ui.view === "read" && !!workspace.controller.selected
        && workspace.controller.selected.folder !== "Trash"
    Shortcut {
        id: replyKey
        sequence: "Ctrl+R"
        enabled: workspace.mailCommands
        onActivated: workspace.controller.reply("Reply", false)
    }
    Shortcut {
        id: replyAllKey
        sequence: "Ctrl+Shift+R"
        enabled: workspace.mailCommands
        onActivated: workspace.controller.reply("Reply all", false)
    }
    Shortcut {
        id: forwardKey
        sequence: "Ctrl+Shift+F"
        enabled: workspace.mailCommands
        onActivated: workspace.controller.reply("Forward", false)
    }
    // Delete, or Backspace (the Delete key of a Mac), moves the mail to Trash while the list has the keyboard; the
    // notice offers Undo. Never in a text field: the list is no place to type.
    Shortcut {
        id: trashKey
        sequence: "Delete"
        enabled: workspace.mailCommands && mailList.activeFocus
        onActivated: workspace.controller.act("move", {folder: "Trash"})
    }
    Shortcut {
        id: backspaceKey
        sequence: "Backspace"
        enabled: trashKey.enabled
        onActivated: workspace.controller.act("move", {folder: "Trash"})
    }
    Shortcut {
        sequence: "Ctrl+,"
        onActivated: workspace.controller.act("settings")
    }
    Shortcut {
        sequence: "Meta+,"
        onActivated: workspace.controller.act("settings")
    }
    Shortcut {
        sequence: "Escape"
        enabled: workspace.controller.ui.searching && !searchFilter.menuOpen
        onActivated: {
            if (searchFilter.menuOpen) searchFilter.dismissMenu();
            else { pointerFocus.forceActiveFocus(Qt.ShortcutFocusReason); workspace.controller.act("closeSearch"); }
        }
    }
    Keys.onEscapePressed: workspace.controller.act("escape")

    RowLayout {
        anchors.fill: parent
        spacing: 0
        visible: !workspace.fullPage

        Rectangle {
            visible: workspace.railWidth > 0
            Layout.preferredWidth: workspace.railWidth
            Layout.fillHeight: true
            color: workspace.t.windowGround

            MailboxRail {
                anchors.fill: parent
                controller: workspace.controller
            }
        }
        Item {
            id: inbox
            objectName: "inboxPane"
            HoverHandler { onHoveredChanged: if (hovered) workspace.usedPane = inbox }
            PointHandler { onActiveChanged: if (active) workspace.usedPane = inbox }
            visible: !workspace.compact || !workspace.compactReading
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.minimumWidth: workspace.compact ? 0 : workspace.listMinimum
            Layout.preferredWidth: workspace.listWidth
            Layout.maximumWidth: workspace.compact ? Infinity : workspace.listWidth
            Rectangle {
                anchors.fill: parent
                color: workspace.t.windowGround
            }
            Rule {
                x: parent.width - 1
                // over the pane's content: the category tabs and their fade reach the pane's edge
                z: 1
                width: 1
                height: parent.height
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: workspace.t.space.m
                spacing: 0
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: workspace.t.space.xxl
                    Layout.rightMargin: workspace.t.space.xxl
                    spacing: workspace.t.space.xs
                    Item {
                        id: searchRow
                        // The search symbol stands on the column's text edge; the field's own padding reaches past it.
                        Layout.leftMargin: -workspace.t.space.m
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: Math.max(search.implicitHeight, newMailAction.implicitHeight, searchFilter.implicitHeight)
                        K.SearchField {
                            id: search
                            objectName: "mailSearch"
                            scope: "mails"
                            readonly property string searchLabel: qsTr("Search mails")
                            Component.onCompleted: {
                                // This app replaces clear-text with close-search, including its tab stop.
                                const clear = children.find(child => child.symbol === "close" && child.label === "Clear the search");
                                if (clear) { clear.visible = false; clear.enabled = false; }
                                // Reserve the existing trailing action zone even when the field is narrow.
                                const placeholder = children.find(child => child.text === "Search " + scope);
                                const input = children.find(child => child instanceof TextInput);
                                if (input) input.Accessible.name = Qt.binding(() => search.searchLabel);
                                if (placeholder) {
                                    placeholder.text = Qt.binding(() => search.searchLabel);
                                    placeholder.width = Qt.binding(() => Math.max(0, search.width - placeholder.x
                                        - (closeSearchAction.visible ? closeSearchAction.width + 2 * workspace.t.space.xs : workspace.t.space.m)));
                                    placeholder.elide = Text.ElideRight;
                                }
                            }
                            openness: search.open || workspace.controller.ui.searching ? 1 : 0
                            anchors.left: parent.left
                            readonly property real actionSpace: (newMailAction.visible || searchFilter.visible)
                                ? (searchFilter.visible ? searchFilter.width : newMailAction.width) + 2 * workspace.t.space.m + workspace.t.space.s : 0
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property real availableWidth: Math.max(0, searchRow.width - actionSpace)
                            fieldWidth: availableWidth
                            width: Math.min(implicitWidth, availableWidth)
                            text: workspace.controller.ui.query
                            onTextChanged: if (text !== workspace.controller.ui.query)
                                workspace.controller.act("search", {
                                    text: text
                                })
                            onAccepted: workspace.controller.act("search", {
                                text: text
                            })
                            onDismissed: workspace.controller.act("closeSearch")
                            onDown: mailList.forceActiveFocus()
                        }
                        K.IconButton {
                            id: closeSearchAction
                            objectName: "closeSearch"
                            visible: workspace.controller.ui.searching
                            anchors.right: search.right
                            anchors.rightMargin: 2
                            anchors.verticalCenter: search.verticalCenter
                            width: 32; height: 32
                            symbol: "close"
                            size: 18
                            label: qsTr("Close search")
                            onActivated: { pointerFocus.forceActiveFocus(Qt.MouseFocusReason); workspace.controller.act("closeSearch"); }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: closeSearchAction.activated()
                            }
                        }

                        GrammaMenuButton {
                            id: searchFilter
                            objectName: "searchFilter"
                            visible: workspace.controller.ui.searching
                            anchors.right: parent.right
                            anchors.rightMargin: workspace.t.space.m
                            anchors.verticalCenter: parent.verticalCenter
                            text: workspace.controller.ui.searchFilter === "All mail" ? qsTr("Filter") : (items.find(item => item.checked)?.label ?? qsTr("Filter"))
                            items: [{label: qsTr("All"), checked: workspace.controller.ui.searchFilter === "All mail"},
                                {label: qsTr("Unread"), checked: workspace.controller.ui.searchFilter === "Unread"},
                                {label: qsTr("With attachments"), checked: workspace.controller.ui.searchFilter === "With attachments"},
                                {label: qsTr("Starred"), checked: workspace.controller.ui.searchFilter === "Starred"}]
                            onPicked: index => workspace.controller.act("searchFilter", {value: ["All mail", "Unread", "With attachments", "Starred"][index]})
                        }
                        GrammaAction {
                            id: newMailAction
                            objectName: "newMessage"
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: implicitHeight
                            visible: !workspace.controller.ui.searching && workspace.controller.ui.folder !== "Trash"
                            text: qsTr("New mail")
                            onActivated: { workspace.compactReading = true; workspace.controller.act("new"); }

                        }
                    }
                    RowLayout {
                        Layout.topMargin: workspace.t.space.m - workspace.t.space.xs
                        id: inboxHeaderRow
                        Layout.fillWidth: true
                        spacing: workspace.t.space.xxl
                        Item {
                            id: folderTitle
                            Layout.preferredWidth: folderTitleContent.implicitWidth
                            Layout.preferredHeight: referenceHeadline.implicitHeight
                            GrammaAction {
                                objectName: "folderMenu"
                                visible: !workspace.controller.ui.searching
                                anchors.fill: parent
                                text: ""
                                Accessible.name: qsTr("%1 mailboxes").arg(Labels.display(workspace.controller.ui.folder))
                                onActivated: workspace.showMailboxes()
                            }
                            Headline {
                                id: referenceHeadline
                                visible: false
                                text: folderTitleText.text
                            }
                            RowLayout {
                                id: folderTitleContent
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: workspace.t.space.xs
                                K.TacitText {
                                    id: folderTitleText
                                    text: workspace.controller.ui.searching ? qsTr("Search results") : Labels.display(workspace.controller.ui.folder)
                                    size: "section"
                                    weight: "strong"
                                    cut: "display"
                                }
                                K.Symbol {
                                    visible: !workspace.controller.ui.searching
                                    text: workspace.controller.ui.rail ? "expand_less" : "expand_more"
                                    size: workspace.t.icon.row
                                    color: workspace.t.inkSec
                                }
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                        }

                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: workspace.t.space.m
                        K.TacitText {
                            id: mailboxCaption
                            objectName: "mailboxCaption"
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignBaseline
                            size: "meta"
                            ink: "quiet"
                            wrapMode: Text.NoWrap
                            elide: Text.ElideLeft
                            text: {
                                const controller = workspace.controller;
                                if (controller.ui.searching && !controller.rows.length && (workspace.listLoading || controller.loadingOlderMail))
                                    return qsTr("Searching… · All accounts, all folders");
                                if (controller.ui.searching && workspace.listError)
                                    return qsTr("All accounts, all folders");
                                if (controller.ui.searching)
                                    return (controller.rows.length === 1 ? qsTr("%L1 result · All accounts, all folders")
                                        : qsTr("%L1 results · All accounts, all folders")).arg(controller.rows.length);
                                const {folder, account} = controller.ui;
                                const label = controller.accounts.find(entry => entry.id === account)?.name ?? Labels.display(account);
                                // A category the person chose opens by its own name; the inbox as a whole opens as the inbox.
                                const chosenCategory = folder === "Inbox" && controller.ui.category
                                    ? controller.inboxCategories.find(entry => entry.id === controller.ui.category)?.label ?? "" : "";
                                if (!controller.rows.length && workspace.listLoading)
                                    return qsTr("Opening %1…").arg(chosenCategory || Labels.display(folder));
                                if (!controller.rows.length && (workspace.listError || workspace.listImportInterrupted))
                                    return label;
                                if (!workspace.listCountsKnown && controller.count(folder, account, false) === 0)
                                    return label;
                                if (folder === "Inbox")
                                    return qsTr("%L1 unread · %L2 total")
                                        .arg(controller.count(folder, account, true, controller.activeCategory))
                                        .arg(controller.count(folder, account, false, controller.activeCategory));
                                return qsTr("%L1 total").arg(controller.count(folder, account, false));
                            }
                        }

                    }

                }
                RowLayout {
                    id: categoryBar
                    Layout.topMargin: workspace.t.space.l
                    objectName: "categoryBar"
                    Accessible.role: Accessible.ToolBar
                    Accessible.name: qsTr("Inbox categories")
                    visible: workspace.controller.inboxCategories.length > 0 && !workspace.controller.ui.searching
                    Layout.fillWidth: true
                    spacing: workspace.t.space.xs
                    readonly property var categories: workspace.controller.inboxCategories
                    // The tabs scroll across the pane's whole width; at rest the first word starts with the hairline
                    // and, scrolled to the end, the last word ends with it. A word is whole up to the hairline's end
                    // and fades out in the margin beyond it, on an edge with more tabs. The clip reaches past the
                    // tabs above and below by the focus ring's width, so the ring shows whole.
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: categoryTabs.implicitHeight
                        Item {
                            id: categoryClip
                            readonly property real ring: workspace.t.state.focusGap + workspace.t.state.focusRing
                            anchors.fill: parent
                            anchors.topMargin: -ring
                            anchors.bottomMargin: -ring
                            clip: true
                            Flickable {
                                id: categoryViewport
                                objectName: "categoryViewport"
                                y: parent.ring
                                width: parent.width
                                height: categoryTabs.implicitHeight
                                contentWidth: categoryTabs.implicitWidth
                                contentHeight: height
                                flickableDirection: Flickable.HorizontalFlick
                                boundsBehavior: Flickable.StopAtBounds
                                // The hairline's margin, where a cut word fades out; the tabs' own pad stands inside it.
                                readonly property real fade: workspace.t.space.xxl
                                readonly property real pad: workspace.t.space.m
                                leftMargin: fade - pad
                                rightMargin: fade - pad
                                function revealCurrent() {
                                    const tab = categoryTabs.children.find(child => child.index === categoryTabs.current);
                                    if (!tab) return;
                                    // the chosen word whole, between the hairline's ends
                                    const target = Math.max(tab.x + tab.width + leftMargin - width, Math.min(contentX, tab.x - leftMargin));
                                    contentX = Math.max(-leftMargin, Math.min(contentWidth + rightMargin - width, target));
                                }
                                onWidthChanged: Qt.callLater(revealCurrent)
                                // at rest the first word stands at the hairline's start, not at the pane's edge
                                Component.onCompleted: contentX = -leftMargin
                                K.Tabs {
                                    id: categoryTabs
                                    objectName: "categoryTabs"
                                    labels: categoryBar.categories.map(category => category.label)
                                    label: qsTr("Inbox categories")
                                    current: categoryBar.categories.findIndex(category => category.id === workspace.controller.activeCategory)
                                    onCurrentChanged: categoryViewport.revealCurrent()
                                    onPicked: index => workspace.controller.act("category", {value: categoryBar.categories[index].id})
                                }
                            }
                            readonly property bool moreLeft: categoryViewport.contentX > -categoryViewport.leftMargin + 0.5
                            readonly property bool moreRight: categoryViewport.contentX + categoryViewport.width
                                < categoryViewport.contentWidth + categoryViewport.rightMargin - 0.5
                            // The ground drawn over each margin with more tabs beyond it: clear at the hairline's end,
                            // whole at the pane's edge.
                            Repeater {
                                model: [{left: true, shown: categoryClip.moreLeft}, {left: false, shown: categoryClip.moreRight}]
                                Rectangle {
                                    id: fadeEdge
                                    required property var modelData
                                    visible: modelData.shown
                                    x: modelData.left ? 0 : parent.width - width
                                    width: categoryViewport.fade
                                    height: parent.height
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Qt.alpha(workspace.t.windowGround, fadeEdge.modelData.left ? 1 : 0) }
                                        GradientStop { position: 1; color: Qt.alpha(workspace.t.windowGround, fadeEdge.modelData.left ? 0 : 1) }
                                    }
                                }
                            }
                        }
                    }

                }
                Rule {
                    objectName: "mailListHairline"
                    Layout.fillWidth: true
                    Layout.leftMargin: workspace.t.space.xxl
                    Layout.rightMargin: workspace.t.space.xxl
                    Layout.topMargin: categoryBar.visible ? 0 : workspace.t.space.l
                    color: Qt.alpha(workspace.t.inkMain, workspace.t.wash.hover + 0.02)
                }
                Column {
                    id: searchImportStatus
                    objectName: "olderMailFooter"
                    readonly property var progress: workspace.controller.olderImportProgress
                    visible: workspace.controller.ui.searching && workspace.controller.loadingOlderMail
                    Layout.fillWidth: true
                    Layout.leftMargin: workspace.t.space.xxl
                    Layout.rightMargin: workspace.t.space.xxl
                    Layout.topMargin: workspace.t.space.s
                    spacing: workspace.t.space.s

                    K.TacitText {
                        width: parent.width
                        wrapMode: Text.Wrap
                        ink: "sec"
                        text: workspace.controller.olderImportWaitingForProvider
                            ? qsTr("Waiting for your mail provider. Older search results may still be missing.")
                            : searchImportStatus.progress.interrupted
                            ? qsTr("Loading older mail was interrupted. Older search results may be missing.")
                            : qsTr("Mail is still being imported. Search results may be incomplete.")
                    }
                    K.TacitText {
                        width: parent.width
                        ink: "sec"
                        wrapMode: Text.Wrap
                        visible: !searchImportStatus.progress.waiting && searchImportStatus.progress.total > searchImportStatus.progress.saved
                        text: qsTr("%Ln email(s) still to download from your accounts.", "",
                            searchImportStatus.progress.total - searchImportStatus.progress.saved)
                    }
                    K.Progress {
                        width: parent.width
                        label: qsTr("Loading older mail")
                        visible: !searchImportStatus.progress.waiting && searchImportStatus.progress.total > 0
                        value: searchImportStatus.progress.total > 0 ? searchImportStatus.progress.saved / searchImportStatus.progress.total : 0
                    }
                    K.TacitText {
                        objectName: "searchImportEmpty"
                        visible: !workspace.listLoading && !workspace.listError && !workspace.controller.rows.length
                        width: parent.width
                        wrapMode: Text.Wrap
                        ink: "sec"
                        text: qsTr("No matches yet in downloaded mail.")
                    }
                }
                K.PageState {
                    id: listState
                    objectName: "mailListState"
                    visible: !workspace.inOutbox && !workspace.listLoading && (!!workspace.listError || workspace.listImportInterrupted
                        || (!workspace.controller.rows.length && !searchImportStatus.visible))
                    Layout.fillWidth: true
                    Layout.leftMargin: workspace.t.space.xxl
                    Layout.rightMargin: workspace.t.space.xxl
                    Layout.topMargin: workspace.t.space.l
                    Layout.bottomMargin: workspace.t.space.l
                    maxWidth: Math.max(0, inbox.width - 2 * workspace.t.space.xxl
                        - (failure ? workspace.t.icon.row + workspace.t.space.m : 0))
                    failure: !!workspace.listError || workspace.listImportInterrupted
                    text: workspace.listError || (workspace.listImportInterrupted
                        ? qsTr("Mail import was interrupted. Tacit will try again.")
                        : workspace.controller.ui.searching ? qsTr("No messages match your search.")
                        : workspace.listCategoryName && (!workspace.listCountsKnown
                            || workspace.controller.count("Inbox", workspace.controller.ui.account, false) > 0)
                            ? qsTr("No messages in %1.").arg(workspace.listCategoryName)
                        : workspace.controller.ui.folder === "Inbox" ? qsTr("Your Inbox is empty.")
                        : qsTr("No messages in %1.").arg(Labels.display(workspace.controller.ui.folder)))
                    action: workspace.listError ? qsTr("Try again")
                        : workspace.controller.ui.searching && !workspace.listImportInterrupted ? qsTr("Clear search") : ""
                    onActivated: {
                        if (workspace.listError) {
                            if (workspace.controller.ui.searching) workspace.controller.searchQuery.refresh();
                            else workspace.controller.folderQuery.refresh();
                        } else if (workspace.controller.ui.searching) workspace.controller.act("closeSearch");
                    }
                }
                OutboxList {
                    visible: workspace.inOutbox
                    controller: workspace.controller
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 0
                    Layout.leftMargin: workspace.t.space.m
                    Layout.rightMargin: workspace.t.space.m
                    Layout.topMargin: workspace.t.space.s
                }
                K.RowList {
                    id: mailList
                    objectName: "messageList"
                    visible: !workspace.inOutbox
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 0
                    Layout.leftMargin: workspace.t.space.m
                    Layout.rightMargin: workspace.t.space.m
                    view.anchors.topMargin: 0
                    view.anchors.bottomMargin: 0
                    // Room under the rule, so the first row's fill stands clear of it like every other row.
                    view.topMargin: workspace.t.space.s
                    view.bottomMargin: ringSpace + workspace.t.space.m
                    label: qsTr("Messages in %1").arg(Labels.display(workspace.controller.ui.folder))
                    property var departing: []
                    property bool resettingScope: false
                    property bool restoringSelection: false
                    property bool revealAfterSearch: false
                    property var mailboxData: ({})
                    property var searchData: ({})
                    readonly property var displayedData: workspace.controller.ui.searching ? searchData : mailboxData
                    property string mailboxScope: ""
                    property string searchScope: ""
                    property var mailboxSource: null
                    property var searchSource: null
                    property string displayedScope: ""
                    property bool displayedSearch: false
                    readonly property string scope: JSON.stringify([
                        workspace.controller.ui.folder, workspace.controller.ui.account,
                        workspace.controller.ui.searching,
                        workspace.controller.ui.filter, workspace.controller.ui.sort,
                        workspace.controller.ui.searching ? workspace.controller.ui.searchFilter : ""
                    ])
                    readonly property var sourceRows: workspace.controller.rows
                    onSourceRowsChanged: Qt.callLater(syncRows)
                    onScopeChanged: Qt.callLater(syncRows)
                    Component.onCompleted: syncRows()
                    Connections {
                        target: mailList.view
                        function onContentYChanged() { viewportPrefetch.restart(); }
                        function onHeightChanged() { viewportPrefetch.restart(); }
                        function onCountChanged() { viewportPrefetch.restart(); }
                    }
                    onVisibleChanged: viewportPrefetch.restart()
                    onDisplayedDataChanged: viewportPrefetch.restart()
                    Timer {
                        id: viewportPrefetch
                        interval: 80
                        onTriggered: mailList.updateVisibleRows()
                    }
                    function updateVisibleRows() {
                        const rows = [];
                        if (visible) {
                            for (const item of view.contentItem.children) {
                                if (!item.messageId || !item.visible) continue;
                                const y = item.mapToItem(view, 0, 0).y;
                                if (y < view.height && y + item.height > 0) {
                                    const row = displayedData[item.messageId];
                                    if (row) rows.push(row);
                                }
                            }
                        }
                        workspace.controller.visibleMessageRows = rows;
                    }
                    model: resettingScope ? null : displayedRows
                    readonly property var displayedRows: workspace.controller.ui.searching ? searchRowsModel : mailboxRowsModel
                    ListModel { id: mailboxRowsModel }
                    ListModel { id: searchRowsModel }

                    function restoreSelection() {
                        revealAfterSearch = !workspace.controller.ui.searching && workspace.controller.folderQuery.loading;
                        restoringSelection = true;
                        resettingScope = false;
                        view.forceLayout();
                        const selected = workspace.controller.selectedRow;
                        let index = -1;
                        for (let i = 0; i < displayedRows.count; ++i) {
                            const row = displayedData[displayedRows.get(i).messageId];
                            if (row && (row.id === selected?.id || (selected?.backendConversation
                                && row.backendConversation === selected.backendConversation
                                && row.backendAccount === selected.backendAccount))) { index = i; break; }
                        }
                        if (index >= 0) { cursor = index; view.positionViewAtIndex(index, ListView.Contain); }
                        else view.positionViewAtBeginning();
                        Qt.callLater(() => {
                            if (index >= 0 && index < displayedRows.count) {
                                view.forceLayout();
                                view.positionViewAtIndex(index, ListView.Contain);
                            }
                            restoringSelection = false;
                        });
                    }

                    function syncRows() {
                        const switching = displayedScope !== scope;
                        const searchSwitch = displayedSearch !== workspace.controller.ui.searching;
                        displayedSearch = workspace.controller.ui.searching;
                        if (searchSwitch) revealAfterSearch = !displayedSearch;
                        const searching = workspace.controller.ui.searching;
                        const modelScope = searching ? searchScope : mailboxScope;
                        const cachedSource = searching ? searchSource : mailboxSource;
                        if (switching) resettingScope = true;
                        displayedScope = scope;
                        if (modelScope === scope && cachedSource === sourceRows) {
                            if ((switching && searchSwitch) || revealAfterSearch) Qt.callLater(restoreSelection);
                            else resettingScope = false;
                            return;
                        }
                        const previousIds = new Set();
                        for (let i = 0; i < displayedRows.count; ++i)
                            previousIds.add(displayedRows.get(i).messageId);
                        const incomingCount = sourceRows.filter(row => !previousIds.has(row.id)).length;
                        // Shared-record updates must not rebuild an unchanged membership list.
                        if (modelScope === scope && displayedRows.count === sourceRows.length
                                && sourceRows.every((row, index) => displayedRows.get(index).messageId === row.id)) {
                            departure.stop();
                            departing = [];
                            applyRows();
                            resettingScope = switching && searchSwitch;
                            if ((switching && searchSwitch) || revealAfterSearch) Qt.callLater(restoreSelection);
                            else resettingScope = false;
                            return;
                        }
                        if (modelScope !== scope || workspace.controller.ui.searching
                                || workspace.controller.inboxSyncsPending > 0 || incomingCount > 1) {
                            const scopeChanged = modelScope !== scope;
                            const offset = view.contentY - view.originY;
                            displayedScope = scope;
                            departure.stop();
                            departing = [];
                            resettingScope = true;
                            view.cancelFlick();
                            displayedRows.clear();
                            applyRows();
                            resettingScope = switching && searchSwitch;
                            view.forceLayout();
                            if (scopeChanged)
                                view.positionViewAtBeginning();
                            else
                                view.contentY = view.originY + Math.min(offset,
                                    Math.max(-view.topMargin, view.contentHeight - view.height + view.bottomMargin));
                            if ((switching && searchSwitch) || revealAfterSearch) Qt.callLater(restoreSelection);
                            else resettingScope = false;
                            return;
                        }
                        const ids = new Set(sourceRows.map(row => row.id));
                        const removed = [];
                        for (let i = 0; i < displayedRows.count; ++i) {
                            const id = displayedRows.get(i).messageId;
                            if (!ids.has(id))
                                removed.push(id);
                        }
                        if (removed.length && departure.interval > 0) {
                            if (JSON.stringify(removed) !== JSON.stringify(departing)) {
                                departing = removed;
                                departure.restart();
                            }
                        } else {
                            departure.stop();
                            departing = [];
                            applyRows();
                        }
                        if ((switching && searchSwitch) || revealAfterSearch) Qt.callLater(restoreSelection);
                            else resettingScope = false;
                    }

                    function applyRows() {
                        const ids = new Set(sourceRows.map(row => row.id));
                        for (let i = displayedRows.count - 1; i >= 0; --i) {
                            if (!ids.has(displayedRows.get(i).messageId))
                                displayedRows.remove(i);
                        }
                        const data = Object.create(null);
                        sourceRows.forEach(row => { data[row.id] = row; });
                        if (workspace.controller.ui.searching) { searchData = data; searchScope = scope; searchSource = sourceRows; }
                        else { mailboxData = data; mailboxScope = scope; mailboxSource = sourceRows; }
                        sourceRows.forEach((row, index) => {
                            const item = {messageId: row.id};
                            let previous = index;
                            while (previous < displayedRows.count && displayedRows.get(previous).messageId !== row.id)
                                ++previous;
                            if (previous === displayedRows.count)
                                displayedRows.insert(index, item);
                            else {
                                if (previous !== index)
                                    displayedRows.move(previous, index, 1);
                            }
                        });
                    }

                    Timer {
                        id: departure
                        interval: K.Kit.ms(workspace.t.motion.fadeFast.ms)
                        onTriggered: {
                            const view = mailList.view;
                            const offset = view.contentY - view.originY;
                            mailList.applyRows();
                            view.forceLayout();
                            const top = -view.topMargin;
                            const bottom = Math.max(top, view.contentHeight - view.height + view.bottomMargin);
                            view.contentY = view.originY + Math.max(top, Math.min(offset, bottom));
                            mailList.departing = [];
                        }
                    }
                    view.add: Transition {
                        enabled: !mailList.resettingScope && !workspace.controller.ui.searching
                        NumberAnimation {
                            property: "opacity"
                            from: 0
                            to: 1
                            duration: K.Kit.ms(workspace.t.motion.fade.ms)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: workspace.t.motion.fade.curve
                        }
                    }
                    view.displaced: Transition {
                        enabled: !mailList.resettingScope && !workspace.controller.ui.searching
                        NumberAnimation {
                            properties: "x,y"
                            duration: K.Kit.ms(K.Kit.motion("arrive").ms)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: K.Kit.motion("arrive").curve
                        }
                    }
                    onActivated: i => {
                        const id = displayedRows.get(i)?.messageId;
                        if (id && !departing.includes(id))
                            workspace.openMessage(id);
                    }
                    onCursorChanged: {
                        if (!resettingScope && !restoringSelection && displayedScope === scope && cursor >= 0 && cursor < displayedRows.count) {
                            const id = displayedRows.get(cursor).messageId;
                            if (!departing.includes(id))
                                Qt.callLater(() => {
                                    if (!resettingScope && !restoringSelection && displayedScope === scope && displayedRows.get(cursor)?.messageId === id)
                                        workspace.openMessage(id);
                                });
                        }
                    }
                    delegate: Column {
                        id: messageRow
                        required property int index
                        required property string messageId
                        width: mailList.rowWidth
                        height: implicitHeight
                        MessagePreview {
                            id: preview
                            property var lastRow
                            readonly property var liveRow: mailList.displayedData[messageRow.messageId]
                                ?? mailList.mailboxData[messageRow.messageId] ?? mailList.searchData[messageRow.messageId]
                            onLiveRowChanged: if (liveRow) lastRow = liveRow
                            modelData: liveRow ?? lastRow
                            opacity: mailList.departing.includes(messageRow.messageId) ? 0 : 1
                            enabled: opacity === 1
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: departure.interval
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: workspace.t.motion.fade.curve
                                }
                            }

                            controller: workspace.controller
                            width: mailList.rowWidth
                            ring: mailList.ringAt(messageRow.index)
                            onRowClicked: modifiers => mailList.clickAt(messageRow.index, modifiers)
                            onMessageRequested: messageId => workspace.openMessage(messageId)
                            onContextRequestedForMessage: (messageId, position) => {
                                workspace.controller.act("select", {
                                    id: messageId
                                });
                                messageMenu.openAt(preview, position.x, position.y);
                            }
                        }
                    }
                }
            }

        }
        Item {
            id: reading
            readonly property real statusTop: workspace.t.height.header + workspace.t.space.xxl
            objectName: "readerPane"
            HoverHandler { onHoveredChanged: if (hovered) workspace.usedPane = reading }
            PointHandler { onActiveChanged: if (active) workspace.usedPane = reading }
            visible: !workspace.compact || workspace.compactReading
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: workspace.compact ? 0 : workspace.readerMinimum
            Layout.preferredWidth: workspace.t.width.list
            Reader {
                id: reader
                objectName: "threadReader"
                visible: !!workspace.controller.selected || ["draft", "compose"].includes(workspace.controller.ui.view)
                anchors.fill: parent
                controller: workspace.controller
                compact: workspace.compact
                enabled: !readerSnapshot.visible
                layer.enabled: readerSnapshot.visible
                onBackRequested: workspace.compactReading = false
                attachmentDialogOpen: files.visible
                onAttachRequested: files.open()
            }
            Image {
                id: readerSnapshot
                objectName: "threadTransitionSnapshot"
                anchors.fill: reader
                visible: source.toString() !== ""
                property var capture: null
                function clear() {
                    settle.stop();
                    crossfade.stop();
                    opacity = 1;
                    reader.opacity = 1;
                    source = "";
                    capture = null;
                }
                onStatusChanged: {
                    if (status === Image.Error)
                        clear();
                    else if (status === Image.Ready)
                        Qt.callLater(reveal);
                }
                function reveal() {
                    if (status !== Image.Ready || crossfade.running
                            || reader.threadLayoutPending || reader.editorRevealPending)
                        return;
                    settle.restart();
                }
                Timer {
                    id: settle
                    interval: 32
                    onTriggered: {
                        if (readerSnapshot.status === Image.Ready && !reader.threadLayoutPending
                                && !reader.editorRevealPending && !crossfade.running)
                            crossfade.start();
                    }
                }
                Connections {
                    target: reader
                    function onThreadLayoutPendingChanged() { Qt.callLater(readerSnapshot.reveal); }
                    function onEditorRevealPendingChanged() { Qt.callLater(readerSnapshot.reveal); }
                }
                ParallelAnimation {
                    id: crossfade
                    NumberAnimation {
                        target: reader
                        property: "opacity"
                        to: 1
                        duration: K.Kit.ms(workspace.t.motion.fade.ms)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: workspace.t.motion.fade.curve
                    }
                    NumberAnimation {
                        target: readerSnapshot
                        property: "opacity"
                        to: 0
                        duration: K.Kit.ms(workspace.t.motion.fade.ms)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: workspace.t.motion.fade.curve
                    }
                    onFinished: readerSnapshot.clear()
                }
            }
            K.PageState {
                visible: !reader.visible
                    && !(workspace.controller.selectedRow && workspace.controller.threadQuery.loading)
                x: reader.textX
                y: reading.statusTop
                maxWidth: reader.textWidth
                text: qsTr("Choose a message to read.")
                action: workspace.compact ? qsTr("Back to %1").arg(Labels.display(workspace.controller.ui.folder)) : ""
                onActivated: workspace.compactReading = false
            }
        }
    }
    GrammaSettings {
        visible: !workspace.waitingForStartupAccounts && workspace.controller.ui.view === "settings"
        anchors.fill: parent
        controller: workspace.controller
        googleReconnectPending: accountSetup.oauthProvider === "Google"
        googleReconnectError: accountSetup.googleFailure
        onGoogleReconnectRequested: accountSetup.beginOAuth("Google")
        onGoogleReconnectCanceled: accountSetup.cancelSignIn()
    }
    AccountSetup {
        id: accountSetup
        anchors.fill: parent
        visible: !workspace.waitingForStartupAccounts && workspace.selectingProvider
            && (!workspace.firstImport || workspace.managingImport)
        controller: workspace.controller
    }
    K.PageState {
        objectName: "startupAccountError"
        anchors.centerIn: parent
        visible: workspace.waitingForStartupAccounts && !workspace.controller.loadingAccounts
        maxWidth: Math.max(0, Math.min(workspace.t.width.panel, workspace.width - 2 * workspace.t.space.xl))
        failure: true
        text: qsTr("Could not check your mail accounts.")
        action: qsTr("Try again")
        onActivated: workspace.controller.requestAccounts()
    }
    Column {
        id: mailProgress
        visible: workspace.firstImport && !workspace.managingImport && workspace.controller.ui.view !== "settings"
        objectName: "firstMailImport"
        anchors.centerIn: parent
        width: Math.max(0, Math.min(workspace.t.width.panel, parent.width - 2 * workspace.t.space.xl))
        spacing: workspace.t.space.l
        readonly property int completed: workspace.controller.displayedImportDownloaded
        readonly property int total: workspace.controller.importTotal
        Headline {
            width: parent.width
            text: qsTr("Importing the past year’s mail…")
        }
        K.TacitText {
            width: parent.width
            wrapMode: Text.Wrap
            ink: "sec"
            id: importDetail
            objectName: "mailProgressDetail"
            height: Math.max(implicitHeight, 2 * importDetailMetrics.height)
            FontMetrics {
                id: importDetailMetrics
                font: importDetail.font
            }
            text: workspace.controller.firstImportInterrupted
                    ? (workspace.controller.syncStatusByAccount[workspace.controller.firstImportAccount]?.signInAgain
                        && workspace.controller.accounts.find(account => account.id === workspace.controller.firstImportAccount)?.signIn === "google"
                        ? qsTr("Sign in to Google again to continue importing mail.")
                        : qsTr("Mail import paused. Tacit will retry automatically."))
                : workspace.controller.waitingForImportedInbox ? qsTr("Opening your inbox…")
                : mailProgress.total < 0 ? workspace.controller.importPreparationText
                : workspace.controller.importPreparation === 10
                    ? qsTr("%L1 of %L2 messages downloaded. Checking for mailbox changes…")
                        .arg(mailProgress.completed).arg(mailProgress.total)
                : workspace.controller.importPreparation === 11 && workspace.controller.importBatchWaitSeconds > 0
                    ? qsTr("%L1 of %L2 messages downloaded. Waiting for the next batch · %L3 s")
                        .arg(mailProgress.completed).arg(mailProgress.total).arg(workspace.controller.importBatchWaitSeconds)
                : mailProgress.completed === mailProgress.total ? qsTr("Saving your mail…")
                : qsTr("%L1 of %L2 messages downloaded.")
                    .arg(mailProgress.completed).arg(mailProgress.total)
        }
        K.Progress {
            width: parent.width
            // While the import is paused the bar keeps its room, so the column does not move when it stops and goes on.
            opacity: workspace.controller.firstImportInterrupted ? 0 : 1
            Accessible.ignored: opacity === 0
            visible: !workspace.controller.waitingForImportedInbox
                && workspace.controller.importPreparation !== 3
                && (mailProgress.total < 0 || mailProgress.completed < mailProgress.total
                    || workspace.controller.importPreparation === 10)
            label: qsTr("Importing mail")
            going: mailProgress.total < 0 || workspace.controller.importPreparation === 10
            value: mailProgress.total > 0 ? mailProgress.completed / mailProgress.total : 0
        }
        K.TacitText {
            width: parent.width
            wrapMode: Text.Wrap
            ink: "sec"
            objectName: "mailImportExplanation"
            readonly property string signIn: workspace.controller.accounts.find(
                account => account.id === workspace.controller.firstImportAccount)?.signIn ?? ""
            readonly property string older: signIn === "google"
                ? qsTr("Older mail will then be imported from %1 in the background.").arg("Google")
                : signIn === "fastmail"
                    ? qsTr("Older mail will then be imported from %1 in the background.").arg("Fastmail")
                    : qsTr("Older mail will then be imported from your mail provider in the background.")
            text: [qsTr("The past year’s mail is being imported so you can find and open it quickly. After that you can get started straight away."),
                    older,
                    workspace.controller.importMailboxTotal > 0
                        ? qsTr("You have %Ln message(s).", "", workspace.controller.importMailboxTotal) : ""]
                .filter(sentence => sentence).join(" ")
        }
        Item {
            width: parent.width
            implicitHeight: retrySettings.implicitHeight
            Row {
                id: providerWait
                objectName: "waitingForMailProvider"
                visible: !workspace.controller.firstImportInterrupted
                    && !workspace.controller.waitingForImportedInbox
                    && !!workspace.controller.waitingForMailProvider[workspace.controller.firstImportAccount]
                spacing: workspace.t.space.s
                K.TacitText {
                    anchors.verticalCenter: parent.verticalCenter
                    ink: "sec"
                    text: qsTr("Waiting for your mail provider…")
                }
                K.Progress {
                    anchors.verticalCenter: parent.verticalCenter
                    width: workspace.t.space.xl
                    label: qsTr("Waiting for your mail provider")
                    going: providerWait.visible
                }
            }
            GrammaAction {
                id: retrySettings
                visible: workspace.firstImport && workspace.controller.firstImportInterrupted
                text: qsTr("Account settings")
                onActivated: workspace.controller.act("settings")
            }
        }
    }
    GrammaMenu {
        id: folderPicker
        items: workspace.controller.mailFolders.map(v => ({
                    label: Labels.display(v),
                    folder: v
                })).concat([
            {
                rule: true
            }
        ], workspace.controller.connectedAccounts.map(a => ({
                    label: a.name + " · " + a.email,
                    folder: "Inbox",
                    account: a.name
                })), [
            {
                rule: true
            },
            {
                label: qsTr("Add account"),
                action: "setup"
            },
            {
                label: qsTr("Settings"),
                action: "settings"
            }
        ])
        onPicked: i => {
            const entry = items[i];
            if (entry.action)
                workspace.controller.act(entry.action);
            else
                workspace.controller.act("folder", {
                    folder: entry.folder,
                    account: entry.account
                });
            workspace.compactReading = false;
        }
    }
    GrammaMenu {
        id: messageMenu
        objectName: "messageMenu"
        readonly property bool inTrash: workspace.controller.selected?.folder === "Trash"
        items: inTrash ? [
            {label: workspace.controller.wholeThreadTrashed ? qsTr("Restore thread") : qsTr("Restore deleted mail")}
        ] : [
            {
                label: qsTr("Reply"),
                detail: replyKey.nativeText
            },
            {
                label: qsTr("Reply all"),
                detail: replyAllKey.nativeText
            },
            {
                label: qsTr("Forward"),
                detail: forwardKey.nativeText
            },
            {
                label: qsTr("Mark unread")
            },
            {
                label: qsTr("Star")
            },
            {
                label: qsTr("Archive")
            },
            {
                label: qsTr("Move to Spam"),
                available: workspace.controller.selected?.folder === "Inbox"
            },
            {
                label: qsTr("Move to Trash"),
                risk: true,
                // the key a keyboard calls Delete: Backspace on a Mac's
                detail: (Qt.platform.os === "osx" ? backspaceKey : trashKey).nativeText
            }
        ].map((item, index) => Object.assign({originalIndex: index}, item)).filter(item => item.available !== false)
        onPicked: index => {
            const i = inTrash ? index : items[index].originalIndex;
            if (inTrash) {
                if (i === 0)
                    workspace.controller.act("restoreTrash");
                return;
            }
            if (i < 3)
                workspace.controller.reply(["Reply", "Reply all", "Forward"][i], false);
            else if (i === 3)
                workspace.controller.act("unread", {
                    value: true
                });
            else if (i === 4)
                workspace.controller.act("star");
            else
                workspace.controller.act("move", {
                    folder: i === 5 ? "Archive" : i === 6 ? "Spam" : "Trash"
                });
        }
    }
    // The column last used, by pointer, touch or keyboard: a notice stands at the foot of the column its action was
    // taken in, centred on it, not on the window.
    property Item usedPane: reading
    readonly property Item focusPane: {
        const item = Window.activeFocusItem;
        return !item ? null : isInside(item, inbox) ? inbox : isInside(item, reading) ? reading : null;
    }
    function isInside(item, pane) {
        for (let at = item; at; at = at.parent)
            if (at === pane)
                return true;
        return false;
    }
    onFocusPaneChanged: if (focusPane) usedPane = focusPane
    Item {
        id: noticeColumn
        objectName: "noticeColumn"
        // Fixed when the notice shows, so it does not move under the pointer while it is up.
        property Item pane: reading
        readonly property Item shownPane: pane?.visible ? pane : inbox.visible && !reading.visible ? inbox : reading
        x: shownPane.x          // the panes' row fills the workspace
        width: shownPane.width
        height: workspace.height
    K.Notice {
        id: notice
        objectName: "mailNotice"
        onActivated: workspace.controller.act("undo")
        onClosed: {
            // Undo was not pressed while it was offered: unsubscribing goes ahead.
            workspace.controller.commitUnsubscribe?.();
            if (workspace.noticeText === text)
                workspace.controller.act("clearNotice");
        }
    }
    }
    Connections {
        target: workspace.controller

        function onDataChanged() {
            if (workspace.controller.ui.notice && workspace.noticeText !== notice.text) {
                noticeColumn.pane = workspace.usedPane;
                notice.show(workspace.noticeText, (workspace.controller.ui.undo || workspace.controller.undoAvailable
                    || workspace.controller.conversationUndoToken || workspace.controller.pendingUnsubscribe) ? qsTr("Undo") : "");
            }
        }
    }
}
