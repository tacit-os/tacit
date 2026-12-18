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
        name: "FirstMailAccount"
        when: windowShown

        function init() {
            client.enabled = false;
            session.threadQuery.pending.clear();
            session.threadQuery.resetPrefetch();
            client.mailboxRequests = 0;
            client.threadRequests = 0;
            client.imageConsentMessage = "";
            client.lastPrefetchTicket = 0;
            client.lastSyncAccount = "";
            session.data = Store.emptyMailbox();
            session.hasLoadedAccounts = false;
            session.loadingAccounts = true;
            session.finishFirstImport();
            session.olderImports = ({});
            session.folderQuery.loading = false;
        }

        function test_loadImagesPersistsConsentInsteadOfAuthorizingFrontend() {
            session.allowRemoteImages("one-message");
            compare(client.imageConsentMessage, "one-message");
            verify(session.approvedRemoteImages["one-message"] !== true);
        }

        function test_mailboxCounterSurvivesPendingAndFailedCounts() {
            client.accountsLoaded([{id: "first", email: "returning@example.test", sign_in: "password", at_provider: true}], true);
            const entries = [];
            for (let i = 0; i < 6; ++i) entries.push({id: "count-" + i, account_id: "first",
                conversation_id: "count-thread-" + i, mailbox: "Inbox", from: {email: "sender@example.test"},
                subject: "Counter", body_text: "Local mail", unread: i < 3, date: "2026-11-16T12:00:00Z"});
            session.data = Queries.fromMailbox(session.data, entries);
            session.railQuery.displayedKey = "";
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const caption = findChild(workspace, "mailboxCaption");
            verify(caption);
            verify(caption.text.includes("3 unread"));
            verify(caption.text.includes("6 total"));
            session.railQuery.error = "Local counts unavailable";
            verify(caption.text.includes("6 total"));
            session.railQuery.messages = [{account_id: "first", mailbox: "Inbox", unread: 5, total: 12}];
            session.railQuery.displayedKey = "loaded-counts";
            tryVerify(() => caption.text.includes("5 unread") && caption.text.includes("12 total"));
            session.railQuery.loading = true;
            session.railQuery.error = "Refresh failed";
            verify(caption.text.includes("12 total"));
            session.railQuery.loading = false;
            session.railQuery.messages = [];
            session.railQuery.displayedKey = "";
        }

        // Removing an account takes it and its mail out of every view at once; the other account's mail stays, and an
        // account grammad is still clearing away does not come back.
        function test_removedAccountGoesAtOnce() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const first = {id: "first", email: "first@example.test", sign_in: "password", at_provider: true};
            const other = {id: "other", email: "other@example.test", sign_in: "password", at_provider: true};
            client.accountsLoaded([first, other], true);
            session.data = Queries.fromMailbox(session.data, ["first", "other"].map(account => ({id: "mail-" + account,
                account_id: account, conversation_id: "thread-" + account, mailbox: "Inbox",
                from: {email: "sender@example.test"}, subject: "Kept or removed", body_text: "Mail",
                date: "2026-11-16T12:00:00Z"})));
            session.act("settings");
            session.removeAccount("first");
            compare(session.accounts.map(account => account.id), ["other"]);
            const left = Object.values(session.data.records).map(row => row.backendAccount);
            verify(!left.includes("first"));
            verify(left.includes("other"));
            compare(session.ui.view, "settings");
            compare(findChild(workspace, "firstMailImport").visible, false);

            client.accountsLoaded([Object.assign({}, first, {state: "removing"}), other], true);
            compare(session.accounts.map(account => account.id), ["other"]);
            compare(session.ui.view, "settings");
        }

        function test_disconnectKeepingMail_data() {
            return [{tag: "last connected account", another: false},
                {tag: "another connected account", another: true}];
        }

        function test_disconnectKeepingMail(row) {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const google = findChild(workspace, "provider-Google");
            verify(google);
            const account = {id: "first", email: "first@example.test", sign_in: "password", at_provider: true};
            const other = {id: "other", email: "other@example.test", sign_in: "fastmail", at_provider: true, provider_signature: true};
            client.accountsLoaded(row.another ? [account, other] : [account], true);
            session.act("settings");
            client.internetAccountDisconnected(account.id, false, true);
            compare(google.visible, false);

            const retained = Object.assign({}, account, {state: "signed_out"});
            client.accountsLoaded(row.another ? [retained, other] : [retained], true);
            compare(google.visible, !row.another);
            compare(session.ui.view, row.another ? "settings" : "setup");
            compare(session.accounts[0].id, account.id);
            compare(session.accounts[0].state, "signed_out");
            if (row.another) {
                session.act("back");
                session.act("new");
                compare(session.draft.backendAccount, other.id);
            }
        }

        function test_confirmedEmptyOpensSetupWithoutMailbox() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const inbox = findChild(workspace, "inboxPane");
            const google = findChild(workspace, "provider-Google");
            verify(inbox && google);
            compare(inbox.visible, false);
            compare(google.visible, false);
            client.accountsLoaded([], true);
            compare(google.visible, true);
            compare(inbox.visible, false);
        }

        function test_failedLoadOffersRetryWithoutMailbox() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const errorPage = findChild(workspace, "startupAccountError");
            const inbox = findChild(workspace, "inboxPane");
            verify(errorPage && inbox);
            client.accountsLoaded([], false);
            compare(errorPage.visible, true);
            compare(inbox.visible, false);
            errorPage.activated();
            compare(errorPage.visible, false);
            compare(inbox.visible, false);
        }

        function test_retainedAccountOpensProviderSelection() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const inbox = findChild(workspace, "inboxPane");
            const google = findChild(workspace, "provider-Google");
            verify(inbox && google);
            verify(!inbox.visible && !google.visible);
            client.accountsLoaded([{id: "offline", email: "offline@example.test", sign_in: "password", at_provider: true, state: "signed_out"}], true);
            verify(!inbox.visible);
            verify(google.visible);
            compare(session.connectedAccounts.length, 0);
        }

        function test_googleSignInRequiredKeepsAccountVisible() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const account = {id: "google", email: "google@example.test", sign_in: "google", at_provider: true};
            client.accountsLoaded([account], true);
            client.accountSyncStatus(account.id, {sign_in_again: true}, false);
            verify(findChild(workspace, "inboxPane").visible);
            verify(!findChild(workspace, "provider-Google").visible);
            verify(session.syncStatusByAccount[account.id].signInAgain);
            compare(session.connectedAccounts.length, 1);
        }

        function test_disconnectedGoogleAccountCanSignInAgain() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const fastmail = {id: "fastmail", email: "mail@fastmail.com", sign_in: "fastmail", at_provider: true, provider_signature: true};
            const google = {id: "google", email: "mail@googlemail.com", sign_in: "google", at_provider: true, state: "signed_out"};
            client.accountsLoaded([fastmail, google], true);
            session.act("settings");
            const signIn = findChild(workspace, "googleSignInAgain");
            verify(signIn.visible);
            const previous = client.googleConnectRequests;
            signIn.activated();
            compare(client.googleConnectRequests, previous + 1);
            compare(session.ui.view, "settings");
            verify(!findChild(workspace, "provider-Google").visible);
            const cancel = findChild(workspace, "cancelGoogleReconnect");
            verify(cancel.visible);
            cancel.activated();
            verify(!cancel.visible);
            compare(session.ui.view, "settings");

            signIn.activated();
            client.internetAccountConnected(true, "", google.id);
            compare(session.ui.view, "settings");
            verify(!cancel.visible);
            verify(!findChild(workspace, "firstMailImport").visible);
        }

        function test_googleReconnectActionFollowsSignInStatus() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const account = {id: "google", email: "google@example.test", sign_in: "google", at_provider: true, categories: ["personal", "promotions", "social", "updates"]};
            client.accountsLoaded([account], true);
            session.act("settings");
            const signIn = findChild(workspace, "googleSignInAgain");
            verify(signIn);
            verify(!signIn.visible);
            verify(!findChild(workspace, "passwordReconnect-google"));

            client.accountSyncStatus(account.id, {}, false);
            verify(!signIn.visible);
            verify(!findChild(workspace, "passwordReconnect-google"));

            client.accountSyncStatus(account.id, {sign_in_again: true}, false);
            verify(signIn.visible);
            verify(!findChild(workspace, "passwordReconnect-google"));

            client.accountSyncStatus(account.id, {}, true);
            verify(!signIn.visible);
            verify(!findChild(workspace, "passwordReconnect-google"));
        }

        // A failed sync is retried without a word; only a refused password, or ten failures in a row, asks for the app
        // password again.
        function test_appPasswordIsAskedForOnlyWhenRefusedOrStalled() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const account = {id: "imap", email: "mail@example.test", sign_in: "password", at_provider: true};
            client.accountsLoaded([account], true);
            session.act("settings");
            const reconnect = () => findChild(workspace, "passwordReconnect-imap");

            client.accountSyncStatus(account.id, {}, false);
            verify(!reconnect() || !reconnect().visible);
            client.accountSyncStatus(account.id, {sign_in_again: true}, false);
            tryVerify(() => reconnect() && reconnect().visible);

            client.accountSyncStatus(account.id, {}, true);
            verify(!reconnect() || !reconnect().visible);
            for (let attempt = 1; attempt < 10; ++attempt)
                client.accountSyncStatus(account.id, {}, false);
            verify(!reconnect() || !reconnect().visible);
            client.accountSyncStatus(account.id, {}, false);
            tryVerify(() => reconnect() && reconnect().visible);
        }

        function test_unfinishedImportKeepsMailboxHiddenAfterRestart() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const inbox = findChild(workspace, "inboxPane");
            const progress = findChild(workspace, "firstMailImport");
            verify(inbox && progress);
            client.accountsLoaded([{id: "first", email: "resume@example.test",
                sign_in: "password", at_provider: true, import_pending: true}], true);
            compare(client.lastSyncAccount, "first");
            compare(session.firstImportAccount, "first");
            compare(inbox.visible, false);
            compare(progress.visible, true);
        }

        function test_failedImportKeepsMailboxHidden() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const inbox = findChild(workspace, "inboxPane");
            const progress = findChild(workspace, "firstMailImport");
            client.accountsLoaded([{id: "first", email: "new@example.test",
                sign_in: "google", at_provider: true, import_pending: true}], true);
            client.inboxSyncFinished("first", false);
            compare(session.firstImportInterrupted, true);
            compare(inbox.visible, false);
            compare(progress.visible, true);
            const detail = findChild(workspace, "mailProgressDetail");
            compare(detail.text, "Mail import paused. Tacit will retry automatically.");
            client.accountSyncStatus("first", {sign_in_again: true}, false);
            compare(detail.text, "Sign in to Google again to continue importing mail.");
            client.inboxImportProgress("first", 25, 100);
            compare(session.firstImportInterrupted, false);
        }

        function test_importNamesTheProviderAndTheWholeMailbox() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.accountsLoaded([{id: "first", email: "new@example.test",
                sign_in: "google", at_provider: true, import_pending: true}], true);
            const progress = findChild(workspace, "firstMailImport");
            verify(progress.visible);
            const explanation = findChild(workspace, "mailImportExplanation");
            verify(explanation.text.indexOf("imported from Google in the background.") >= 0);
            verify(explanation.text.indexOf("You have") < 0);
            client.inboxImportProgress("first", -6, 22956);
            client.inboxImportProgress("first", 36, 265);
            compare(findChild(workspace, "mailProgressDetail").text, "36 of 265 messages downloaded.");
            verify(explanation.text.indexOf("You have " + Number(22956).toLocaleString(Qt.locale(), "f", 0) + " message") >= 0);
            client.inboxImportProgress("other", -6, 5);
            compare(session.importMailboxTotal, 22956);
        }

        function test_retryKeepsProgressAndLayoutUntilNewMailArrives() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.accountsLoaded([{id: "first", email: "new@example.test",
                sign_in: "password", at_provider: true, import_pending: true}], true);
            const progress = findChild(workspace, "firstMailImport");
            const detail = findChild(workspace, "mailProgressDetail");
            client.inboxImportProgress("first", 25, 100);
            tryCompare(detail, "text", "25 of 100 messages downloaded.");
            wait(0);
            const previousY = progress.y;
            client.inboxSyncFinished("first", false);
            client.inboxImportProgress("first", -3, 0);
            client.inboxImportProgress("first", 25, 100);
            wait(0);
            compare(progress.y, previousY);
            compare(session.displayedImportDownloaded, 25);
            compare(session.importTotal, 100);
            compare(detail.text, "Mail import paused. Tacit will retry automatically.");
            client.inboxImportProgress("first", 26, 100);
            tryCompare(detail, "text", "26 of 100 messages downloaded.");
            compare(progress.y, previousY);
        }

        function test_waitingForProviderKeepsTheConfirmedCount() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.accountsLoaded([{id: "first", email: "new@example.test",
                sign_in: "password", at_provider: true, import_pending: true}], true);
            const hint = findChild(workspace, "waitingForMailProvider");
            verify(hint);
            client.inboxImportProgress("first", 25, 100);
            client.inboxImportProgress("first", -5, 1);
            verify(hint.visible);
            compare(session.displayedImportDownloaded, 25);
            compare(session.importTotal, 100);
            client.inboxImportProgress("first", 26, 100);
            verify(hint.visible);
            client.inboxImportProgress("first", -5, 0);
            verify(!hint.visible);
        }

        function test_completedAccountSyncsInBackground() {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true}], true);
            compare(session.firstImportAccount, "");
        }

        function test_importScreenShowsCurrentPreparationStep() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true, import_pending: true}], true);
            const detail = findChild(workspace, "mailProgressDetail");
            verify(detail);
            client.inboxImportProgress("first", -3, 1);
            compare(detail.text, "Connecting to your mail provider…");
            client.inboxImportProgress("first", -3, 4);
            compare(detail.text, "Checking the Inbox for mail from the past year…");
            client.inboxImportProgress("first", 1, 50);
            compare(detail.text, "1 of 50 messages downloaded.");
            client.inboxImportProgress("first", -3, 10);
            compare(detail.text, "1 of 50 messages downloaded. Checking for mailbox changes…");
            compare(session.importTotal, 50);
            client.inboxImportProgress("first", 2, 50);
            tryCompare(detail, "text", "2 of 50 messages downloaded.");
            client.inboxImportProgress("first", -3, 11);
            tryVerify(() => session.importBatchWaitSeconds >= 1);
            verify(detail.text.indexOf("Waiting for the next batch") >= 0);
            compare(session.displayedImportDownloaded, 2);
            client.inboxImportProgress("first", 5, 50);
            compare(session.displayedImportDownloaded, 2);
            tryCompare(detail, "text", "5 of 50 messages downloaded.");
        }

        function test_cleanGmailImportStartsForegroundForAnExistingAccount() {
            client.accountsLoaded([{id: "gmail", email: "returning@example.test",
                sign_in: "password", at_provider: true}], true);
            compare(session.firstImportAccount, "");
            client.inboxImportProgress("gmail", -4, 0);
            compare(session.firstImportAccount, "gmail");
            compare(session.importTotal, -1);
        }

        function test_recentImportOpensMailboxWhileOlderMailLoads() {
            session.showFirstImport("first");
            client.inboxImportProgress("first", 25, 25);
            compare(session.firstImportAccount, "first");
            client.inboxImportProgress("first", -2, 0);
            if (session.waitingForImportedInbox)
                client.replyMailbox(session.folderQuery.revision, [], true);
            compare(session.firstImportAccount, "");
            verify(session.loadingOlderMail);
            client.inboxImportProgress("first", 50, 100);
            compare(session.olderImportProgress.saved, 50);
            compare(session.olderImportProgress.total, 100);
            client.inboxSyncFinished("first", false);
            verify(session.olderImportProgress.interrupted);
            client.inboxImportProgress("first", 75, 100);
            verify(!session.olderImportProgress.interrupted);
            client.inboxSyncFinished("first", true);
            verify(!session.loadingOlderMail);
        }

        // A computer that slept can miss the event that the past year is in; asking the backend again opens the inbox.
        function test_missedRecentImportStillOpensMailbox() {
            const pending = {id: "first", email: "asleep@example.test", sign_in: "google", at_provider: true,
                import_pending: true};
            client.accountsLoaded([pending], true);
            compare(session.firstImportAccount, "first");
            client.inboxImportProgress("first", 25, 100);
            verify(session.checkFirstImportNow.running);

            client.accountLoads = 0;
            session.checkFirstImport();
            compare(client.accountLoads, 1);
            client.accountsLoaded([], false);
            compare(session.firstImportInterrupted, false, "A failed check does not pause the import");
            compare(session.firstImportAccount, "first");

            session.checkFirstImport();
            client.accountsLoaded([pending], true);
            compare(session.firstImportAccount, "first");

            session.checkFirstImport();
            client.accountsLoaded([Object.assign({}, pending, {recent_import_ready: true})], true);
            if (session.waitingForImportedInbox)
                client.replyMailbox(session.folderQuery.revision, [], true);
            compare(session.firstImportAccount, "");
            verify(session.loadingOlderMail);
            verify(!session.checkFirstImportNow.running);
        }

        function test_searchFooterShowsProgressAndSearchSortsNewerFirst() {
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true, import_pending: true, recent_import_ready: true}], true);
            session.act("search", {text: "fixture"});
            client.inboxImportProgress("first", 20, 80);
            const footer = findChild(workspace, "olderMailFooter");
            verify(footer);
            verify(footer.visible);
            compare(session.rows.length, 0);
            compare(footer.progress.saved, 20);
            const hits = [{id: "old", account_id: "first", date: "2017-01-01T00:00:00Z",
                from: {email: "tester@example.test"}, mailbox: "Archive", subject: "Fixture old"},
                {id: "recent", account_id: "first", date: "2025-01-01T00:00:00Z",
                    from: {email: "tester@example.test"}, mailbox: "Inbox", subject: "Fixture recent"}];
            client.replySearch(session.searchQuery.revision, [hits[1], hits[0]], true);
            compare(session.rows.map(row => row.id), ["recent", "old"]);
            client.inboxSyncFinished("first", true);
            verify(!footer.visible);
        }

        function test_restartDuringOlderImportOpensMailbox() {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true, import_pending: true, recent_import_ready: true}], true);
            compare(session.firstImportAccount, "");
            verify(session.loadingOlderMail);
        }

        function test_backgroundRefreshKeepsHtmlAndScrollPosition() {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true}], true);
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            const cached = {id: "cached", account_id: "first", mailbox: "Inbox",
                conversation_id: "thread", from: {email: "sender@example.test"},
                subject: "Long HTML", body_html: "<p>Already saved content</p>".repeat(120),
                date: "2026-11-16T12:00:00Z"};
            session.data = Queries.fromMailbox(session.data, [cached]);
            client.threadLoaded(session.threadQuery.revision, [cached], true);
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
            const browser = findChild(workspace, "liteHtmlDocument");
            const scroll = findChild(workspace, "readingScroll");
            tryVerify(() => scroll.contentHeight > scroll.height + 300);
            scroll.movementStarted();
            scroll.contentY = 240;
            wait(0);
            const position = scroll.contentY;
            const documentRevision = browser.layoutRevision;
            const messages = session.threadQuery.messages;

            for (let pulse = 0; pulse < 3; ++pulse) {
                client.mailboxInvalidated();
                verify(session.selected !== null);
                verify(!session.threadQuery.loading);
                client.threadLoaded(session.threadQuery.revision, [cached], true);
                wait(0);
                verify(session.threadQuery.messages === messages);
                compare(findChild(workspace, "liteHtmlDocument"), browser);
                compare(browser.layoutRevision, documentRevision);
                compare(scroll.contentY, position);
            }
            const changed = Object.assign({}, cached, {unread: true});
            session.threadQuery.refresh();
            client.threadLoaded(session.threadQuery.revision, [changed], true);
            verify(session.selected.unread === false);
            compare(browser.layoutRevision, documentRevision);
            compare(scroll.contentY, position);

            session.threadQuery.refresh();
            client.threadLoaded(session.threadQuery.revision, [], false);
            verify(session.selected !== null);
            compare(browser.layoutRevision, documentRevision);
            compare(scroll.contentY, position);
        }

        function test_backgroundRefreshKeepsResolvedInlineImages() {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true}], true);
            const cached = {id: "cached", account_id: "first", mailbox: "Inbox",
                conversation_id: "thread", from: {email: "sender@example.test"},
                subject: "Local image", body_html: '<img src="cid:picture">',
                attachments: [{id: "picture", filename: "picture.png", media_type: "image/png", size: 4}],
                date: "2026-11-16T12:00:00Z"};
            session.data = Queries.fromMailbox(session.data, [cached]);
            const uri = "gramma-image://mail/v1/messages/cached/attachments/picture";
            const hydrated = Object.assign({}, cached, {
                attachments: [Object.assign({}, cached.attachments[0], {inline: true, inlineSource: uri})]});
            client.threadLoaded(session.threadQuery.revision, [hydrated], true);
            const messages = session.threadQuery.messages;
            session.threadQuery.refresh();
            client.threadLoaded(session.threadQuery.revision, [hydrated], true);
            verify(session.threadQuery.messages === messages);
            session.threadQuery.refresh();
            client.threadLoaded(session.threadQuery.revision, [Object.assign({}, cached, {flagged: true})], true);
            verify(session.threadQuery.messages[0].flagged);
            compare(session.selected.bodyHtml, hydrated.body_html);
            compare(session.selected.files[0].inlineSource, uri);
        }

        function test_cachedHtmlWaitsForCompleteThread() {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true}], true);
            const workspace = createTemporaryObject(workspaceComponent, fixture);
            verify(workspace);
            const cached = {id: "cached", account_id: "first", mailbox: "Inbox",
                conversation_id: "thread", from: {email: "sender@example.test"},
                subject: "Cached HTML", body_html: "<p>Already saved</p>",
                date: "2026-11-16T12:00:00Z"};
            session.data = Queries.fromMailbox(session.data, [cached]);
            session.act("select", {id: "cached"});
            verify(session.threadQuery.loading);
            compare(session.selected, null);
            const older = Object.assign({}, cached, {id: "older", body_html: "<p>History</p>"});
            client.threadLoaded(session.threadQuery.revision, [older, cached], true);
            verify(!session.threadQuery.loading);
            compare(session.selected.history[0].id, "older");
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
        }

        function test_prefetchedThreadIsAvailableOnSelection_data() {
            return [{tag: "completed", finished: true}, {tag: "in flight", finished: false}];
        }

        function test_prefetchedThreadIsAvailableOnSelection(row) {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true}], true);
            const current = {id: "current", account_id: "first", mailbox: "Inbox",
                conversation_id: "current-thread", from: {email: "sender@example.test"},
                subject: "Current", date: "2026-11-16T12:00:00Z"};
            const next = Object.assign({}, current, {id: "next", conversation_id: "next-thread"});
            const history = Object.assign({}, next, {id: "history"});
            session.data = Queries.fromMailbox(session.data, [current, next]);
            session.act("select", {id: "current"});
            client.enabled = true;
            session.visibleMessageRows = session.rows;
            session.threadQuery.prefetch();
            verify(client.lastPrefetchTicket > 0);
            const ticket = client.lastPrefetchTicket;
            const requests = client.threadRequests;
            const hydrated = Object.assign({}, next, {body_html: "<img src='data:image/png;base64,AQ=='>",
                attachments: [{id: "picture", filename: "picture.png", media_type: "image/png",
                    inline: true, inlineSource: "data:image/png;base64,AQ=="}]});
            if (row.finished) {
                client.threadPrefetched(ticket, [history, next], true);
                client.threadPrefetchImagesLoaded(ticket, [history, hydrated]);
            }

            session.act("select", {id: "next"});
            compare(client.threadRequests, requests);
            if (!row.finished) {
                verify(session.threadQuery.loading);
                compare(session.selected, null);
                client.threadPrefetched(ticket, [history, next], true);
                compare(session.selected.history[0].id, "history");
                client.threadPrefetchImagesLoaded(ticket, [history, hydrated]);
            }
            verify(!session.threadQuery.loading);
            compare(session.selected.history[0].id, "history");
            compare(session.selected.bodyHtml, hydrated.body_html);
        }

        function test_backgroundSyncKeepsRecentThreadImmediatelyAvailable() {
            client.accountsLoaded([{id: "first", email: "returning@example.test", sign_in: "password", at_provider: true}], true);
            const first = {id: "first-mail", account_id: "first", mailbox: "Inbox", conversation_id: "first-thread",
                from: {email: "sender@example.test"}, subject: "First", body_text: "Full local body",
                date: "2026-11-16T12:00:00Z"};
            const second = Object.assign({}, first, {id: "second-mail", conversation_id: "second-thread"});
            session.data = Queries.fromMailbox(session.data, [first, second]);
            session.act("select", {id: first.id});
            client.threadLoaded(session.threadQuery.revision, [first], true);
            session.act("select", {id: second.id});
            client.threadLoaded(session.threadQuery.revision, [second], true);
            client.mailboxInvalidated();
            const requests = client.threadRequests;
            session.act("select", {id: first.id});
            verify(!session.threadQuery.loading);
            compare(session.selected.id, first.id);
            compare(session.selected.body, first.body_text);
            compare(client.threadRequests, requests + 1); // Refresh metadata without blanking the cached thread.
        }

        function test_cachedInboxOpensDuringFailingOlderImport() {
            client.accountsLoaded([{id: "first", email: "returning@example.test",
                sign_in: "password", at_provider: true, import_pending: true, recent_import_ready: true}], true);
            client.enabled = true;
            session.folderQuery.refresh();
            const revision = session.folderQuery.revision;

            session.folderQuery.refresh();
            session.folderQuery.refresh();
            client.accountSyncStatus("first", {}, false);
            client.inboxSyncFinished("first", false);
            compare(session.folderQuery.revision, revision);
            compare(client.mailboxRequests, 1);
            compare(session.rows.length, 0);

            const cached = {id: "cached", account_id: "first", mailbox: "Inbox",
                from: {email: "sender@example.test"}, subject: "Cached mail",
                date: "2026-11-16T12:00:00Z"};
            client.replyFirstPage(revision, [cached]);
            compare(session.rows.length, 1);
            compare(session.rows[0].id, "cached");
            verify(session.folderQuery.loading);

            const older = Object.assign({}, cached, {id: "older", date: "2026-11-15T12:00:00Z"});
            client.replyMailbox(revision, [cached, older], true);
            compare(session.rows.length, 2);
            compare(session.folderQuery.revision, revision + 1);
            compare(client.mailboxRequests, 2);
            client.replyFirstPage(revision + 1, [cached]);
            compare(session.rows.length, 2);
            client.replyMailbox(revision + 1, [], false);
            compare(session.rows.length, 2);
        }

        function test_firstImportWaitsForMatchingCompletion() {
            session.act("setup");
            client.internetAccountConnected(true, "", "first");
            compare(session.ui.view, "read");
            compare(session.firstImportAccount, "first");
            compare(session.importTotal, -1);
            client.inboxImportProgress("first", 25, 25);
            compare(session.importDownloaded, 25);
            compare(session.firstImportAccount, "first");
            client.inboxSyncFinished("other", true);
            compare(session.firstImportAccount, "first");
            session.folderQuery.loading = true;
            client.inboxSyncFinished("first", true);
            compare(session.firstImportAccount, "first");
            compare(session.waitingForImportedInbox, true);
            client.replyMailbox(session.folderQuery.revision, [], true);
            compare(session.firstImportAccount, "");
        }
    }
}
