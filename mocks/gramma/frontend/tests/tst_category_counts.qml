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
        name: "CategoryCounts"
        when: windowShown

        function init() {
            session.data = Store.emptyMailbox();
            client.accountsLoaded([{id: "gmail", email: "mail@gmail.example", sign_in: "google", at_provider: true,
                categories: ["personal", "promotions", "social", "updates"]}], true);
            session.railQuery.messages = [
                {account_id: "gmail", mailbox: "Inbox", unread: 48, total: 442},
                {account_id: "gmail", mailbox: "Inbox", category: "personal", unread: 5, total: 120},
                {account_id: "gmail", mailbox: "Inbox", category: "promotions", unread: 40, total: 300},
                {account_id: "gmail", mailbox: "Archive", unread: 1, total: 900}
            ];
            session.railQuery.displayedKey = "counts";
        }

        // The numbers above the list are the chosen category's; the rail keeps counting the whole inbox.
        function test_captionCountsTheChosenCategory() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            session.act("folder", {folder: "Inbox", account: "All accounts"});
            compare(session.activeCategory, "personal");
            const caption = findChild(workspace, "mailboxCaption");
            compare(caption.text, "5 unread · 120 total");
            session.act("category", {value: "promotions"});
            compare(caption.text, "40 unread · 300 total");
            compare(session.count("Inbox", "All accounts"), 48);
            compare(session.count("Inbox", "gmail", false), 442);
            compare(session.count("Archive", "All accounts", false, "promotions"), 900);
            session.act("category", {value: "social"});
            compare(caption.text, "0 unread · 0 total");
        }

        // A chosen category opens by its own name, not as the inbox.
        function test_openingNamesTheChosenCategory() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            session.act("folder", {folder: "Inbox", account: "All accounts"});
            client.enabled = true;
            session.act("category", {value: "promotions"});
            session.folderQuery.refresh();
            verify(session.folderQuery.loading);
            compare(findChild(workspace, "mailboxCaption").text, "Opening Promotions…");
        }
    }
}
