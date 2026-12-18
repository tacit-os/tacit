import QtQuick
import QtCore
import QtTest
import ".." as Mail

// The person's settings outlast a restart: a new session on the same settings file reads them back. Without a file
// (as in the other tests) nothing is kept.
Item {
    id: fixture
    width: 400
    height: 300

    readonly property string file: StandardPaths.writableLocation(StandardPaths.TempLocation)
        + "/gramma-settings-test-" + Date.now() + ".ini"

    Component {
        id: sessionComponent
        Mail.WorkspaceSession {}
    }

    TestCase {
        name: "SettingsKept"
        when: windowShown

        function test_settingsOutlastARestart() {
            const first = createTemporaryObject(sessionComponent, fixture, {settingsFile: fixture.file});
            first.act("setting", {key: "signatures", value: {"managed-imap-mail@example.test": "Kind regards\nLorenz"}});
            first.act("setting", {key: "undoSeconds", value: 20});
            first.act("setting", {key: "agentDrafts", value: false});
            first.act("setting", {key: "reducedMotion", value: true});
            first.destroy();
            wait(0);
            const second = createTemporaryObject(sessionComponent, fixture, {settingsFile: fixture.file});
            compare(second.settings.signatures["managed-imap-mail@example.test"], "Kind regards\nLorenz");
            compare(second.settings.undoSeconds, 20);
            compare(second.settings.agentDrafts, false);
            compare(second.settings.reducedMotion, true);
        }

        // The provider's signature fills an account's own while the person has written none, follows the provider while
        // it is the one taken, and never replaces what the person wrote.
        function test_providerSignatureNeverReplacesTheOwn() {
            const session = createTemporaryObject(sessionComponent, fixture);
            session.takeProviderSignature("gmail", "Lorenz\nFrom Gmail");
            compare(session.settings.signatures.gmail, "Lorenz\nFrom Gmail");
            session.takeProviderSignature("gmail", "Lorenz\nChanged at Gmail");
            compare(session.settings.signatures.gmail, "Lorenz\nChanged at Gmail");
            session.act("setting", {key: "signatures", value: Object.assign({}, session.settings.signatures, {gmail: "Mine"})});
            session.takeProviderSignature("gmail", "Lorenz\nChanged again");
            compare(session.settings.signatures.gmail, "Mine");
            session.takeProviderSignature("other", "");
            compare(session.settings.signatures.other, undefined);
        }

        function test_withoutAFileNothingIsKept() {
            const first = createTemporaryObject(sessionComponent, fixture);
            first.act("setting", {key: "undoSeconds", value: 30});
            first.destroy();
            wait(0);
            const second = createTemporaryObject(sessionComponent, fixture);
            compare(second.settings.undoSeconds, 10);
        }
    }
}
