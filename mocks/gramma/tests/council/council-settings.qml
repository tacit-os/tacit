import QtQuick
import QtTest
import Gramma.Mailbox
import Tacit.Kit as K
import "file:GRAMMA/frontend" as Mail
import "file:GRAMMA/frontend/tests/fixtures/mailbox.js" as Fixture

// The design council's screens for Settings, as a person on Tacit sees them: accounts at a provider, over the
// wallpaper and under the notch. shoot-settings.sh fills in GRAMMA (this app's folder), OUTDIR and LANGUAGE ("" keeps English).
Item {
    MailLanguage { id: language }
    id: desktop
    width: 1920; height: 1080
    property string shot: ""

    Image {
        anchors.fill: parent
        source: "file:GRAMMA/../../assets/wallpapers/dusk.jpg"
        fillMode: Image.PreserveAspectCrop
    }

    // The notch, as the shell draws it at rest.
    Rectangle {
        id: notch
        anchors.horizontalCenter: parent.horizontalCenter
        y: -radius
        width: 400; height: 40 + radius
        radius: 14
        color: Qt.rgba(0.11, 0.105, 0.1, 0.94)
        Row {
            anchors.left: parent.left; anchors.leftMargin: 22
            anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            spacing: 14
            K.Symbol { text: "search"; size: 18 }
            K.TacitText { text: "1"; size: "row" }
        }
        K.TacitText { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 10; text: "09:51"; size: "row" }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 22
            anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            spacing: 8
            K.Symbol { text: "wifi"; size: 18 }
            K.Symbol { text: "battery"; size: 18 }
            K.TacitText { text: "84 %"; size: "row" }
        }
    }

    Item {
        id: window
        x: 100; y: 64; width: 1720; height: 972
        K.WindowGround { anchors.fill: parent }
    }
    // Stands in for grammad: what removing an account would lose, its folders, a new app password.
    QtObject {
        id: client
        signal disconnectSummaryLoaded(string id, var info, bool ok)
        signal internetAccountDisconnected(string id, bool removed, bool ok)
        signal accountFoldersLoaded(string id, var settings, bool ok)
        signal accountFoldersSaved(string id, var settings, bool ok)
        signal internetAccountReconnected(string account, bool ok, string error)
        function disconnectInternetAccount(id, remove) { Qt.callLater(() => internetAccountDisconnected(id, remove, true)); }
        function loadAccounts() {}
        function loadLater() {}
        function imagePolicy() {}
        function loadDisconnectSummary(id) { Qt.callLater(() => disconnectSummaryLoaded(id, {drafts: 1, waiting: 0, uncertain: 0}, true)); }
        function loadFolderSettings() {}
        function loadAccountFolders(id) {
            Qt.callLater(() => accountFoldersLoaded(id, {
                available: ["INBOX", "Archive", "Junk", "Sent Items", "Deleted Items", "Receipts"],
                assigned: {Archive: "Archive", Sent: "Sent Items", Trash: "Deleted Items"}, manual: {}}, true));
        }
        function saveAccountFolders() {}
        function reconnectInternetAccount() {}
    }
    Component {
        id: sessionComponent
        Mail.WorkspaceSession { reduceAction: Fixture.reduce; queryRows: Fixture.results }
    }
    Component {
        id: workspaceComponent
        Mail.Workspace { anchors.fill: parent }
    }

    TestCase {
        name: "CouncilSettings"
        when: windowShown
        function initTestCase() {
            if ("LANGUAGE" !== "")
                language.select("LANGUAGE");
            const request = new XMLHttpRequest();
            request.open("GET", "file:GRAMMA/frontend/mac-preview/build-local/qml/dusk.json", false);
            request.send();
            K.Kit.live.pal = JSON.parse(request.responseText);
            K.Kit.reducedMotion = true;
        }
        property var state: null
        property var workspace: null
        // Two accounts at a provider, both synced a little earlier. trouble names what goes wrong: "signIn" (Work
        // signed out), "folders" (Personal misses a folder), "password" (Personal needs a new app password),
        // "offline" (Personal disconnected, its local copy kept).
        function open(trouble) {
            window.width = 1720;
            state = createTemporaryObject(sessionComponent, window);
            const data = Fixture.initial("settings");
            data.accounts = [
                {id: "personal", name: "Personal", email: "lorenz@example.com", atProvider: true,
                    state: trouble === "offline" ? "signed_out" : "",
                    signIn: ["password", "offline", "folders"].includes(trouble) ? "password" : "google",
                    categories: ["password", "offline", "folders"].includes(trouble) ? [] : ["personal", "promotions", "social", "updates"]},
                {id: "work", name: "Work", email: "lorenz@moss.example", signIn: "fastmail", atProvider: true, providerSignature: true}];
            state.data = data;
            state.mailboxClient = client;
            state.hasLoadedAccounts = true;
            state.loadingAccounts = false;
            // Nine minutes before the notch's clock (09:51).
            const synced = new Date().setHours(9, 42, 0, 0);
            const folders = {Archive: "Archive", Spam: "Spam", Sent: "Sent", Trash: "Trash"};
            state.syncStatusByAccount = {
                personal: trouble === "folders" ? {failed: false, lastSynced: synced, folders: {Archive: "Archive", Sent: "Sent", Trash: "Trash"}}
                    : trouble === "password" ? {failed: true, signInAgain: true, failures: 1, lastSynced: synced, folders: folders}
                    : {failed: false, lastSynced: synced, folders: folders},
                work: trouble === "signIn" ? {failed: true, lastSynced: synced, folders: folders, signInAgain: true}
                    : {failed: false, lastSynced: synced, folders: folders}};
            workspace = createTemporaryObject(workspaceComponent, window, {controller: state});
            wait(300);
        }
        // The workspace goes before the session it reads, so nothing reads a session that has gone.
        function cleanup() {
            if (workspace) workspace.destroy();
            workspace = null;
            wait(0);
        }
        function save(name) {
            wait(250);
            waitForRendering(desktop);
            grabImage(desktop.parent).save("OUTDIR/" + name + ".png");
        }
        function items(root, test, found) {
            found = found ?? [];
            if (test(root)) found.push(root);
            for (const child of root.children ?? []) items(child, test, found);
            return found;
        }
        function setting(label) {
            return items(workspace, item => item.label === label && item.options !== undefined && item.visible)[0];
        }
        function word(text) {
            return items(workspace, item => item.text === text && item.activated !== undefined && item.visible)[0];
        }
        function press(item) {
            verify(item, "the control is shown");
            mouseClick(item);
            wait(300);
        }
        function test_1_settings() {
            open("");
            save("01-settings");
            press(setting(qsTranslate("GrammaSettings", "Pictures from the web")));
            save("02-setting-menu");
            keyClick(Qt.Key_Escape); wait(300);
            press(setting(qsTranslate("GrammaSettings", "Mail text weight")));
            save("03-weight-menu");
            keyClick(Qt.Key_Escape); wait(300);
            press(setting(qsTranslate("GrammaSettings", "Signature for %1").arg("Work")));
            save("04-signature");
        }
        function test_2_account() {
            open("");
            press(setting("Work"));
            save("05-account-open");
        }
        function test_3_signIn() {
            open("signIn");
            save("06-sign-in-again");
        }
        // Removing an account asks first, naming the drafts only this computer holds.
        function test_3_remove() {
            open("");
            press(setting("Work"));
            const remove = word(qsTranslate("GrammaSettings", "Remove account"));
            verify(remove, "the control is shown");
            wait(300);
            // Its question, as the Kit shows it for a preview (a press here loses focus before the shot).
            remove.previewState = "confirming";
            save("07-remove-asks");
        }
        function test_4_folders() {
            open("folders");
            save("08-folders-missing");
            const spam = items(workspace, item => item.parent?.modelData === "Spam" && item.activated !== undefined && item.visible)[0];
            press(spam);
            save("09-folder-menu");
        }
        function test_5_password() {
            open("password");
            press(word(qsTranslate("GrammaSettings", "Enter a new app password")));
            save("10-app-password");
        }
        function test_6_offline() {
            open("offline");
            press(setting("Personal"));
            save("11-local-copy");
        }
        function test_7_narrow() {
            open("");
            window.width = 900;
            wait(300);
            save("12-narrow");
        }
    }
}
