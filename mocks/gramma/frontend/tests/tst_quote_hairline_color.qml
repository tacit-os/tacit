import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail

Item {
    width: 640; height: 480
    Mail.LiteHtmlView {
        id: document
        width: parent.width
        html: "<p>New content</p><div data-tacit-quoted-history hidden><blockquote>Cited content</blockquote></div>"
        quotedHistoryExpanded: true
    }
    TestCase {
        name: "QuoteHairlineColor"
        when: windowShown
        function test_qmlMatchesTheNativeHeaderRule() {
            tryVerify(() => document.ready);
            const browser = findChild(document, "liteHtmlDocument");
            const expected = Qt.alpha(K.Kit.tokens.inkMain, K.Kit.tokens.wash.current + 0.04);
            compare(document.quoteRuleColor, expected);
            verify(browser.html.includes("border-left:1px solid rgba("));
            verify(browser.documentHeight > browser.quoteToggleY + K.Kit.tokens.height.action);
            const expanded = browser.documentHeight;
            document.quotedHistoryExpanded = false;
            tryVerify(() => browser.documentHeight < expanded);
            compare(findChild(document, "liteHtmlDocument"), browser);
        }
    }
}
