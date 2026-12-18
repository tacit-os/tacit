import QtQuick
import QtTest
import "../../frontend" as Mail

Item {
    width: 1720
    height: 972
    Mail.WorkspaceSession { id: session; mailboxClient: testMailbox }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }

    TestCase {
        name: "NativeRecipientSuggestions"
        when: windowShown

        function test_editorCompletesAddressFromGrammad() {
            tryVerify(() => session.accounts.some(account => account.id === "work"), 10000);
            session.act("new");
            session.act("draft", {backendAccount: "work"});
            const field = findChild(workspace, "draftTo");
            verify(field);
            field.input.forceActiveFocus();
            for (const key of [Qt.Key_M, Qt.Key_O, Qt.Key_S, Qt.Key_S])
                keyClick(key);
            const menu = findChild(workspace, "recipientSuggestions");
            tryVerify(() => menu.visible && menu.items[0].email === "moss.studio@example.com");
            keyClick(Qt.Key_Return);
            compare(session.draft.to, "moss.studio@example.com");
            session.act("discard");
        }
    }
}
