import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail

Item {
    id: fixture
    width: 1280
    height: 900
    property var saved: []
    readonly property string pixel: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACgAAAAUCAIAAABwJOjsAAAAIklEQVR42mNoGCDAMGrxqMWjFo9aPGrxqMWjFo9aPHIsBgA127A9f7B4fQAAAABJRU5ErkJggg=="

    QtObject {
        id: session
        property var mailboxClient: null
        readonly property color agentInk: K.Kit.tokens.inkMeta
        readonly property bool canReplyAll: false
        readonly property var accounts: []
        readonly property var ui: ({searching: false})
        readonly property var settings: ({bodyInk: "main"})
        readonly property var quotedHistoryExpansion: ({})
        readonly property var approvedRemoteImages: ({})
        readonly property var htmlCache: null
        function highlight(text) { return text; }
        function names(text) { return text; }
        function saveAttachment(files) { fixture.saved = fixture.saved.concat(files); }
    }

    Mail.ThreadMessage {
        id: message
        width: 640
        controller: session
        // Apple Mail sends a picture placed in plain text between two text pieces; it keeps its place.
        entry: ({id: "picture-in-text", from: "Sender", to: "me@example.test", body: "Hello,\n\nForm:\n\nMileage: 1000 km",
            files: [{id: "form", messageId: "picture-in-text", name: "form.png", kind: "image", inline: false,
                    textOffset: 13, inlineSource: fixture.pixel, width: 40, height: 20},
                {id: "terms", messageId: "picture-in-text", name: "terms.pdf", kind: "document", inline: false}]})
        textInset: 24
        expanded: true
        hasPrevious: false
        hasNext: false
        actionsVisible: false
    }

    Mail.ThreadMessage {
        id: waiting
        y: 600
        width: 640
        controller: session
        // The picture has not arrived: its room is kept so the text after it does not move.
        entry: ({id: "waiting-picture", from: "Sender", to: "me@example.test", body: "Hello,\n\nForm:\n\nMileage: 1000 km",
            files: [{id: "late", messageId: "waiting-picture", name: "late.png", kind: "image", inline: false,
                textOffset: 13, width: 1200, height: 600}]})
        textInset: 24
        expanded: true
        hasPrevious: false
        hasNext: false
        actionsVisible: false
    }

    Mail.ThreadMessage {
        id: broken
        x: 640
        width: 640
        controller: session
        // grammad cannot deliver the picture: the test socket answers 404 for attachments.
        entry: ({id: "broken-picture", from: "Sender", to: "me@example.test", body: "Hello,\n\nForm:\n\nMileage: 1000 km",
            files: [{id: "lost", messageId: "broken-picture", name: "lost.png", kind: "image", inline: false,
                textOffset: 13, width: 40, height: 20,
                inlineSource: "gramma-image://mail/v1/messages/broken-picture/attachments/lost"}]})
        textInset: 24
        expanded: true
        hasPrevious: false
        hasNext: false
        actionsVisible: false
    }

    TestCase {
        name: "PlainTextPicture"

        function attachmentNames(item) {
            const names = [];
            const visit = parent => {
                for (const child of parent.children) {
                    if (child.files !== undefined && child.onSaveRequested !== undefined && child.visible)
                        names.push(...child.files.map(file => file.name));
                    visit(child);
                }
            };
            visit(item);
            return names;
        }

        function test_lostPictureSaysSoAndReturnsToTheAttachments() {
            const failure = findChild(broken, "plainMailPictureFailure");
            tryVerify(() => failure.visible, 5000);
            compare(failure.text, "Could not load lost.png. It is with the attachments.");
            verify(!findChild(broken, "plainMailPicturePlaceholder").visible, "the placeholder gives way");
            compare(attachmentNames(broken), ["lost.png"]);
        }

        function test_waitingPictureKeepsItsRoom() {
            const placeholder = findChild(waiting, "plainMailPicturePlaceholder");
            verify(placeholder && placeholder.visible, "a placeholder stands for the picture");
            compare(placeholder.width, waiting.textWidth, "a wide picture is scaled to the text");
            compare(placeholder.height, Math.round(waiting.textWidth / 2), "its height keeps the picture's proportions");
            const texts = paragraphs(waiting, []);
            const top = item => item.mapToItem(waiting, 0, 0).y;
            compare(placeholder.parent.height, placeholder.height, "the room is the placeholder's");
            verify(top(texts[1]) >= top(placeholder) + placeholder.height, "the text after it starts below its room");
        }
        when: windowShown

        function paragraphs(item, found) {
            for (const child of item.children) {
                if (child.objectName === "plainMailParagraph" && child.visible)
                    found.push(child);
                paragraphs(child, found);
            }
            return found;
        }

        function test_pictureStandsBetweenItsText() {
            const picture = findChild(message, "plainMailPicture");
            verify(picture, "the picture is shown in the text");
            tryVerify(() => picture.ready);
            const texts = paragraphs(message, []);
            compare(texts.map(text => text.text), ["Hello,\n\nForm:", "Mileage: 1000 km"]);
            const top = item => item.mapToItem(message, 0, 0).y;
            verify(top(texts[0]) + texts[0].height <= top(picture), "the picture follows the text before it");
            verify(top(picture) + picture.height <= top(texts[1]), "the text after it follows the picture");
        }

        function test_onlyTheOtherFileIsAnAttachment() {
            const names = [];
            const visit = item => {
                for (const child of item.children) {
                    if (child.files !== undefined && child.onSaveRequested !== undefined)
                        names.push(...child.files.map(file => file.name));
                    visit(child);
                }
            };
            visit(message);
            compare(names, ["terms.pdf"]);
        }

        function test_pictureMenuSavesThePicture() {
            fixture.saved = [];
            const picture = findChild(message, "plainMailPicture");
            tryVerify(() => picture.ready);
            const document = findChild(picture, "liteHtmlDocument");
            let spot = null;
            // Away from the picture's edges: the message may sit at a fractional position.
            for (let y = 4; y < document.documentHeight && !spot; y += 2)
                for (let x = 4; x < 40 && !spot; x += 10)
                    if (document.imageAt(x, y) === "cid:form")
                        spot = Qt.point(x, y);
            verify(spot, "the picture is under the pointer somewhere");
            mouseClick(document, spot.x, spot.y, Qt.RightButton);
            const menu = findChild(picture, "pictureMenu");
            tryVerify(() => menu.opened);
            menu.pick(0);
            compare(fixture.saved.map(file => file.id), ["form"]);
        }
    }
}
