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
        name: "QuoteTogglePosition"
        when: windowShown
        function test_actionStaysBeforeHistory_data() {
            return [{tag: "text", html: false}, {tag: "html", html: true}];
        }
        function test_actionStaysBeforeHistory(row) {
            K.Kit.reducedMotion = true;
            session.htmlCache.invalidate();
            const data = Fixture.initial("read");
            const mail = Store.find(data, "studio");
            mail.history = []; mail.files = [];
            const oldText = "> Cited content\n".repeat(15);
            const oldHTML = "<blockquote>" + "<p>Cited content</p>".repeat(15) + "</blockquote>";
            mail.body = "New content\n\n" + oldText;
            mail.bodyHtml = row.html ? "<p>New content</p>" + oldHTML : "";
            mail.bodyParts = {text: [{kind: "content", content: "New content\n\n"},
                {kind: "quotedHistory", content: oldText}]};
            if (row.html) mail.bodyParts.html = [{kind: "content", content: "<p>New content</p>"},
                {kind: "quotedHistory", content: oldHTML}];
            session.data = data; session.act("select", {id: "studio"});
            if (row.html) tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
            const action = findChild(workspace, "quotedHistory-studio");
            const chevron = findChild(action, "quotedHistoryChevron-studio");
            verify(chevron);
            verify(action && action.visible);
            compare(action.tip, "Show clipped content");
            compare(chevron.text, "expand_more");
            compare(action.label, action.tip);
            const timeline = findChild(workspace, "quotedHistoryTimeline-studio");
            const start = findChild(timeline, "timelineStartTick");
            const end = findChild(timeline, "timelineEndTick");
            const tokens = K.Kit.tokens;
            const reader = findChild(workspace, "messageHeader-studio").parent;
            compare(chevron.mapToItem(action.parent, 0, 0).x, reader.textInset - tokens.space.l);
            compare(chevron.color.toString(), tokens.past.toString());
            verify(start.visible);
            verify(!end.visible);
            compare(start.width, tokens.space.s);
            compare(start.color.toString(), tokens.past.toString());
            compare(end.color.toString(), tokens.past.toString());
            verify(start.x < 0 && start.x + start.width > timeline.width);
            compare(start.mapToItem(action, 0, 0).y, Math.round(action.height / 2));
            waitForRendering(action);
            tryVerify(() => {
                const image = grabImage(workspace);
                const point = start.mapToItem(workspace, 1, 0);
                const scale = workspace.Screen.devicePixelRatio;
                const x = Math.round(point.x * scale);
                const y = Math.round(point.y * scale);
                return image.red(x, y) !== image.red(x, y - Math.round(3 * scale))
                    || image.green(x, y) !== image.green(x, y - Math.round(3 * scale))
                    || image.blue(x, y) !== image.blue(x, y - Math.round(3 * scale));
            });
            const before = action.mapToItem(workspace, 0, 0);
            const body = findChild(workspace, "messageBody-studio");
            const collapsedHeight = body.height;
            mouseClick(action);
            compare(action.tip, "Hide expanded content");
            compare(chevron.text, "expand_less");
            compare(action.label, action.tip);
            tryVerify(() => body.height > collapsedHeight + 100);
            compare(action.mapToItem(workspace, 0, 0), before);
            verify(end.visible);
            compare(end.x, start.x);
            compare(end.y + end.height, timeline.lineLength);
            verify(end.mapToItem(body, 0, end.height).y <= body.height);
            if (row.html) {
                const document = findChild(workspace, "liteHtmlDocument");
                const historyY = document.quoteToggleY + K.Kit.tokens.height.action + K.Kit.tokens.space.m;
                verify(document.mapToItem(action, 0, historyY).y - action.height >= K.Kit.tokens.space.m);
            } else {
                const content = findChild(workspace, "quotedHistoryBlock-studio");
                verify(content.mapToItem(action, 0, 0).y - action.height >= K.Kit.tokens.space.m);
            }
            if (!row.html) {
                // The line leaves as much room under the quote as above it.
                const quote = findChild(findChild(workspace, "quotedHistoryBlock-studio"), "plainMailParagraph");
                const top = quote.mapToItem(workspace, 0, 0).y - start.mapToItem(workspace, 0, 0).y;
                const bottom = end.mapToItem(workspace, 0, end.height).y - quote.mapToItem(workspace, 0, quote.height).y;
                verify(Math.abs(top - bottom) <= 1, "above " + top + ", below " + bottom);
            }
            mouseClick(action);
            tryCompare(body, "height", collapsedHeight);
            verify(!end.visible);
            compare(action.mapToItem(workspace, 0, 0), before);
        }
    }
}
