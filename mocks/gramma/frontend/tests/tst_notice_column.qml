import QtQuick
import QtTest
import ".." as Mail
import "fixtures/mailbox.js" as Fixture

Item {
    width: 1720; height: 972
    Mail.WorkspaceSession { id: session; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }
    TestCase {
        name: "NoticeColumn"
        when: windowShown

        function centre(item) { return item.mapToItem(workspace, item.width / 2, 0).x; }
        function shown() {
            const notice = findChild(workspace, "mailNotice");
            tryVerify(() => notice.shown);
            return notice;
        }
        function prepare() {
            session.data = Fixture.initial("read");
            session.act("select", {id: "studio"});
            const notice = findChild(workspace, "mailNotice");
            notice.hide();
            tryVerify(() => findChild(workspace, "archive")?.visible);
            waitForRendering(workspace);
        }

        function test_aNoticeStandsUnderTheColumnItCameFrom() {
            prepare();
            const archive = findChild(workspace, "archive");
            mouseMove(archive);
            session.act("notice", {text: "Moved to Archive"});
            let notice = shown();
            compare(Math.round(centre(notice)), Math.round(centre(findChild(workspace, "readerPane"))),
                "an action in the reader: under the reader");
            notice.hide();

            const list = findChild(workspace, "messageList");
            mouseMove(list, 40, 40);
            session.act("notice", {text: "Moved to Trash"});
            notice = shown();
            compare(Math.round(centre(notice)), Math.round(centre(findChild(workspace, "inboxPane"))),
                "an action in the list: under the list");
            notice.hide();
        }

        function test_theKeyboardDecidesToo() {
            prepare();
            mouseMove(findChild(workspace, "archive"));
            const list = findChild(workspace, "messageList");
            list.forceActiveFocus();
            session.act("notice", {text: "Moved to Spam"});
            const notice = shown();
            compare(Math.round(centre(notice)), Math.round(centre(findChild(workspace, "inboxPane"))));
            notice.hide();
        }
    }
}
