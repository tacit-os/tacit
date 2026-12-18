import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail
import "../mail-store.js" as Store

Item {
    id: fixture
    width: 1720; height: 972
    Mail.WorkspaceSession { id: session }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }
    QtObject {
        id: client
        property bool enabled: false
        property var calls: []
        signal mailboxFirstPage(int revision, var messages)
        signal mailboxLoaded(int revision, var messages, bool ok)
        signal failed()
        function loadMailboxView(account, folder, filter, sort, revision, selected, category) {
            calls = calls.concat([{revision, category}]);
        }
    }
    Component { id: queryFactory; Mail.MailboxQuery {} }
    TestCase {
        name: "GmailCategories"
        when: windowShown
        function init() {
            fixture.width = 1720;
            K.Kit.reducedMotion = true;
            const data = Store.emptyMailbox();
            data.accounts = [{id: "gmail", name: "Gmail", email: "user@gmail.test", categories: ["personal", "promotions", "social", "updates"]}, {id: "plain", name: "Plain", email: "user@plain.test"}];
            data.ui.account = "gmail";
            session.data = data;
            client.enabled = false; client.calls = [];
            wait(0);
        }
        function control(name) { const item = findChild(workspace, name); verify(!!item); return item; }
        function test_visibilityAndPlacement() {
            const bar = control("categoryBar");
            verify(bar.visible);
            compare(control("categoryTabs").current, 0);
            const rule = control("mailListHairline");
            compare(bar.mapToItem(workspace, 0, bar.height).y, rule.mapToItem(workspace, 0, 0).y);
            const caption = control("mailboxCaption");
            verify(!caption.truncated);
            verify(!control("searchFilter").visible);
            verify(!findChild(workspace, "mailSortLabel"));
            session.act("folder", {folder: "Inbox", account: "plain"});
            verify(!bar.visible);
            session.act("folder", {folder: "Inbox", account: "gmail"});
            verify(bar.visible);
            session.act("folder", {folder: "Archive", account: "gmail"});
            verify(!bar.visible);
            session.act("folder", {folder: "Inbox", account: "gmail"});
            session.act("search", {text: "term"});
            verify(!bar.visible);
        }
        function test_fastmailInboxIsNeverFilteredByGmail() {
            const gmail = Object.assign({}, session.accounts[0], {signIn: "google", atProvider: true});
            const fastmail = {id: "fastmail", name: "Fastmail", email: "user@fastmail.test", signIn: "fastmail", atProvider: true, providerSignature: true};
            const data = Object.assign({}, session.data, {accounts: [gmail, fastmail],
                ui: Object.assign({}, session.ui, {account: "All accounts", category: "promotions"})});
            const plain = Store.mailboxRows(data.accounts, [{id: "fastmail-message", account_id: "fastmail",
                mailbox: "Inbox", from: {email: "sender@example.test"}, subject: "Fastmail message",
                date: "2026-01-01T00:00:00Z"}])[0];
            session.data = Store.replaceBackendView(data, [plain],
                Store.backendViewKey("Inbox", "All accounts", "All mail", "Newest first"));
            const bar = control("categoryBar");
            verify(!bar.visible);
            compare(session.folderQuery.category, "");
            compare(session.rows.map(row => row.id), [plain.id]);

            session.data = Object.assign({}, session.data, {accounts: [
                Object.assign({}, gmail, {state: "signed_out"}), fastmail]});
            verify(!bar.visible);
            compare(session.folderQuery.category, "");
            compare(session.rows.map(row => row.id), [plain.id]);
        }

        function test_keyboardChoosesFourCategories() {
            const tabs = control("categoryTabs");
            compare(tabs.labels.join(","), "Primary,Promotions,Social,Updates");
            compare(session.activeCategory, "personal");
            verify(!findChild(workspace, "categoryMore"));
            tabs.forceActiveFocus(); keyClick(Qt.Key_Right);
            compare(session.ui.category, "promotions");
            compare(tabs.current, 1);
            keyClick(Qt.Key_Right);
            compare(session.ui.category, "social");
            keyClick(Qt.Key_Right);
            compare(session.ui.category, "updates");
            compare(tabs.current, 3);
            session.act("folder", {folder: "Sent"});
            compare(session.ui.category, "");
        }
        function test_narrowKeyboardKeepsSelectedTabVisible() {
            fixture.width = 400;
            wait(0);
            const tabs = control("categoryTabs"), viewport = control("categoryViewport");
            tabs.forceActiveFocus(); keyClick(Qt.Key_End);
            compare(session.ui.category, "updates");
            const tab = tabs.children.find(child => child.index === 3);
            verify(!!tab);
            tryVerify(() => tab.mapToItem(viewport, 0, 0).x >= -1
                && tab.mapToItem(viewport, tab.width, 0).x <= viewport.width + 1);
        }
        function test_categoryChangeKeepsSelectionAndSearchCanRevealOtherCategory() {
            const data = session.data;
            const row = Store.mailboxRows([], [{id: "promotion", account_id: "gmail", remote_id: "gmail:promotion", conversation_id: "thread", mailbox: "Inbox", from: {email: "sender@example.test"}, subject: "Promotion", date: "2026-01-01T00:00:00Z", category: "promotions"}])[0];
            data.ui.selected = row.id;
            session.data = Store.replaceBackendView(data, [row], Store.backendViewKey("Inbox", "All accounts", "All mail", "Newest first"));
            const selected = Store.current(session.data);
            session.act("category", {value: "promotions"});
            compare(Store.current(session.data), selected);
            compare(session.ui.selected, row.id);
            session.act("category", {value: "personal"});
            session.act("search", {text: "Promotion"});
            session.act("closeSearch");
            compare(session.ui.category, "promotions");
            compare(session.ui.selected, row.id);
        }
        function test_eachTabRequestsItsOwnBackendCategory() {
            const query = createTemporaryObject(queryFactory, fixture, {client, folder: "Inbox",
                category: Qt.binding(() => session.activeCategory)});
            verify(!!query);
            client.enabled = true; query.refresh();
            const tabs = control("categoryTabs");
            for (let index = 0; index < 4; ++index) {
                if (index > 0) {
                    const tab = tabs.children.find(child => child.index === index);
                    verify(!!tab);
                    mouseClick(tab, tab.width / 2, tab.height / 2);
                }
                compare(client.calls.length, index + 1);
                compare(client.calls[index].category, ["personal", "promotions", "social", "updates"][index]);
                client.mailboxLoaded(query.revision, [], true);
            }
        }
        function test_categoryRepliesUseDistinctKeysAndRejectStalePages() {
            const query = createTemporaryObject(queryFactory, fixture, {client, folder: "Inbox"});
            verify(!!query);
            client.enabled = true; query.refresh();
            const oldRevision = query.revision, oldKey = query.key;
            query.category = "promotions";
            verify(query.key !== oldKey);
            compare(client.calls.length, 2);
            compare(client.calls[1].category, "promotions");
            client.mailboxLoaded(oldRevision, [{id: "stale"}], true);
            compare(query.messages.length, 0);
            client.mailboxLoaded(query.revision, [{id: "fresh"}], true);
            compare(query.messages[0].id, "fresh");
        }
    }
}
