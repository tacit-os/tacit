import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    width: 1720; height: 972
    Mail.WorkspaceSession { id: session; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }
    TestCase {
        name: "QuotedBody"
        when: windowShown
        function init() { K.Kit.reducedMotion = true; session.htmlCache.invalidate(); }
        readonly property string retainedImage: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
        function prepare(html) {
            const data = Fixture.initial("read");
            const row = Store.find(data, "studio");
            row.body = "New content\n\n> Old content";
            row.bodyParts = {text: [{kind: "content", content: "New content\n\n"},
                {kind: "quotedHistory", content: "> Old content"}]};
            row.history = [];
            if (html) {
                const content = '<p>New content<img src="' + retainedImage + '"></p>';
                row.bodyHtml = content + "<blockquote>Old content</blockquote>";
                row.bodyParts.html = [{kind: "content", content},
                    {kind: "quotedHistory", content: "<blockquote>Old content</blockquote>"}];
            } else row.bodyHtml = "";
            session.data = data;
            session.act("select", {id: "studio"});
        }
        function test_plainHistoryToggleAndOriginalPreserved() {
            prepare(false);
            const action = findChild(workspace, "quotedHistory-studio");
            verify(action && action.visible);
            compare(action.tip, "Show clipped content");
            let paragraphs = [];
            function collect(item) {
                if (item.objectName === "plainMailParagraph" && item.visible) paragraphs.push(item.text);
                for (const child of item.children ?? []) collect(child);
            }
            collect(workspace);
            verify(!paragraphs.join(" ").includes("Old content"));
            action.activated();
            compare(action.tip, "Hide expanded content");
            paragraphs = []; collect(workspace);
            verify(paragraphs.join(" ").includes("Old content"));
            compare(Store.find(session.data, "studio").body, "New content\n\n> Old content");
        }
        function test_htmlToggleDoesNotReloadOrLoseRenderedView() {
            prepare(true);
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
            const browser = findChild(workspace, "liteHtmlDocument");
            const surface = findChild(workspace, "htmlSurface-studio");
            const lease = surface.lease;
            tryVerify(() => browser.resolvedImageUrls.includes(retainedImage));
            const closed = browser.documentHeight;
            const action = findChild(workspace, "quotedHistory-studio");
            action.activated();
            tryVerify(() => browser.documentHeight > closed);
            const revision = browser.layoutRevision;
            // A background flag refresh must not collapse or replace the open body.
            const refreshed = Object.assign({}, session.data);
            const row = Object.assign({}, Store.find(session.data, "studio"), {unread: false});
            session.data = Store.upsertMessages(refreshed, [row]);
            compare(action.tip, "Hide expanded content");
            compare(findChild(workspace, "htmlSurface-studio").lease, lease);
            compare(browser.layoutRevision, revision);
            action.activated();
            tryCompare(browser, "documentHeight", closed);
            compare(surface.lease, lease);
            compare(findChild(surface.item, "liteHtmlDocument"), browser);
            verify(browser.resolvedImageUrls.includes(retainedImage));
        }
        function test_noQuoteHasNoAction() {
            session.data = Fixture.initial("read");
            session.act("select", {id: "studio"});
            verify(!findChild(workspace, "quotedHistory-studio").visible);
        }
    }
}
