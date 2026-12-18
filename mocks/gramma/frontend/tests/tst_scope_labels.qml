import QtQuick
import QtTest
import Gramma.Mailbox
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    id: fixture
    width: 1280; height: 972
    Mail.WorkspaceSession { id: session; agentInk: K.Kit.tokens.accent }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }
    MailLanguage { id: language }
    TestCase {
        name: "MailScopeLabels"
        when: windowShown
        function init() {
            K.Kit.reducedMotion = true;
            let data = Fixture.initial("read");
            const rows = Fixture.results(data).map(row => Object.assign({}, row, {category: "personal"}));
            data.accounts = data.accounts.map(account => Object.assign({}, account, {categories: ["personal", "promotions", "social", "updates"]}));
            data.ui.rail = true;
            session.data = Store.replaceBackendView(data, rows, Store.backendViewKey("Inbox", "All accounts", "All mail", "Newest first", "personal"));
            wait(40);
        }
        function test_switchLanguageDuringSearch() {
            session.act("search", {text: "palettes"});
            session.act("searchFilter", {value: "Unread"});
            const row = {id: "language-hit", account_id: "work", conversation_id: "thread",
                from: {email: "test@example.test"}, subject: "Palettes", mailbox: "Inbox",
                date: "2026-01-01T12:00:00Z", unread: true};
            session.applySearchResults([row], true);
            const caption = findChild(workspace, "mailboxCaption");
            const filter = findChild(workspace, "searchFilter");
            try {
                language.select("de_AT");
                compare(filter.text, "Ungelesen");
                compare(caption.text, "1 Treffer · Alle Konten, alle Ordner");
                compare(session.ui.query, "palettes");
                compare(session.ui.searchFilter, "Unread");
                language.select("id_ID");
                compare(filter.text, "Belum dibaca");
                compare(caption.text, "1 hasil · Semua akun, semua folder");
                language.select("hi_IN");
                compare(filter.text, "अपठित");
                compare(caption.text, "1 परिणाम · सभी खाते, सभी फ़ोल्डर");
                compare(session.ui.query, "palettes");
                compare(session.ui.searchFilter, "Unread");
                language.select("en");
                compare(filter.text, "Unread");
                compare(caption.text, "1 result · All accounts, all folders");
                session.applySearchResults([], true);
                compare(caption.text, "0 results · All accounts, all folders");
                language.select("de");
                compare(caption.text, "0 Treffer · Alle Konten, alle Ordner");
            } finally {
                language.select("en");
            }
        }
        // The numbers above the list are the chosen category's; the whole inbox still counts all of it.
        function test_categoryCountsDescribeTheChosenCategory() {
            const caption = findChild(workspace, "mailboxCaption");
            verify(!!caption);
            const total = session.count("Inbox", "All accounts", false);
            const category = session.activeCategory;
            compare(caption.text, qsTr("%L1 unread · %L2 total")
                .arg(session.count("Inbox", "All accounts", true, category))
                .arg(session.count("Inbox", "All accounts", false, category)));
            verify(!caption.truncated);
            session.act("category", {value: "promotions"});
            compare(caption.text, qsTr("%L1 unread · %L2 total")
                .arg(session.count("Inbox", "All accounts", true, "promotions"))
                .arg(session.count("Inbox", "All accounts", false, "promotions")));
            verify(session.count("Inbox", "All accounts", false, "promotions") < total);
            compare(session.count("Inbox", "All accounts", false), total);
        }
        function test_searchScopeAndThreadCountStayVisibleWithoutChangingSelection() {
            const summary = findChild(workspace, "conversationSummary");
            verify(!!summary);
            const before = summary.text, selected = session.ui.selected;
            verify(before.startsWith("3 messages"));
            session.act("search", {text: "palettes"});
            session.data = Store.replaceSearchRows(session.data, [Store.current(session.data)], "palettes", true);
            const caption = findChild(workspace, "mailboxCaption");
            compare(caption.text, "1 result · All accounts, all folders");
            verify(!caption.truncated);
            compare(summary.text, before);
            verify(summary.visible);
            compare(session.ui.selected, selected);
            session.act("closeSearch");
            compare(summary.text, before);
            compare(session.ui.selected, selected);
        }
    }
}
