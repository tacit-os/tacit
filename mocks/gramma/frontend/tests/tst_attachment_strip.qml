import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail

Item {
    id: fixture
    width: 640; height: 200
    Component {
        id: stripComponent
        Mail.AttachmentStrip {
            width: fixture.width
            files: [{id: "plan", name: "Plan.pdf"}, {id: "notes", name: "Notes.txt"}]
        }
    }
    SignalSpy { id: saves; signalName: "saveRequested" }
    SignalSpy { id: previews; signalName: "previewRequested" }
    TestCase {
        name: "AttachmentStrip"
        when: windowShown
        function init() {
            K.Kit.reducedMotion = true;
            saves.clear();
            previews.clear();
        }
        function strip() {
            const strip = createTemporaryObject(stripComponent, fixture);
            saves.target = strip;
            previews.target = strip;
            waitForRendering(strip);
            return strip;
        }
        function test_clickOnlyFocuses() {
            const chip = findChild(strip(), "attachment-notes");
            mouseClick(chip, chip.width / 2, chip.height / 2);
            verify(chip.activeFocus);
            compare(saves.count, 0);
            compare(previews.count, 0);
        }
        function test_doubleClickOpens() {
            const chip = findChild(strip(), "attachment-notes");
            mouseDoubleClickSequence(chip, chip.width / 2, chip.height / 2);
            compare(previews.count, 1);
            compare(previews.signalArguments[0][0].id, "notes");
            compare(saves.count, 0);
        }
        function test_enterOpens() {
            const chip = findChild(strip(), "attachment-notes");
            chip.forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(previews.signalArguments[0][0].id, "notes");
        }
        function test_menuDownloadsTheAttachmentItOpenedOn() {
            const view = strip();
            const chip = findChild(view, "attachment-notes");
            const menu = findChild(view, "attachmentMenu");
            mouseClick(chip, chip.width / 2, chip.height / 2, Qt.RightButton);
            tryVerify(() => menu.opened);
            compare(menu.items.map(item => item.label), ["Download"]);
            menu.pick(0);
            compare(saves.count, 1);
            compare(saves.signalArguments[0][0].map(file => file.id), ["notes"]);
            compare(previews.count, 0);
        }
        function test_menuKeyOpensTheMenu() {
            const view = strip();
            const chip = findChild(view, "attachment-plan");
            const menu = findChild(view, "attachmentMenu");
            chip.forceActiveFocus();
            keyClick(Qt.Key_Menu);
            tryVerify(() => menu.opened);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(saves.signalArguments[0][0].map(file => file.id), ["plan"]);
        }
    }
}
