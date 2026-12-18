import QtQuick
import QtTest
import Gramma.Html
import ".." as Mail
import "../mail-store.js" as Store

Item {
    width: 640
    height: 480

    Mail.SelectableMailText {
        id: body
        width: parent.width
        ink: "main"
        query: "Second"
        source: "First paragraph\n\nSecond paragraph"
    }

    TextEdit { id: pasteTarget }
    LiteHtmlItem { id: renderer }

    TestCase {
        name: "ReadingAccessibility"
        when: windowShown

        function test_copyAcrossParagraphs() {
            verify(body.selectByMouse);
            body.forceActiveFocus();
            keySequence(StandardKey.SelectAll);
            compare(body.selectedText.replace(/[\n\u2028\u2029]+/g, "\n"), "First paragraph\nSecond paragraph");
            keySequence(StandardKey.Copy);
            pasteTarget.paste();
            compare(pasteTarget.text.replace(/[\n\u2028\u2029]+/g, "\n"), "First paragraph\nSecond paragraph");
        }

        function test_htmlPointsMatchCssPixels() {
            renderer.layoutWidth = 400;
            renderer.viewport = Qt.rect(0, 0, 400, 200);
            renderer.html = '<body style="margin:0"><div style="font-size:16px;line-height:1">Text</div></body>';
            tryVerify(() => renderer.documentHeight > 0);
            const pixelHeight = renderer.documentHeight;
            const revision = renderer.layoutRevision;
            renderer.html = '<body style="margin:0"><div style="font-size:12pt;line-height:1">Text</div></body>';
            tryVerify(() => renderer.layoutRevision > revision);
            compare(renderer.documentHeight, pixelHeight);
        }

        function test_htmlUsesDecodedUnicodeDespiteLegacyCharset_data() {
            return [{tag: "meta charset", meta: '<meta charset="iso-8859-1">'},
                {tag: "http equiv", meta: '<meta http-equiv="Content-Type" content="text/html; charset=windows-1252">'}];
        }

        function test_htmlUsesDecodedUnicodeDespiteLegacyCharset(row) {
            renderer.layoutWidth = 400;
            renderer.viewport = Qt.rect(0, 0, 400, 200);
            renderer.searchTerm = "für";
            const revision = renderer.layoutRevision;
            renderer.html = '<html><head>' + row.meta + '</head><body>Ein Text für alle.</body></html>';
            tryVerify(() => renderer.layoutRevision > revision);
            compare(renderer.searchMatchCount, 1);
            renderer.searchTerm = "";
        }

        function test_readerStylesPreserveDocumentStructure() {
            const readerStyle = "<style>body{margin:0}</style>";
            const original = '<!-- Mail --><!DOCTYPE html><HTML lang="de"><HEAD data-label="a > b">'
                + '<meta charset="utf-8"><style>body{margin:8px}</style></HEAD><BODY>Text</BODY></HTML>';
            compare(Store.withReaderStyles(original, readerStyle),
                original.replace('<meta charset', readerStyle + '<meta charset'));
            compare(Store.withReaderStyles('<!doctype html><html><body>Text</body></html>', readerStyle),
                '<!doctype html><html><head>' + readerStyle + '</head><body>Text</body></html>');
            compare(Store.withReaderStyles('<p>Text</p>', readerStyle),
                '<html><head>' + readerStyle + '</head><body><p>Text</p></body></html>');
        }

        function test_readerStylesKeepStandardMode() {
            const style = '<style>.probe{height:30px}.PROBE{height:60px}</style>';
            const html = '<!doctype html><html><head></head><body style="margin:0">'
                + '<div class="probe">Text</div></body></html>';
            renderer.layoutWidth = 400;
            renderer.viewport = Qt.rect(0, 0, 400, 200);
            let revision = renderer.layoutRevision;
            renderer.html = style + html;
            tryVerify(() => renderer.layoutRevision > revision);
            compare(renderer.documentHeight, 60);
            revision = renderer.layoutRevision;
            renderer.html = Store.withReaderStyles(html, style);
            tryVerify(() => renderer.layoutRevision > revision);
            compare(renderer.documentHeight, 30);
        }

        function test_smartInkKeepsReadableTextAndAuthoredBackground() {
            const source = '<style>p{color:rgb(5, 5, 5)} b{color:#fff}</style>'
                + '<p style="color: #111">Dark <font color="navy">navy</font></p>';
            const adjusted = renderer.lightenDarkText(source, "#eeeeee", "#202020");
            verify(adjusted !== source);
            verify(!adjusted.includes("rgb(5, 5, 5)"));
            verify(!adjusted.includes("color: #111"));
            verify(!adjusted.includes('color="navy"'));
            verify(adjusted.includes("color:#fff"));
            const stationery = '<body style="background:white;color:black">Mail</body>';
            compare(renderer.lightenDarkText(stationery, "#eeeeee", "#202020"), stationery);
            compare(renderer.lightenDarkText(source, "#111111", "#eeeeee"), source);
        }
    }
}
