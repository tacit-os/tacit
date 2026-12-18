import QtQuick
import QtTest
import Gramma.Html
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    id: fixture
    width: 1300
    height: 800

    Mail.WorkspaceSession { id: session; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }

    TestCase {
        name: "LiteHtmlReader"
        when: windowShown

        function openMail(html, bodyParts = null) {
            K.Kit.reducedMotion = true;
            session.act("select", {id: "mara"});
            session.htmlCache.invalidate();
            session.setQuotedHistoryExpanded("studio", false);
            const data = Fixture.initial("read");
            const mail = Store.find(data, "studio");
            mail.history = [];
            mail.files = [{id: "tail", name: "End attachment", kind: "document"}];
            mail.bodyHtml = html;
            mail.bodyParts = bodyParts;
            session.data = data;
            session.act("select", {id: "studio"});
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.documentHeight > 0);
            return findChild(workspace, "liteHtmlDocument");
        }

        function test_smartInkUsesLocalSurfacesAndKeepsImageHeight() {
            const icon = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAADwAAAA8CAIAAAC1nk4lAAAAUElEQVR4nO3OAQkAIBAAsc9vVkMYw3sYLMDmzllnvg+kw6SlpQOkpaUDpKWlA6SlpQOkpaUDpKWlA6SlpQOkpaUDpKWlA6SlpQOkpaUDVqYfXRmMjRyM0K4AAAAASUVORK5CYII=";
            const white = "width:200px;height:42px;background:#fff;font-size:24px";
            const dark = "width:200px;height:42px;font-size:24px";
            const document = openMail('<style>.card{background:#202020}.clear{background:transparent}</style>'
                + '<div style="' + white + '">Default text</div>'
                + '<div class="card" style="' + dark + '"><span class="clear" style="color:#121212">Dark author text</span></div>'
                + '<div style="' + white + ';color:#0066cc">Author blue</div>'
                + '<div style="width:200px;height:42px;font-size:24px;color:#121212">Transparent panel</div>'
                + '<img style="display:block" height="20" src="' + icon + '">');
            tryCompare(document, "documentHeight", 188);
            function scan(x0, y0, width, height, matches) {
                const image = grabImage(workspace);
                const origin = document.mapToItem(workspace, 0, 0);
                const scale = workspace.Screen.devicePixelRatio;
                for (let y = y0; y < y0 + height; ++y) {
                    for (let x = x0; x < x0 + width; ++x) {
                        const px = Math.round((origin.x + x) * scale);
                        const py = Math.round((origin.y + y) * scale);
                        if (matches(image.red(px, py), image.green(px, py), image.blue(px, py)))
                            return true;
                    }
                }
                return false;
            }
            const darkText = (r, g, b) => r < 40 && g < 40 && b < 40;
            const lightText = (r, g, b) => r > 130 && g > 130 && b > 130;
            tryVerify(() => scan(1, 1, 150, 30, darkText));
            tryVerify(() => scan(1, 43, 150, 30, (r, g, b) => r === 18 && g === 18 && b === 18));
            tryVerify(() => scan(1, 85, 150, 30, (r, g, b) => r < 20 && g === 102 && b === 204));
            tryVerify(() => scan(1, 127, 170, 30, lightText));
            tryVerify(() => scan(0, 168, 20, 20, (r, g, b) => r > 220 && g < 10 && b > 120));
        }

        function test_smartInkUsesReaderDefaultOnTransparentMail() {
            const document = openMail('<div style="font-size:28px">Default text</div>');
            const ink = K.Kit.tokens.inkMeta;
            const origin = document.mapToItem(workspace, 0, 0);
            const scale = workspace.Screen.devicePixelRatio;
            tryVerify(() => {
                const image = grabImage(workspace);
                for (let y = 0; y < document.documentHeight; ++y) {
                    for (let x = 0; x < 140; ++x) {
                        const px = Math.round((origin.x + x) * scale);
                        const py = Math.round((origin.y + y) * scale);
                        if (image.red(px, py) === Math.round(ink.r * 255)
                            && image.green(px, py) === Math.round(ink.g * 255)
                            && image.blue(px, py) === Math.round(ink.b * 255))
                            return true;
                    }
                }
                return false;
            });
        }

        function test_wheelKeepsAxesSeparateAndSmallGesturesGlide() {
            const document = openMail('<div style="width:1600px;height:4800px">Wide and tall</div>');
            const scroll = findChild(workspace, "readingScroll");
            const glide = findChild(workspace, "readingGlide");
            const horizontal = findChild(workspace, "htmlHorizontalViewport");
            tryVerify(() => scroll.contentHeight > scroll.height * 2
                && horizontal.contentWidth > horizontal.width);
            verify(glide.enabled);
            scroll.movementStarted();
            scroll.contentY = 400;
            const start = scroll.contentY;
            const now = Date.now();
            glide.touch(0, Qt.ScrollBegin, now);
            glide.touch(1, Qt.ScrollUpdate, now + 8);
            compare(scroll.contentY, start + 1);
            glide.touch(2, Qt.ScrollUpdate, now + 16);
            compare(scroll.contentY, start + 3);
            glide.touch(0, Qt.ScrollEnd, now + 17);
            tryVerify(() => scroll.contentY > start + 3);
            tryVerify(() => !glide.active);
            const point = document.mapToItem(scroll, 50, 0);
            point.y = Math.max(40, point.y + 40);
            const initialY = scroll.contentY;
            mouseWheel(scroll, point.x, point.y, 0, -120);
            tryVerify(() => scroll.contentY > initialY);
            tryVerify(() => !glide.active && !scroll.moving);
            compare(horizontal.contentX, 0);

            const y = scroll.contentY;
            mouseWheel(scroll, point.x, point.y, -120, 0);
            tryCompare(horizontal, "contentX", 120);
            compare(scroll.contentY, y);
        }

        function test_longLinkInsideNestedTablesScrollsHorizontally() {
            const link = "https://example.test/" + "longsegment".repeat(16);
            const document = openMail('<table style="width:100%"><tr><td align="center">'
                + '<table style="width:100%"><tr><td width="100%">'
                + '<table align="center" style="width:600px"><tr><td>'
                + '<table><tr><td style="padding:24px;word-break:break-all;overflow-wrap:break-word">'
                + '<p style="word-break:break-all;overflow-wrap:break-word"><a style="color:#e4008b" href="'
                + link + '">' + link + '</a></p>'
                + '</td></tr></table></td></tr></table></td></tr></table></td></tr></table>');
            const scroll = findChild(workspace, "readingScroll");
            const horizontal = findChild(workspace, "htmlHorizontalViewport");
            tryVerify(() => document.documentWidth > horizontal.width + 240);
            const point = document.mapToItem(scroll, 40, document.height / 2);
            const originalY = scroll.contentY;
            function overflowLinkIsPainted() {
                const origin = horizontal.mapToItem(workspace, 0, 0);
                const image = grabImage(workspace);
                const scale = workspace.Screen.devicePixelRatio;
                for (let y = 0; y < horizontal.height; ++y) {
                    const py = Math.round((origin.y + y) * scale);
                    if (py < 0 || py >= image.height)
                        continue;
                    for (let x = Math.max(0, Math.ceil(horizontal.width - horizontal.contentX)); x < horizontal.width; ++x) {
                        const px = Math.round((origin.x + x) * scale);
                        if (px < 0 || px >= image.width)
                            continue;
                        const green = image.green(px, py);
                        if (image.red(px, py) > green + 70 && image.blue(px, py) > green + 40)
                            return true;
                    }
                }
                return false;
            }
            mouseWheel(scroll, point.x, point.y, -120, 0);
            tryCompare(horizontal, "contentX", 120);
            const rightEdge = horizontal.contentWidth - horizontal.width;
            for (let x = 120; x < rightEdge; x += 120)
                mouseWheel(scroll, point.x, point.y, -120, 0);
            tryCompare(horizontal, "contentX", rightEdge);
            tryVerify(overflowLinkIsPainted);
            compare(scroll.contentY, originalY);
        }

        function test_qmlScrollsAcrossTiles() {
            const document = openMail('<div style="height:43900px;background:#999">Top</div>'
                + '<div style="height:180px;background:#e4008b">Last paragraph</div>');
            const scroll = findChild(workspace, "readingScroll");
            verify(document.documentHeight > 44000);
            const layoutRevision = document.layoutRevision;
            scroll.maximumFlickVelocity = 9000;
            scroll.flickDeceleration = 12000;
            scroll.flick(0, -9000);
            verify(scroll.flicking);
            // Counted in steps, not seconds: a busy machine only makes the flick take longer.
            for (let steps = 0; scroll.flicking; ++steps) {
                wait(16);
                verify(steps < 1000, "The reader flick must settle");
                const top = Math.max(0, -document.mapToItem(scroll, 0, 0).y);
                if (top > 0) {
                    verify(document.paintedArea.y <= top);
                    verify(document.paintedArea.y + document.paintedArea.height >= top + scroll.height - 1);
                }
            }
            verify(scroll.contentY > 1500);
            scroll.movementStarted();
            for (const offset of [9500, 37000, 16000, scroll.contentHeight - scroll.height]) {
                scroll.contentY = offset;
                tryVerify(() => document.tileCount > 0 && document.tileCount < 24);
                tryVerify(() => document.paintedArea.y <= Math.max(0, -document.mapToItem(scroll, 0, 0).y)
                    && document.paintedArea.y + document.paintedArea.height >= Math.min(document.height,
                        -document.mapToItem(scroll, 0, 0).y + scroll.height) - 1);
            }

            const end = document.mapToItem(scroll, 0, document.height).y;
            const chip = findChild(workspace, "attachment-tail");
            verify(chip && chip.mapToItem(scroll, 0, 0).y - end < 150);
            const point = document.mapToItem(workspace, 70, document.height - 25);
            tryVerify(() => {
                const image = grabImage(workspace);
                const x = Math.round(point.x * workspace.Screen.devicePixelRatio);
                const y = Math.round(point.y * workspace.Screen.devicePixelRatio);
                return image.red(x, y) > 180 && image.green(x, y) < 30 && image.blue(x, y) > 100;
            });
            compare(document.layoutRevision, layoutRevision);
        }

        function test_quoteAndHorizontalScrollStayInBody() {
            const introduction = '<table style="width:1600px;min-width:1600px"><tr><td>Wide introduction</td></tr></table>';
            const quote = '<blockquote style="height:1800px">History</blockquote>';
            const document = openMail(introduction + quote, {html: [
                {kind: "content", content: introduction},
                {kind: "quotedHistory", content: quote}
            ]});
            tryVerify(() => document.documentWidth >= 1600, 5000,
                "Wide document layout: " + document.documentWidth + " × " + document.documentHeight
                + " current intro: " + document.html.includes("Wide introduction"));
            const scroll = findChild(workspace, "readingScroll");
            const rowY = scroll.contentY;
            const height = document.documentHeight;
            const horizontal = findChild(workspace, "htmlHorizontalViewport");
            verify(height < 400);
            const glide = findChild(workspace, "readingGlide");
            const point = horizontal.mapToItem(glide, 45, Math.min(horizontal.height - 1, 35));
            verify(glide.routeHorizontalWheel({x: point.x, y: point.y,
                pixelDelta: {x: -120, y: 0}, angleDelta: {x: 0, y: 0}}));
            compare(horizontal.contentX, 120);
            compare(scroll.contentY, rowY);
            const toggle = findChild(workspace, "quotedHistory-studio");
            verify(toggle.visible);
            toggle.activated();
            tryVerify(() => session.quotedHistoryExpansion.studio === true);
            tryVerify(() => document.html.includes("display:block"));
            tryVerify(() => document.documentHeight >= height + 1750);
            toggle.activated();
            tryVerify(() => !session.quotedHistoryExpansion.studio);
            tryVerify(() => document.html.includes("display:none"));
            tryCompare(document, "documentHeight", height);
        }

        function test_nativeItemEmitsLinkWithoutNavigating() {
            const item = createTemporaryQmlObject('import QtQuick; import Gramma.Html; LiteHtmlItem {'
                + ' z:10; width:300; height:100; layoutWidth:300; viewport:Qt.rect(0,0,300,100);'
                + ' }', fixture);
            item.html = '<body style="margin:0"><a href="https://example.test/">Example Link</a></body>';
            const spy = createTemporaryQmlObject('import QtTest; SignalSpy { signalName: "linkRequested" }', fixture);
            spy.target = item;
            tryVerify(() => item.tileCount > 0);
            mouseClick(item, 10, 9);
            compare(spy.count, 1);
            compare(String(spy.signalArguments[0][0]), "https://example.test/");
        }

        // A newsletter that narrows to one column below 600 px keeps its full design in a wider reader, and narrows
        // when the reader does: its media queries are asked at the width it is laid out at.
        function test_mediaQueriesFollowTheLayoutWidth() {
            const item = createTemporaryQmlObject('import QtQuick; import Gramma.Html; LiteHtmlItem {'
                + ' width:700; height:300; layoutWidth:700; viewport:Qt.rect(0,0,700,300);'
                + ' }', fixture);
            item.html = '<style>body{margin:0}.page{height:50px}'
                + '@media only screen and (max-width:600px){.page{height:200px!important}}</style>'
                + '<div class="page">Newsletter</div>';
            tryCompare(item, "documentHeight", 50);
            item.layoutWidth = 400;
            tryCompare(item, "documentHeight", 200, 1000, "narrow, it takes the narrow design");
            item.layoutWidth = 700;
            tryCompare(item, "documentHeight", 50, 1000, "and gives it up again");
        }
    }
}
