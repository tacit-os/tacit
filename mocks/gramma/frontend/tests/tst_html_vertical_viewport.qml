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
    Mail.WorkspaceSession { id: session; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }

    TestCase {
        name: "HtmlVerticalViewport"
        when: windowShown

        function test_longMailStaysAlignedAfterJumpsAndReflow() {
            K.Kit.reducedMotion = true;
            const data = Fixture.initial("read");
            const mail = Store.find(data, "studio");
            mail.history = [];
            mail.files = [{id: "pdf", name: "End attachment", kind: "document"}];
            const lateUrl = 'https://example.invalid/late.gif';
            const content = '<img src="' + lateUrl + '" alt="" style="width:80px"><div style="height:44000px;background:#ddd">Newsletter</div>'
                + '<div id="tail" style="height:80px;background:#e4008b">Last paragraph</div>';
            mail.bodyHtml = content + '<blockquote style="height:8000px">History</blockquote>';
            mail.bodyParts = {html: [
                {kind: "content", content},
                {kind: "quotedHistory", content: '<blockquote style="height:8000px">History</blockquote>'}
            ]};
            session.data = data;
            session.act("select", {id: "studio"});
            const scroll = findChild(workspace, "readingScroll");
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
            const browser = findChild(workspace, "liteHtmlDocument");
            const surface = findChild(workspace, "htmlSurface-studio");
            verify(surface.height > 44000);
            verify(browser.paintedArea.height <= scroll.height + 2048);
            scroll.movementStarted();

            function jump(y) {
                scroll.contentY = y;
                checkAlignment(y);
            }
            function checkAlignment(y) {
                tryVerify(() => Math.abs(scroll.contentY - y) <= 1 && coversViewport());
            }
            function coversViewport() {
                const top = Math.max(0, -browser.mapToItem(scroll, 0, 0).y);
                const painted = browser.paintedArea;
                return painted.y <= top + 1
                    && painted.y + painted.height >= Math.min(top + scroll.height, browser.documentHeight) - 1;
            }
            function checkEnd() {
                jump(scroll.contentHeight - scroll.height);
                const dom = browser.quoteToggleY || browser.documentHeight;
                const tailEnd = browser.mapToItem(scroll, 0, dom).y;
                const chip = findChild(workspace, "attachment-pdf");
                verify(tailEnd > 0 && tailEnd < scroll.height);
                const point = browser.mapToItem(workspace, 70, dom - 20);
                tryVerify(() => {
                    const image = grabImage(workspace);
                    const px = Math.round(point.x * workspace.Screen.devicePixelRatio);
                    const py = Math.round(point.y * workspace.Screen.devicePixelRatio);
                    return image.red(px, py) > 180 && image.green(px, py) < 30 && image.blue(px, py) > 100;
                }, 5000, "The renderer must paint the last paragraph in the reader");
                verify(chip && chip.mapToItem(scroll, 0, 0).y - tailEnd < 230);
                verify(chip.mapToItem(scroll, 0, 0).y >= tailEnd);
            }

            jump(13000);
            jump(36500);
            jump(5000);
            scroll.maximumFlickVelocity = 9000;
            scroll.flickDeceleration = 12000;
            scroll.flick(0, -9000);
            verify(scroll.flicking);
            // Counted in steps, not seconds: a busy machine only makes the flick take longer.
            for (let steps = 0; scroll.flicking; ++steps) {
                verify(steps < 1000, "The reader flick must settle");
                wait(16);
                verify(coversViewport(), "Rendered tiles must cover the viewport during a fast flick");
            }
            verify(scroll.contentY >= 7000);
            jump(36000);
            const originalWidth = fixture.width;
            const originalHeight = fixture.height;
            const originalViewport = scroll.height;
            const originalBrowserWidth = browser.width;
            fixture.width = 1100;
            fixture.height = 760;
            tryVerify(() => scroll.height < originalViewport);
            tryVerify(() => browser.width < originalBrowserWidth);
            tryVerify(() => browser.paintedArea.height <= scroll.height + 2048);
            checkAlignment(36000);
            checkEnd();
            jump(36000);
            const smallerViewport = scroll.height;
            fixture.width = originalWidth;
            fixture.height = originalHeight;
            tryVerify(() => scroll.height > smallerViewport);
            tryVerify(() => browser.paintedArea.height <= scroll.height + 2048);
            checkAlignment(36000);
            checkEnd();
            const before = surface.height;
            const lateImage = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
            const updated = Store.find(session.data, "studio");
            const row = Object.assign({}, updated, {remoteImages: [{url: lateUrl, source: lateImage}]});
            session.data = Store.upsertMessages(session.data, [row]);
            tryVerify(() => browser.resolvedImageUrls.includes(lateUrl));
            tryVerify(() => surface.height >= before + 75);
            checkEnd();
            const grown = surface.height;
            session.setQuotedHistoryExpanded("studio", true);
            tryVerify(() => surface.height >= grown + 8000);
            jump(scroll.contentHeight - scroll.height);
            session.setQuotedHistoryExpanded("studio", false);
            tryVerify(() => Math.abs(surface.height - grown) <= 1);
            tryVerify(() => scroll.contentY <= scroll.contentHeight - scroll.height + 1,
                5000, "Collapsing at the bottom must not leave the reader beyond the end");
            checkEnd();
            compare(findChild(surface.item, "liteHtmlDocument"), browser);
            verify(browser.paintedArea.height <= scroll.height + 2048);
        }
    }
}
