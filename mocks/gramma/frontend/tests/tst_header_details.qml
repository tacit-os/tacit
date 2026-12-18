import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail

Item {
    id: fixture
    width: 1280
    height: 900

    // Answers loadHeaders as grammad would, after a turn of the event loop.
    QtObject {
        id: client
        property var asked: []
        signal headersLoaded(string messageId, var headers, bool ok)
        function loadHeaders(id) {
            asked = asked.concat([id]);
            Qt.callLater(() => client.headersLoaded(id, [
                {name: "Received", value: "from relay.example.org by mx.example.net"},
                {name: "From", value: "Mara Klein <mara@example.com>"},
                {name: "Reply-To", value: "\"Studio, Moss\" <studio@example.com>"},
                {name: "To", value: "lorenz@example.com"},
                {name: "Date", value: "Tue, 01 Dec 2026 09:00:00 +0000"},
                {name: "Subject", value: "Palettes"}], true));
        }
    }
    QtObject {
        id: session
        property var mailboxClient: client
        readonly property color agentInk: K.Kit.tokens.inkMeta
        readonly property bool canReplyAll: false
        readonly property var accounts: []
        readonly property var ui: ({searching: false})
        readonly property var settings: ({bodyInk: "main"})
        readonly property var quotedHistoryExpansion: ({})
        readonly property var approvedRemoteImages: ({})
        readonly property var htmlCache: null
        property int toggles: 0
        function highlight(text) { return text; }
        function names(text) { return text; }
    }

    Mail.ThreadMessage {
        id: message
        width: 720
        controller: session
        entry: ({id: "palettes", from: "Mara Klein", address: "mara@example.com", to: "lorenz@example.com",
            subject: "Palettes", body: "Here they are."})
        textInset: 24
        expanded: true
        hasPrevious: false
        hasNext: false
        actionsVisible: false
        onToggleRequested: session.toggles++
    }

    TestCase {
        name: "HeaderDetails"
        when: windowShown

        function details() { return findChild(message, "headerDetails-palettes"); }
        function button() { return findChild(details(), "headerDetailsButton"); }
        function cardShown() { return details().shown; }
        function addresses() {
            const found = [];
            const walk = item => {
                if (item.objectName === "headerAddress" && item.visible)
                    found.push(item.text);
                for (const child of item.children ?? [])
                    walk(child);
            };
            walk(details().children[0].parent);
            return found;
        }

        function init() {
            details().close();
            details().loadedId = "";
            client.asked = [];
            session.toggles = 0;
            mouseMove(fixture, fixture.width - 4, fixture.height - 4);
            tryVerify(() => !cardShown());
        }

        function test_aPassingPointerOpensNothing() {
            const dots = button();
            verify(dots.visible, "the dots sit beside the sender");
            mouseMove(dots, dots.width / 2, dots.height / 2);
            wait(200);
            mouseMove(fixture, fixture.width - 4, fixture.height - 4);
            wait(700);
            verify(!cardShown(), "a passing pointer opened the header");
            compare(client.asked.length, 0);
        }

        function test_restingShowsTheHeaderUntilThePointerLeaves() {
            const dots = button();
            mouseMove(dots, dots.width / 2, dots.height / 2);
            tryVerify(() => cardShown(), 2000);
            compare(client.asked, ["palettes"]);
            verify(!details().pinned);
            tryVerify(() => details().fields.length === 6, 1000, "grammad's header replaces the main fields");
            mouseMove(fixture, fixture.width - 4, fixture.height - 4);
            tryVerify(() => !cardShown(), 1000);
        }

        function test_aPressKeepsItOpenAndAPressElsewhereCloses() {
            const dots = button();
            mouseClick(dots);
            verify(cardShown());
            verify(details().pinned);
            compare(session.toggles, 0, "the press did not fold the mail");
            mouseMove(fixture, fixture.width - 4, fixture.height - 4);
            wait(400);
            verify(cardShown(), "a kept header stays when the pointer leaves");
            mouseClick(fixture, fixture.width - 4, fixture.height - 4);
            tryVerify(() => !cardShown());
        }

        function test_aSecondPressOnTheDotsCloses() {
            const dots = button();
            mouseClick(dots);
            verify(cardShown());
            mouseClick(dots);
            tryVerify(() => !cardShown());
            compare(session.toggles, 0);
        }

        function test_enterOpensAndEscCloses() {
            const dots = button();
            dots.forceActiveFocus();
            verify(dots.activeFocus, "the dots take the keyboard");
            keyClick(Qt.Key_Return);
            verify(details().pinned, "Enter keeps the header open");
            keyClick(Qt.Key_Escape);
            tryVerify(() => !cardShown());
            verify(dots.activeFocus, "Esc gives the keyboard back to the dots");
        }

        function test_peopleComeFirstWithTheirAddresses() {
            mouseClick(button());
            tryVerify(() => details().fields.length === 6, 1000);
            const content = details().content;
            compare(content.people.map(group => group.name), ["From", "Reply-To", "To"]);
            compare(content.people[1].people[0].name, "Studio, Moss");
            compare(content.facts.map(field => field.name), ["Date", "Subject"]);
            compare(content.rest.map(field => field.name), ["Received"]);
        }

        function test_aFoldedMailShowsNoDots() {
            message.expanded = false;
            verify(!details().visible);
            message.expanded = true;
        }
    }
}
