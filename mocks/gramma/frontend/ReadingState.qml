import QtQuick
import QtCore
import "mail-store.js" as Store

QtObject {
    id: reader

    required property var data
    property var client: null
    property var visibleRows: []
    property var messageExpansion: ({})
    property var threadScrollPositions: new Map()
    property var quotedHistoryExpansion: ({})
    property var approvedRemoteImages: ({})
    // The workspace owns the visual cache; reading-state invalidation controls its contents.
    property var htmlCache: null
    onClientChanged: approvedRemoteImages = ({})

    property Settings preferences: Settings {
        // writableLocation is already a file URL.
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation)
            + "/tacit/gramma-reading.ini"
        property int bodyWeight: 450
        property string bodyInk: "smart"
        property string htmlBackground: "none"
    }
    readonly property int bodyWeight: [300, 350, 400, 450, 500, 550, 600].includes(preferences.bodyWeight)
        ? preferences.bodyWeight : 450
    readonly property string bodyInk: ["main", "sec", "meta", "faint", "smart"].includes(preferences.bodyInk)
        ? preferences.bodyInk : "smart"
    readonly property string htmlBackground: ["none", "primary", "overlay", "auto"].includes(preferences.htmlBackground)
        ? preferences.htmlBackground : "none"

    function setQuotedHistoryExpanded(messageId, expanded) {
        if (!messageId || !!quotedHistoryExpansion[messageId] === expanded) return;
        const updated = Object.assign({}, quotedHistoryExpansion);
        if (expanded) updated[messageId] = true;
        else delete updated[messageId];
        quotedHistoryExpansion = updated;
    }

    function setPreference(key, value) {
        if (key === "bodyWeight" && [300, 350, 400, 450, 500, 550, 600].includes(value))
            preferences.bodyWeight = value;
        if (key === "bodyInk" && ["main", "sec", "meta", "faint", "smart"].includes(value))
            preferences.bodyInk = value;
        if (key === "htmlBackground" && ["none", "primary", "overlay", "auto"].includes(value))
            preferences.htmlBackground = value;
    }
    function allowRemoteImages(messageId) {
        if (client) client.allowMessageImages(messageId);
        else approvedRemoteImages = Object.assign({}, approvedRemoteImages, {[messageId]: true});
    }
    function invalidate(ids) {
        htmlCache?.invalidate(ids);
        threadQuery.resetPrefetch(false);
    }

    readonly property var selectedRow: Store.current(data)
    property ThreadQuery threadQuery: ThreadQuery {
        client: reader.client
        prefetchRows: reader.visibleRows
        account: reader.selectedRow?.backendAccount ?? ""
        conversation: reader.selectedRow?.backendConversation ?? ""
        selectedId: reader.selectedRow?.id ?? ""
    }
    property var pendingSends: ({})
    readonly property var threadMessages: Store.mailboxRows(data.accounts, threadQuery.messages, pendingSends)
    readonly property var selected: {
        if (!selectedRow)
            return null;
        const current = threadMessages.find(message => message.id === selectedRow.id);
        if (!current) {
            if (data.ui.view === "read" && threadQuery.loading)
                return null;
            return threadQuery.key ? Object.assign({}, selectedRow, {bodyPreview: true}) : selectedRow;
        }
        return Object.assign({}, selectedRow, {
            body: current.body,
            bodyHtml: current.bodyHtml,
            bodyParts: current.bodyParts,
            remoteImages: current.remoteImages,
            remoteImagesAllowed: current.remoteImagesAllowed,
            to: current.to || selectedRow.to,
            cc: current.cc || selectedRow.cc,
            files: current.files,
            history: threadMessages.filter(message => message.id !== current.id
                && !(message.folder === "Trash" && message.trashOrigin === "Drafts")).map(message =>
                Object.assign({}, message, {date: [message.day, message.time].join(" "), expanded: false}))
        });
    }
    readonly property bool canReplyAll: Store.canReplyAll(selected, data.accounts)
    // Every mail of the conversation in view lies in Trash, so restoring it brings back the whole thread; while the
    // thread is still loading only the mail itself is known.
    readonly property bool wholeThreadTrashed: selected?.folder === "Trash"
        && (selected.history ?? []).every(message => message.folder === "Trash")
}
