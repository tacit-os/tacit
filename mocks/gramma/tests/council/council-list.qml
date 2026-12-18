import QtQuick
import QtTest
import Gramma.Mailbox
import Tacit.Kit as K
import "file:GRAMMA/frontend" as Mail
import "file:GRAMMA/frontend/tests/fixtures/mailbox.js" as Fixture
import "file:GRAMMA/frontend/mail-store.js" as Store

// The design council's screens for the top of the mail list: search, the mailbox's name and counts, the inbox's
// categories and the first rows, over the wallpaper and under the notch. shoot-list.sh fills in GRAMMA (this app's
// folder), OUTDIR and LANGUAGE ("" keeps English).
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
    Component {
        id: sessionComponent
        Mail.WorkspaceSession { reduceAction: Fixture.reduce; queryRows: rowsInCategory }
    }
    // The inbox as the provider sorts it: each category's rows, newest first.
    function rowsInCategory(state) {
        if (state.ui.folder !== "Inbox" || state.ui.searching) return Fixture.results(state);
        const rows = Store.mailboxMessages(state).filter(row => row.folder === "Inbox" && row.category === state.ui.category)
            .map(row => Object.assign({}, row, {folderMessageCount: 1, folderOtherStarred: false}))
            .sort((a, b) => (b.timestamp ?? 0) - (a.timestamp ?? 0));
        return Store.results(Store.replaceBackendView(state, rows,
            Store.backendViewKey(state.ui.folder, state.ui.account, state.ui.filter, state.ui.sort, state.ui.category)));
    }
    Component {
        id: workspaceComponent
        Mail.Workspace { anchors.fill: parent }
    }

    TestCase {
        name: "CouncilList"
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
        // Both accounts sort their inbox into the provider's four categories, so the inbox shows their tabs.
        function open(width) {
            if (workspace) workspace.destroy();
            if (state) state.destroy();
            wait(0);
            window.width = width;
            state = createTemporaryObject(sessionComponent, window);
            workspace = createTemporaryObject(workspaceComponent, window, {controller: state});
            const data = Fixture.initial("read");
            // One account, as most people have, so the rows carry no account's name.
            data.accounts = [Object.assign({}, data.accounts[0],
                {id: data.accounts[0].name, categories: ["personal", "promotions", "social", "updates"]})];
            const sorted = {newsletter: "promotions", colour: "promotions", book: "promotions", quiet: "updates"};
            for (const id of Object.keys(data.records)) {
                const record = data.records[id];
                record.category = sorted[id] ?? "personal";
                record.account = data.accounts[0].name;
                record.timestamp = when(record.day, record.time);
            }
            state.data = data;
            state.act("select", {id: "mara"});
            wait(300);
        }
        // The fixture's day ("Today", "Monday", "12 Oct") and time as a moment before now, as grammad gives it.
        function when(day, time) {
            const [hours, minutes] = String(time).split(":").map(Number);
            const date = new Date();
            const weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
            if (day === "Yesterday") date.setDate(date.getDate() - 1);
            else if (weekdays.includes(day)) date.setDate(date.getDate() - ((date.getDay() - weekdays.indexOf(day) + 7) % 7 || 7));
            else if (day !== "Today") {
                const parsed = new Date(day + " " + date.getFullYear());
                if (!isNaN(parsed.getTime())) date.setTime(parsed.getTime());
            }
            date.setHours(hours || 0, minutes || 0, 0, 0);
            return date.getTime();
        }
        function save(name) {
            wait(250);
            waitForRendering(desktop);
            grabImage(desktop.parent).save("OUTDIR/" + name + ".png");
        }
        function test_list() {
            open(1720);
            save("01-list");
            const tabs = findChild(workspace, "categoryTabs");
            tabs.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Right);
            save("02-list-category-keys");
            open(1100);
            save("03-list-narrow");
        }
    }
}
