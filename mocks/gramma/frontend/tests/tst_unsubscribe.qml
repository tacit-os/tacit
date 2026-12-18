import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    id: fixture
    width: 1720
    height: 972

    Component {
        id: sessionComponent
        Mail.WorkspaceSession {}
    }
    Component {
        id: clientComponent
        QtObject {
            property var left: []
            signal unsubscribeFinished(string messageId, bool done, string open, bool ok)
            signal threadLoaded(int revision, var messages, bool ok)
            signal mailboxLoaded(int revision, var messages, bool ok)
            signal failed()
            function loadAccounts() {}
            function loadThread(account, conversation, revision) {}
            function loadDrafts(account, revision) {}
            function loadMailboxCounts(revision) {}
            function imagePolicy(id, policy, revision) {}
            function unsubscribe(id) { left = left.concat([id]); }
        }
    }
    Component {
        id: workspaceComponent
        Mail.Workspace { anchors.fill: parent }
    }

    TestCase {
        name: "Unsubscribe"
        when: windowShown

        function listMail(id) {
            return Object.assign(Store.message(id, "Studio Newsletter", "Reading list", "Hello", "Personal", "Monday", "16:02", false),
                {backendAccount: "personal", unsubscribe: {list: "news.studio.example", page: ""}});
        }

        function test_leavesTheListOnlyOnceTheUndoHasGone() {
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            const mail = listMail("news-1");
            session.unsubscribe(mail, "Studio Newsletter");
            verify(session.pendingUnsubscribe, "unsubscribing waits for its Undo");
            verify(session.leftLists["personal:news.studio.example"], "the list looks left at once");
            compare(client.left.length, 0);
            compare(session.ui.notice, "Unsubscribing from Studio Newsletter");
            session.commitUnsubscribe();
            compare(client.left, ["news-1"]);
            verify(!session.pendingUnsubscribe);
            session.commitUnsubscribe();
            compare(client.left.length, 1, "a second close does not ask again");
        }

        function test_undoKeepsTheSubscription() {
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            session.unsubscribe(listMail("news-1"), "Studio Newsletter");
            session.act("undo");
            verify(!session.pendingUnsubscribe);
            verify(!session.leftLists["personal:news.studio.example"]);
            compare(session.ui.notice, "Still subscribed to Studio Newsletter");
            session.commitUnsubscribe();
            compare(client.left.length, 0, "an undone unsubscribe never reaches grammad");
        }

        function test_anotherNoticeLetsItGoAhead() {
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            session.unsubscribe(listMail("news-1"), "Studio Newsletter");
            session.act("notice", {text: "Attachment saved."});
            compare(client.left, ["news-1"]);
            verify(!session.pendingUnsubscribe, "the next Undo belongs to the next notice");
        }

        function test_aListThatDidNotAnswerIsNotLeft() {
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            session.unsubscribe(listMail("news-1"), "Studio Newsletter");
            session.commitUnsubscribe();
            client.unsubscribeFinished("news-1", false, "", false);
            verify(!session.leftLists["personal:news.studio.example"]);
            compare(session.ui.notice, "Could not unsubscribe. The list did not answer.");
        }

        function test_theReaderOffersItBesideArchive() {
            const session = createTemporaryObject(sessionComponent, this, {reduceAction: Fixture.reduce, queryRows: Fixture.results});
            const workspace = createTemporaryObject(workspaceComponent, fixture, {controller: session});
            K.Kit.reducedMotion = true;
            const data = Fixture.initial("read");
            data.records.newsletter.unsubscribe = {list: "news.studio.example", page: ""};
            session.data = data;
            session.act("select", {id: "newsletter"});
            const action = findChild(workspace, "unsubscribe");
            tryVerify(() => action.visible);
            const archive = findChild(workspace, "archive");
            tryVerify(() => action.width > 0 && action.x + action.width <= archive.x, 1000, "Unsubscribe comes before Archive");
            mouseClick(action);
            const notice = findChild(workspace, "mailNotice");
            tryVerify(() => notice.shown);
            compare(notice.text, "Unsubscribing from Studio Newsletter");
            compare(notice.actionWords, "Undo");
            tryVerify(() => !action.visible, 1000, "a list left here offers no second unsubscribe");
            notice.activated();
            tryVerify(() => action.visible, 1000, "Undo brings the action back");
            session.act("select", {id: "mara"});
            tryVerify(() => !action.visible, 1000, "mail from no list offers none");
        }
    }
}
