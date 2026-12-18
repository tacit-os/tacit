import QtQuick
import QtTest
import Gramma.Mailbox
import Tacit.Kit as K
import ".." as Mail

Item {
    width: 640
    height: 480

    QtObject {
        id: session
        property var mailboxClient: null
        readonly property color agentInk: K.Kit.tokens.inkMeta
        readonly property bool canReplyAll: false
        readonly property var accounts: []
        readonly property var ui: ({searching: false})
        readonly property var settings: ({bodyInk: "smart"})
        readonly property var quotedHistoryExpansion: ({})
        readonly property var approvedRemoteImages: ({})
        readonly property var htmlCache: null
        function highlight(text) { return text; }
        function names(text) { return text; }
    }
    QtObject {
        id: realMailbox
        signal imagePolicyLoaded(string id, int revision, var result, bool ok)
    }

    MailLanguage { id: language }

    Mail.ThreadMessage {
        id: message
        width: parent.width
        controller: session
        entry: ({id: "forward", from: "Me", to: "sender@example.test", outgoing: true, body: "OK",
            status: "queued", bodyParts: {text: [
                {kind: "content", content: "OK\r\n\r\n"},
                {kind: "quotedHistory", content: "---------- Forwarded message ----------\r\nOriginal"}
            ]}})
        textInset: 24
        expanded: true
        hasPrevious: false
        hasNext: false
        actionsVisible: false
    }

    TestCase {
        name: "SendStatusAndShortBody"
        when: windowShown

        function test_liveQueuedMailShowsSending() {
            session.mailboxClient = realMailbox;
            compare(findChild(message, "deliveryStatus-forward").text, "Sending…");
            try {
                language.select("de");
                compare(findChild(message, "deliveryStatus-forward").text, "Wird gesendet…");
            } finally {
                language.select("en");
            }
            compare(findChild(message, "deliveryStatus-forward").text, "Sending…");
            session.mailboxClient = null;
        }

        function test_shortIntroductionBeforeCollapsedForward() {
            const paragraph = findChild(message, "plainMailParagraph");
            verify(paragraph.visible);
            verify(paragraph.height > 0);
            compare(paragraph.text, "OK");
            verify(findChild(message, "quotedHistory-forward").visible);
        }
    }
}
