import QtQuick
import QtTest
import ".." as Mail
import "../mail-store.js" as Store

// Removing an account from Settings: the one action an account has, asking first in its own words (naming the drafts
// only this computer holds), offered too while its sign-in has expired.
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
        signal disconnectSummaryLoaded(string id, var info, bool ok)
        property var choices: []
        function disconnectInternetAccount(id, remove) {
            choices.push([id, remove]);
            Qt.callLater(() => internetAccountDisconnected(id, remove, true));
        }
        property var askedSignatures: []
        function loadProviderSignature(id) { askedSignatures.push(id); }
        function loadDisconnectSummary(id) {
            Qt.callLater(() => disconnectSummaryLoaded(id, {drafts: 1, waiting: 0, uncertain: 0}, true));
        }
        function loadAccounts() {}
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
        function saveDraft(localId, remoteId, draft) {}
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
        name: "RemoveAccount"
        when: windowShown

        function init() {
            client.choices = [];
            session.data = Store.emptyMailbox();
            session.syncStatusByAccount = ({});
            session.askedSignatures = ({});
        }
        function settingsOf(item) {
            for (let at = item; at; at = at.parent)
                if (at.accountOpen !== undefined)
                    return at;
            return null;
        }

        function test_removeAsksFirstAndSaysWhatOnlyThisComputerHolds() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            client.accountsLoaded([{id: "imap", email: "mail@example.test", sign_in: "password", at_provider: true},
                {id: "other", email: "other@example.test", sign_in: "password", at_provider: true}], true);
            session.act("settings");
            const remove = findChild(workspace, "remove-imap");
            verify(remove);
            compare(remove.visible, false);
            settingsOf(remove).accountOpen = {imap: true};
            tryCompare(remove, "visible", true);
            tryCompare(remove, "unsent", 1);
            remove.press(false);
            verify(remove.asking);
            verify(remove.confirm.startsWith("Remove account, 1 draft"));
            compare(client.choices.length, 0);
            remove.press(false);
            compare(client.choices.length, 1);
            compare(client.choices[0][0], "imap");
            compare(client.choices[0][1], true);
            // The account is gone at once and Settings stays as it is, with the other account in it.
            compare(session.accounts.map(account => account.id), ["other"]);
            compare(session.ui.view, "settings");
            compare(findChild(workspace, "firstMailImport").visible, false);
        }

        function shown(root, text) {
            if (root.visible === false)
                return false;
            if (root.text === text)
                return true;
            for (const child of root.children ?? [])
                if (shown(child, text))
                    return true;
            return false;
        }

        // Gmail and Fastmail report no folders after a sync: nothing is missing there.
        function test_onlyImapAccountsMissFolders() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            client.accountsLoaded([{id: "gmail", email: "mail@gmail.example", sign_in: "google", at_provider: true, categories: ["personal", "promotions", "social", "updates"]},
                {id: "jmap", email: "mail@fastmail.example", sign_in: "fastmail", at_provider: true, provider_signature: true},
                {id: "imap", email: "mail@example.test", sign_in: "password", at_provider: true}], true);
            session.act("settings");
            client.accountSyncStatus("gmail", {synced_folders: {}}, true);
            client.accountSyncStatus("jmap", {synced_folders: {}}, true);
            wait(50);
            verify(!shown(workspace, "Folders not found"));
            client.accountSyncStatus("imap", {synced_folders: {Archive: "Archive", Sent: "Sent", Trash: "Trash"}}, true);
            tryVerify(() => shown(workspace, "Spam folder not found"));
        }

        // Each account says how much of its mail is on this computer, all folders together.
        function test_accountsSayHowMuchMailIsHere() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            client.accountsLoaded([{id: "gmail", email: "mail@gmail.example", sign_in: "google", at_provider: true, message_count: 1},
                {id: "imap", email: "mail@example.test", sign_in: "password", at_provider: true, message_count: 0}], true);
            session.act("settings");
            tryVerify(() => shown(workspace, "1 message on this computer"));
            verify(shown(workspace, "0 messages on this computer"));
        }

        // Only Fastmail (JMAP) tells its signature: only it is asked; the others say so above their field.
        function test_onlyProvidersThatTellTheirSignatureAreAsked() {
            client.askedSignatures = [];
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            client.accountsLoaded([{id: "gmail", email: "mail@gmail.example", sign_in: "google", at_provider: true, categories: ["personal", "promotions", "social", "updates"]},
                {id: "jmap", email: "mail@fastmail.example", sign_in: "fastmail", at_provider: true, provider_signature: true},
                {id: "imap", email: "mail@example.test", sign_in: "password", at_provider: true}], true);
            compare(client.askedSignatures, ["jmap"]);
            session.act("settings");
            compare(client.askedSignatures, ["jmap", "jmap"]);
            compare(findChild(workspace, "signature-jmap").parent.fromProvider, true);
            compare(findChild(workspace, "signature-gmail").parent.fromProvider, false);
            compare(findChild(workspace, "signature-imap").parent.fromProvider, false);
        }

        function test_removeStandsBesideAnExpiredSignIn() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            client.accountsLoaded([{id: "imap", email: "mail@example.test", sign_in: "password", at_provider: true},
                {id: "other", email: "other@example.test", sign_in: "password", at_provider: true}], true);
            session.act("settings");
            client.accountSyncStatus("imap", {sign_in_again: true}, false);
            const reconnect = findChild(workspace, "passwordReconnect-imap");
            tryVerify(() => reconnect && reconnect.visible);
            tryCompare(findChild(workspace, "remove-imap"), "visible", true);
        }
    }
}
