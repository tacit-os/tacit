import QtQuick
import QtTest
import ".." as Mail
import "../mail-store.js" as Store
import "fixtures/mailbox-responses.js" as Queries

Item {
    id: fixture
    width: 1000
    height: 720

    QtObject {
        id: client
        property bool enabled: false
        property int mailboxRequests: 0
        property int threadRequests: 0
        property string imageConsentMessage: ""
        property int lastPrefetchTicket: 0
        property string lastSyncAccount: ""
        signal accountsLoaded(var accounts, bool ok)
        signal internetAccountRemovalProgress(string account, int removed, int total)
        signal internetAccountDisconnected(string account, bool removed, bool ok)
        signal internetAccountConnected(bool ok, string error, string account)
        signal inboxImportProgress(string account, int downloaded, int total)
        signal inboxSyncFinished(string account, bool ok)
        signal accountSyncStatus(string account, var result, bool ok)
        signal messageImagesAllowed(string messageId, bool ok)
        signal imagePolicyLoaded(string messageId, int revision, var result, bool ok)
        signal imagePoliciesChanged()
        signal threadPrefetched(int ticket, var messages, bool ok)
        signal threadPrefetchImagesLoaded(int ticket, var messages)
        signal threadLoaded(int revision, var messages, bool ok)
        signal mailboxInvalidated()
        signal mailboxFirstPage(int revision, var messages)
        signal mailboxLoaded(int revision, var messages, bool ok)
        signal draftsLoaded(int revision, var messages, bool ok)
        signal searched(int revision, var messages, bool ok)
        signal draftSaved(string localId, string remoteId)
        signal outboxChanged(var job)
        signal sendRejected(string draftId)
        signal failed()
        property var retried: []
        property var undone: []
        function retrySend(id) { retried = retried.concat([id]); }
        function undoSend(id) { undone = undone.concat([id]); }
        property var refreshed: []
        function refreshOutboxJob(id) { refreshed = refreshed.concat([id]); }
        property int accountLoads: 0
        function disconnectInternetAccount(id, remove) {}
        function loadAccounts() { ++accountLoads; }
        property int googleConnectRequests: 0
        function connectGoogleAccount() { ++googleConnectRequests; }
        function cancelGoogleAccount() {}
        function allowMessageImages(id) { imageConsentMessage = id; }
        function imagePolicy(id, policy, revision) {}
        function replyMailbox(revision, messages, ok) {
            mailboxLoaded(revision, revision < 0 ? messages : messages, ok);
        }
        function replyFirstPage(revision, messages) { mailboxFirstPage(revision, messages); }
        function replySearch(revision, messages, ok) { searched(revision, messages, ok); }
        function loadMailboxCounts(revision) {}
        function loadMailboxView(account, folder, filter, sort, revision) {
            if (folder)
                ++mailboxRequests;
        }
        function loadDrafts(account, revision) {}
        property bool savesDrafts: false
        property var saved: ({})
        property var sent: []
        function saveDraft(localId, remoteId, draft) {
            if (!savesDrafts)
                return;
            saved = draft;
            Qt.callLater(() => draftSaved(localId, "message-a"));
        }
        function sendDraft(id, undoSeconds) { sent = sent.concat([[id, undoSeconds]]); }
        function loadThread(account, conversation, revision) { ++threadRequests; }
        function prefetchThread(account, conversation, ticket) { lastPrefetchTicket = ticket; }
        function search(query, revision) {}
        function syncInbox(account) {
            lastSyncAccount = account;
            return true;
        }
    }

    Mail.WorkspaceSession {
        id: session
        mailboxClient: client
    }

    Component {
        id: workspaceComponent
        Mail.Workspace {
            anchors.fill: parent
            controller: session
        }
    }

    TestCase {
        name: "Outbox"
        when: windowShown

        function init() {
            client.retried = [];
            client.undone = [];
            client.refreshed = [];
            client.savesDrafts = false;
            client.sent = [];
            session.data = Store.emptyMailbox();
            session.outbox = ({});
            session.editingOutboxMessage = "";
            client.accountsLoaded([{id: "work", email: "me@example.test", name: "Work", at_provider: true}], true);
        }

        function job(id, state, extra) {
            return Object.assign({id: id, message_id: "message-" + id, state: state, attempts: 1,
                message: {account_id: "work", subject: "Plans " + id, to: ["friend@example.test"], preview: "See you"}}, extra || {});
        }

        function test_outboxStandsInTheFoldersOnlyWhileMailWaits() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            verify(session.mailFolders.indexOf("Outbox") < 0);
            client.outboxChanged(job("a", "failed", {last_error: "Server said no"}));
            compare(session.mailFolders, ["Inbox", "Starred", "Drafts", "Outbox", "Sent", "Archive", "Spam", "Trash"]);
            compare(session.count("Outbox", "All accounts"), 1);
            compare(session.count("Outbox", "other"), 0);
            session.act("folder", {folder: "Outbox", account: "All accounts"});
            const list = findChild(workspace, "outboxList");
            verify(list.visible);
            verify(!findChild(workspace, "messageList").visible);
            tryCompare(list, "count", 1);
            client.outboxChanged(job("a", "sent"));
            verify(session.mailFolders.indexOf("Outbox") < 0);
            tryVerify(() => session.ui.folder === "Sent");
        }

        function test_mailWaitingForAConnectionGoesByItself() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.outboxChanged(job("a", "failed", {retry_at: Date.now() - 1000, last_error: "dial tcp: network is unreachable"}));
            compare(session.ui.notice, "No connection. The message will go once there is one.");
            session.act("clearNotice");
            session.act("folder", {folder: "Outbox", account: "All accounts"});
            const list = findChild(workspace, "outboxList");
            tryVerify(() => list.height > 0 && list.count === 1);
            const waiting = findChild(list, "outbox-a");
            compare(findChild(waiting, "outboxStatus").text, "Waiting for a connection. It will go by itself.");
            verify(findChild(waiting, "outboxSendAgain").visible);
            // Once its time has come, the app asks how it stands; a second try that fails again says nothing new.
            tryCompare(client, "refreshed", ["a"], 7000);
            client.outboxChanged(job("a", "queued", {attempts: 2}));
            client.outboxChanged(job("a", "failed", {attempts: 2, retry_at: Date.now() + 30000}));
            compare(session.ui.notice, "");
            client.outboxChanged(job("a", "sent", {attempts: 3}));
            compare(session.ui.notice, "Message sent.");
        }

        function test_newMailCanBeTakenBackWhileItWaits() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.savesDrafts = true;
            const html = "<p>See <strong>you</strong></p>";
            session.act("new");
            session.act("draft", {account: "Work", backendAccount: "work", to: "friend@example.test",
                subject: "Plans", body: "See you", bodyHtml: html});
            verify(session.canSend);
            session.act("send");
            tryVerify(() => client.sent.length === 1);
            compare(client.sent[0], ["message-a", session.settings.undoSeconds]);
            compare(client.saved.body_html, html);
            client.outboxChanged(job("a", "queued", {undo_until: Date.now() + 10000}));
            compare(session.ui.view, "read");
            compare(session.ui.notice, "Sending soon");
            verify(session.undoAvailable);
            session.act("undo");
            compare(client.undone, ["a"]);
            client.outboxChanged(job("a", "cancelled"));
            verify(!session.undoAvailable);
            compare(session.ui.notice, "Sending cancelled. Draft restored.");
            client.draftsLoaded(session.draftQuery.revision, [{id: "message-a", account_id: "work", conversation_id: "",
                mailbox: "Drafts", subject: "Plans", to: [{email: "friend@example.test"}], body_text: "See you",
                body_html: html}], true);
            tryVerify(() => session.data.drafts.some(draft => draft.backendId === "message-a" && draft.bodyHtml === html));
        }

        function test_undoEndsOnceMailIsOnItsWay() {
            client.outboxChanged(job("a", "queued", {undo_until: Date.now() - 1}));
            verify(!session.undoAvailable);
            client.outboxChanged(job("b", "sending", {undo_until: Date.now() + 10000}));
            verify(!session.undoAvailable);
            session.act("undo");
            compare(client.undone, []);
        }

        function test_stoppedMailCanBeSentAgainOrChanged() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.outboxChanged(job("a", "failed"));
            client.outboxChanged(job("b", "uncertain"));
            client.outboxChanged(job("c", "sending"));
            session.act("folder", {folder: "Outbox", account: "All accounts"});
            const list = findChild(workspace, "outboxList");
            tryCompare(list, "count", 3);
            tryVerify(() => list.height > 0 && list.width > 0);
            const failed = findChild(list, "outbox-a");
            const unsure = findChild(list, "outbox-b");
            const sending = findChild(list, "outbox-c");
            verify(findChild(failed, "outboxSendAgain").visible);
            verify(!findChild(sending, "outboxSendAgain").visible);
            verify(findChild(unsure, "outboxStatus").text.indexOf("Check Sent") >= 0);
            findChild(failed, "outboxSendAgain").activated();
            compare(client.retried, ["a"]);
            findChild(unsure, "outboxEdit").activated();
            compare(client.undone, ["b"]);
            compare(session.editingOutboxMessage, "message-b");
            // Back in Drafts, the message opens to be changed.
            client.outboxChanged(job("b", "cancelled"));
            client.draftsLoaded(session.draftQuery.revision, [{id: "message-b", account_id: "work", conversation_id: "",
                mailbox: "Drafts", subject: "Plans b", to: [{email: "friend@example.test"}], body_text: "See you"}], true);
            tryCompare(session, "editingOutboxMessage", "");
            compare(session.ui.draftId, "message-b");
            compare(session.ui.view, "compose");
        }
    }
}
