import QtQuick
import QtTest
import "../../frontend" as Mail

Item {
    width: 1720; height: 972
    Loader {
        id: workspaceLoader
        anchors.fill: parent
        sourceComponent: Mail.Workspace { mailboxClient: testMailbox }
    }
    readonly property var workspace: workspaceLoader.item
    readonly property var session: workspace?.controller
    TestCase {
        name: "NavigationContract"
        when: windowShown
        function cleanupTestCase() {
            workspaceLoader.active = false;
            wait(0);
        }
        function test_searchAndRefreshKeepOpenDocumentAndLocalImages() {
            tryVerify(() => session.rows.some(row => row.id === "seed-rich-text"), 10000);
            session.act("select", {id: "seed-rich-text"});
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0, 10000);
            const browser = findChild(workspace, "liteHtmlDocument");
            tryVerify(() => browser.resolvedImageUrls.includes("cid:seed-rich-text-gif"));
            tryVerify(() => browser.resolvedImageUrls.some(url => url.startsWith("https://images.example.invalid/cached.gif")));
            // Wait for the image-driven relayout before watching search retention.
            tryVerify(() => browser.layoutRevision > 1);
            const revision = browser.layoutRevision;
            const field = findChild(workspace, "mailSearch");
            field.forceActiveFocus();
            for (const key of [Qt.Key_D, Qt.Key_E, Qt.Key_S, Qt.Key_I, Qt.Key_G, Qt.Key_N, Qt.Key_R, Qt.Key_U, Qt.Key_N, Qt.Key_D, Qt.Key_E])
                keyClick(key);
            tryVerify(() => session.data.search?.query === "designrunde"
                && session.rows.some(row => row.id === "seed-rich-text"), 10000);
            tryVerify(() => browser.searchMatchCount > 0);
            compare(findChild(workspace, "liteHtmlDocument"), browser);
            compare(browser.layoutRevision, revision);
            session.act("closeSearch");
            compare(session.ui.selected, "seed-rich-text");
            tryCompare(browser, "searchMatchCount", 0);
            const list = findChild(workspace, "messageList");
            tryVerify(() => {
                const index = session.rows.findIndex(row => row.id === "seed-rich-text");
                const item = list.view.itemAtIndex(index);
                if (!item) return false;
                const y = item.mapToItem(list.view, 0, 0).y;
                return y >= 0 && y + item.height <= list.view.height + 1;
            });
            session.folderQuery.refresh();
            tryCompare(session.folderQuery, "loading", false, 10000);
            compare(session.ui.selected, "seed-rich-text");
            compare(findChild(workspace, "liteHtmlDocument"), browser);
            compare(browser.layoutRevision, revision);
            verify(browser.resolvedImageUrls.includes("cid:seed-rich-text-gif"));
        }
    }
}
