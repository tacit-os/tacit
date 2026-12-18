import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

// The keys for the mail in view: Ctrl+R, Ctrl+Shift+R and Ctrl+Shift+F answer it; Delete and Backspace move it to Trash
// while the list has the keyboard, and only then.
Item {
    width: 1720; height: 972
    Mail.WorkspaceSession { id: state; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: state }
    TestCase {
        name: "MailKeys"
        when: windowShown
        function init() {
            K.Kit.reducedMotion = true;
            state.data = Fixture.initial("read");
            wait(30);
        }
        function part(name) { const found = findChild(workspace, name); verify(found !== null, "Missing " + name); return found; }

        function test_replyKeys_data() {
            return [
                {tag: "reply", modifiers: Qt.ControlModifier, key: Qt.Key_R, mode: "Reply"},
                {tag: "reply all", modifiers: Qt.ControlModifier | Qt.ShiftModifier, key: Qt.Key_R, mode: "Reply all"},
                {tag: "forward", modifiers: Qt.ControlModifier | Qt.ShiftModifier, key: Qt.Key_F, mode: "Forward"}
            ];
        }
        function test_replyKeys(data) {
            part("messageList").forceActiveFocus();
            keyClick(data.key, data.modifiers);
            compare(state.ui.view, "draft");
            compare(state.draft.mode, data.mode);
        }
        function test_noReplyWhileWriting() {
            keyClick(Qt.Key_N, Qt.ControlModifier);
            compare(state.ui.view, "compose");
            const drafts = state.data.drafts.length;
            keyClick(Qt.Key_R, Qt.ControlModifier);
            compare(state.ui.view, "compose");
            compare(state.data.drafts.length, drafts);
        }
        function test_deleteInTheListMovesToTrash_data() {
            return [{tag: "Delete", key: Qt.Key_Delete}, {tag: "Backspace", key: Qt.Key_Backspace}];
        }
        function test_deleteInTheListMovesToTrash(data) {
            const id = state.ui.selected;
            part("messageList").forceActiveFocus();
            keyClick(data.key);
            compare(Store.find(state.data, id).folder, "Trash");
            state.act("undo");
            compare(Store.find(state.data, id).folder, "Inbox");
        }
        function test_theListMenuNamesTheKeys() {
            const menu = findChild(workspace, "messageMenu");
            verify(menu !== null);
            const details = menu.items.map(item => item.detail ?? "");
            verify(details[0] !== "" && details[1] !== "" && details[2] !== "");
            compare(details[details.length - 1], Qt.platform.os === "osx" ? "⌫" : "Del");
        }
        function test_deleteOutsideTheListTypes() {
            const id = state.ui.selected;
            const search = part("mailSearch");
            search.forceActiveFocus();
            keyClick("a");
            compare(search.text, "a");
            keyClick(Qt.Key_Backspace);
            compare(search.text, "");
            keyClick(Qt.Key_Delete);
            compare(Store.find(state.data, id).folder, "Inbox");
        }
    }
}
