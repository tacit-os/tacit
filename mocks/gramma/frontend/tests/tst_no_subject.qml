import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail

Item {
    width: 800; height: 200
    QtObject {
        id: controller
        property var ui: ({selected: "", draftId: "", view: "read"})
        property int signedInAccountCount: 1
        property color agentInk: K.Kit.tokens.inkMeta
        function agentDraft(id) { return null; }
        function highlight(text) { return text; }
    }
    Mail.MessagePreview {
        id: preview
        width: parent.width
        controller: controller
        modelData: ({id: "blank", from: "Sender", subject: "", unread: true, time: "12:00", files: []})
    }
    TestCase {
        name: "NoSubject"
        when: windowShown
        function test_mailWithoutSubjectSaysSoQuietly() {
            const subject = findChild(preview, "messageListSubject");
            compare(subject.text, "No subject");
            compare(subject.ink, "quiet", "even unread, the stand-in is not a subject");
            preview.modelData = Object.assign({}, preview.modelData, {subject: "  "});
            compare(subject.text, "No subject");
            preview.modelData = Object.assign({}, preview.modelData, {subject: "Hello"});
            compare(subject.text, "Hello");
            compare(subject.ink, "main");
        }
    }
}
