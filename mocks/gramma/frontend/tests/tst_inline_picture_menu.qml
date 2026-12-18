import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail

Item {
    id: fixture
    width: 640; height: 480
    property var saved: []
    // Apple Mail sends the preview of a large picture as TIFF.
    readonly property string tiff: "data:image/tiff;base64,SUkqAAgAAAAJAAABAwABAAAABAAAAAEBAwABAAAAAgAAAAIBAwADAAAAegAAAAMBAwABAAAAAQAAAAYBAwABAAAAAgAAABEBBAABAAAAgAAAABUBAwABAAAAAwAAABYBAwABAAAAAgAAABcBBAABAAAAGAAAAAAAAAAIAAgACACAQCCAQCCAQCCAQCCAQCCAQCCAQCCAQCA="
    readonly property string pixel: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
    Component {
        id: documentComponent
        Mail.LiteHtmlView {
            width: fixture.width
            documentData: ({messageId: "picture-mail", savePicture: file => fixture.saved = fixture.saved.concat([file]),
                attachments: [
                    {id: "form", name: "form.jpg", kind: "image", inline: true, inlineSource: fixture.pixel},
                    {id: "terms", name: "terms.pdf", kind: "document", inline: false}
                ]})
        }
    }
    TestCase {
        name: "InlinePictureMenu"
        when: windowShown
        function init() {
            K.Kit.reducedMotion = true;
            fixture.saved = [];
        }
        function test_rightClickOnPictureSavesIt() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<p>Hello</p><img src="cid:form" width="200" height="100"><p>Mileage</p>'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            let picture = null;
            for (let y = 0; y < document.documentHeight && !picture; y += 4)
                if (document.imageAt(20, y) === "cid:form")
                    picture = y;
            verify(picture !== null, "the picture is under the pointer somewhere");
            compare(document.imageAt(20, 2), "");

            const menu = findChild(view, "pictureMenu");
            mouseClick(document, 20, 2, Qt.RightButton);
            verify(!menu.opened, "text has no picture menu");
            mouseClick(document, 20, picture, Qt.RightButton);
            tryVerify(() => menu.opened);
            compare(menu.items.map(item => item.label), ["Save picture"]);
            menu.pick(0);
            compare(fixture.saved.map(file => file.id), ["form"]);
        }
        function test_tiffPreviewIsShown() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<p>Text</p><img src="cid:preview"><p>More</p>',
                 documentData: ({messageId: "tiff-mail", attachments: [
                    {id: "preview", name: "preview.tiff", kind: "image", inline: true, inlineSource: fixture.tiff}]})});
            tryVerify(() => view.ready);
            tryVerify(() => view.resolvedImages.includes("cid:preview"));
        }
        function test_narrowedPictureKeepsItsProportions() {
            // Outlook gives a quoted picture its full size twice, as attributes and as style.
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<img width="1280" height="640" style="width:13.33in;height:6.67in" src="cid:form">'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            verify(document.width <= fixture.width, "the picture is narrowed to the text");
            verify(Math.abs(document.documentHeight - document.width / 2) < 8,
                "its height shrinks with it: " + document.width + " × " + document.documentHeight);
        }
        function test_tableInheritsTheFontAroundIt() {
            // Like Gmail and browsers in standards mode: a table takes the size of the text it sits in.
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<div style="font-size:48px;line-height:1"><table cellspacing="0" cellpadding="0"><tr><td>Ag</td></tr></table></div>'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            verify(document.documentHeight >= 46, "the table text is 48 px: " + document.documentHeight);
        }
        function grab(html) {
            const view = createTemporaryObject(documentComponent, fixture, {html});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            tryVerify(() => document.tileCount > 0);
            waitForRendering(document);
            return grabImage(document);
        }
        function test_roundedCornersAreSmooth() {
            const image = grab('<div style="width:200px;height:80px;border-radius:40px;background:#0000ff"></div>');
            // The test window is white: a smooth curve blends white into blue, a stepped one has only the two.
            let partial = 0;
            for (let y = 0; y < 40; y++)
                for (let x = 0; x < 40; x++) {
                    const red = image.pixel(x, y).r;
                    if (red > 0.05 && red < 0.95)
                        partial++;
                }
            verify(partial > 10, "the curve has blended pixels, not steps: " + partial);
        }
        function test_linearGradientIsDrawn() {
            const image = grab('<div style="width:200px;height:40px;background:linear-gradient(to right, #ff0000, #0000ff)"></div>');
            const left = image.pixel(2, 20), right = image.pixel(197, 20);
            verify(left.r > 0.8 && left.b < 0.2, "red on the left: " + left);
            verify(right.b > 0.8 && right.r < 0.2, "blue on the right: " + right);
        }
        function test_conicGradientTurnsClockwiseFromTheTop() {
            const image = grab('<div style="width:200px;height:200px;background:conic-gradient(#ff0000, #0000ff)"></div>');
            const start = image.pixel(104, 20), end = image.pixel(96, 20);
            verify(start.r > 0.8 && start.b < 0.2, "red just after the top: " + start);
            verify(end.b > 0.8 && end.r < 0.2, "blue just before the top: " + end);
        }
        function test_pageBackgroundIsDrawn() {
            // A mail that sets its own page colour on the body, as many newsletters do.
            const image = grab('<body style="margin:0;background:#00ff00;color:#0d0d0d"><p>Mail</p></body>');
            const page = image.pixel(300, 2);
            verify(page.g > 0.8 && page.r < 0.2 && page.b < 0.2, "the mail's page colour shows: " + page);
        }
        function test_readerFallbackBackgroundIsDrawn() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<p style="color:#111">Mail</p>', backgroundMode: "overlay"});
            tryVerify(() => view.ready);
            compare(view.appliedBackground, "overlay");
            const document = findChild(view, "liteHtmlDocument");
            tryVerify(() => document.tileCount > 0);
            waitForRendering(document);
            const page = grabImage(document).pixel(300, 2);
            verify(page.r < 0.9 || page.g < 0.9 || page.b < 0.9, "the reader's own background shows: " + page);
        }
        function test_textTransformIsApplied() {
            // A capital X reaches higher than a small x of the same size.
            const top = image => {
                for (let y = 0; y < image.height; y++)
                    for (let x = 0; x < 80; x++)
                        if (image.pixel(x, y).r < 0.5)
                            return y;
                return image.height;
            };
            const html = transform => '<body style="margin:0;background:#ffffff"><div style="font-size:64px;line-height:1;'
                + 'color:#000000;text-transform:' + transform + '">x</div></body>';
            verify(top(grab(html("uppercase"))) + 8 < top(grab(html("none"))), "uppercase sets the letter as a capital");
        }
        function test_searchMatchesAreMarkedInTheAccent() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<body style="margin:0;background:#ffffff"><div style="font-size:40px;line-height:1;color:#ffffff">'
                    + 'needle</div></body>', searchTerm: "needle"});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            tryVerify(() => document.searchMatchCount === 1);
            tryVerify(() => document.tileCount > 0);
            waitForRendering(document);
            const marked = grabImage(document).pixel(4, 20);
            const accent = view.t.accent;
            const expected = Qt.rgba(1 - 0.4 + 0.4 * accent.r, 1 - 0.4 + 0.4 * accent.g, 1 - 0.4 + 0.4 * accent.b, 1);
            verify(Math.abs(marked.r - expected.r) < 0.06 && Math.abs(marked.g - expected.g) < 0.06
                && Math.abs(marked.b - expected.b) < 0.06, "the match is tinted with the accent: " + marked + " " + expected);
        }
        // A red picture as the background of a 200 × 100 box, at 10 × 10, with the given repeat.
        function grabBackground(html) {
            const view = createTemporaryObject(documentComponent, fixture, {html, documentData: {messageId: "tiles",
                attachments: [{id: "tile", name: "tile.png", kind: "image", inline: true,
                    inlineSource: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEElEQVR4nGP4z8AARAwQCgAf7gP9i18U1AAAAABJRU5ErkJggg=="}]}});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            tryVerify(() => document.resolvedImageUrls.includes("cid:tile"));
            waitForRendering(document);
            return grabImage(document);
        }
        function boxWith(repeat) {
            return '<body style="margin:0"><div style="width:200px;height:100px;background-image:url(cid:tile);'
                + 'background-size:10px 10px' + (repeat ? ';background-repeat:' + repeat : '') + '"></div></body>';
        }
        function isRed(pixel) { return pixel.r > 0.8 && pixel.g < 0.2 && pixel.b < 0.2; }
        function test_backgroundRepeatsByDefault() {
            // Repeating is CSS's default: a picture without no-repeat fills its box.
            const image = grabBackground(boxWith(""));
            verify(isRed(image.pixel(5, 5)) && isRed(image.pixel(195, 95)), "the picture covers the box");
        }
        function test_backgroundRepeatsAcrossOnly() {
            const image = grabBackground(boxWith("repeat-x"));
            verify(isRed(image.pixel(195, 5)), "it repeats across: " + image.pixel(195, 5));
            verify(!isRed(image.pixel(195, 50)), "but not down");
        }
        function test_backgroundRepeatsDownOnly() {
            const image = grabBackground(boxWith("repeat-y"));
            verify(isRed(image.pixel(5, 95)), "it repeats down: " + image.pixel(5, 95));
            verify(!isRed(image.pixel(195, 95)), "but not across");
        }
        function test_backgroundWithoutRepeatStaysOnce() {
            const image = grabBackground(boxWith("no-repeat"));
            verify(isRed(image.pixel(5, 5)) && !isRed(image.pixel(15, 5)) && !isRed(image.pixel(5, 15)), "one picture");
        }
        function test_tableCellBackgroundAttributeIsDrawn() {
            // Outlook-proof newsletters put the picture behind a cell with the old background attribute.
            const image = grabBackground('<body style="margin:0"><table cellspacing="0" cellpadding="0"><tr>'
                + '<td background="cid:tile" width="200" height="100"></td></tr></table></body>');
            verify(isRed(image.pixel(100, 50)), "the cell shows its picture: " + image.pixel(100, 50));
        }
        function test_hiddenOverflowIsClipped() {
            const image = grab('<div style="width:100px;height:40px;overflow:hidden">'
                + '<div style="width:300px;height:40px;background:#0000ff"></div></div>');
            const inside = image.pixel(50, 20), outside = image.pixel(150, 20);
            verify(inside.b > 0.8 && inside.r < 0.2, "the box shows its content: " + inside);
            verify(outside.r > 0.8, "nothing is painted beyond the box: " + outside);
        }
        function test_boxShadowIsDrawn() {
            const image = grab('<div style="margin:20px;width:100px;height:40px;box-shadow:10px 10px 0 #0000ff"></div>');
            const shadow = image.pixel(125, 65), beside = image.pixel(15, 65);
            verify(shadow.b > 0.8 && shadow.r < 0.2, "the shadow falls below and right: " + shadow);
            verify(beside.r > 0.8, "and not on the other side: " + beside);
        }
        function test_opacityBlendsTheElement() {
            const image = grab('<div style="width:100px;height:40px;background:#0000ff;opacity:0.5"></div>');
            const blended = image.pixel(50, 20);
            verify(blended.r > 0.35 && blended.r < 0.65 && blended.b > 0.9, "half the blue over white: " + blended);
        }
        function test_mailWiderThanTheColumnIsShrunkToFit() {
            // Newsletters built for a fixed 740 px, read in a narrower column.
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<table width="740" cellspacing="0" cellpadding="0"><tr><td height="100">Wide</td></tr></table>'
                    + '<img src="cid:form" width="200" height="100">'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            verify(document.layoutWidth < 740, "the column is narrower than the mail: " + document.layoutWidth);
            verify(document.fitScale < 1 && document.fitScale >= 0.75, "the mail is shrunk: " + document.fitScale);
            verify(document.documentWidth <= document.layoutWidth,
                "it fits the column: " + document.documentWidth + " of " + document.layoutWidth);
            // The picture is found where it is drawn, at its shrunk height.
            let rows = 0;
            for (let y = 0; y < document.documentHeight; y++)
                if (document.imageAt(20, y) === "cid:form")
                    rows++;
            verify(Math.abs(rows - 100 * document.fitScale) <= 3, "the picture is " + rows + " px high");
        }
        function test_muchWiderMailScrollsInstead() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<table width="1200" cellspacing="0" cellpadding="0"><tr><td>Very wide</td></tr></table>'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            compare(document.fitScale, 1);
            verify(document.documentWidth >= 1200, "it keeps its size and scrolls: " + document.documentWidth);
        }
        function test_menuKeyOffersEveryPicture() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<img src="cid:form" width="20" height="20">'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            document.forceActiveFocus();
            keyClick(Qt.Key_Menu);
            const menu = findChild(view, "pictureMenu");
            tryVerify(() => menu.opened);
            compare(menu.items.map(item => item.label), ["Save picture"]);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(fixture.saved.map(file => file.id), ["form"]);
        }
    }
}
