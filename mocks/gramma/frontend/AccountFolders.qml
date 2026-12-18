import QtQuick
import QtQuick.Layouts
import Tacit.Kit as K

// The folders an IMAP account's server did not name for Tacit, under the account in Settings. Tacit finds Archive,
// Spam, Sent and Trash on its own (by the server's marks or their usual names); a role it could not find is chosen
// here, from the provider's folders, and saved at once. Gmail and JMAP accounts name their folders themselves.
Column {
    id: panel
    required property var client
    required property string accountId
    // The roles to choose a folder for: the ones not found.
    property var roles: []
    property var available: []
    property var assigned: ({})
    property var manual: ({})
    property bool loaded: false
    // What was last saved, to go back to when a choice cannot be saved.
    property var before: ({})
    property var beforeAssigned: ({})
    property bool busy: false
    property string error: ""
    spacing: K.Kit.tokens.space.s

    function requestFolders() {
        busy = true;
        error = "";
        client.loadAccountFolders(accountId);
    }

    Component.onCompleted: requestFolders()

    Connections {
        target: panel.client
        function onAccountFoldersLoaded(id, settings, ok) {
            if (id !== panel.accountId)
                return;
            panel.busy = false;
            if (ok) {
                panel.available = settings.available || [];
                panel.assigned = settings.assigned || {};
                panel.manual = settings.manual || {};
                panel.loaded = true;
                panel.before = panel.manual;
                panel.beforeAssigned = panel.assigned;
            } else {
                panel.error = qsTr("Could not check folders at your mail provider.");
            }
        }
        function onAccountFoldersSaved(id, settings, ok) {
            if (id !== panel.accountId)
                return;
            panel.busy = false;
            if (ok) {
                panel.before = panel.manual;
                // A sync now, so the account's state follows the choice.
                if (typeof panel.client.syncInbox === "function")
                    panel.client.syncInbox(panel.accountId);
            } else {
                // Back to what was saved, so the rows show what is in force.
                panel.manual = panel.before;
                panel.assigned = panel.beforeAssigned;
                panel.error = qsTr("Could not save folder choices. Each folder can only be used once.");
            }
        }
    }

    // While the folders load or cannot be read.
    K.TacitText {
        width: panel.width
        visible: !panel.loaded || !!panel.error
        text: panel.error || qsTr("Contacting your mail provider…")
        wrapMode: Text.Wrap
        size: "meta"
        ink: panel.error ? "risk" : "meta"
    }
    K.Slab {
        visible: !panel.loaded && !!panel.error
        tone: "default"
        filled: true
        text: qsTr("Try again")
        waiting: panel.busy
        onActivated: panel.requestFolders()
    }
    Repeater {
        model: panel.loaded ? panel.roles : []
        // A row per role, as Settings draws its rows: the role, the folder for it (still to choose in the main ink,
        // chosen in the meta ink, named as the provider names it) and the chevron of its menu; under it what the
        // folder is for.
        delegate: Column {
            id: role
            required property string modelData
            readonly property string chosen: panel.assigned[modelData] || ""
            readonly property string title: ({Archive: qsTr("Archive"), Spam: qsTr("Spam"), Sent: qsTr("Sent"), Trash: qsTr("Trash")})[modelData] ?? modelData
            width: panel.width
            K.WordAction {
                id: pick
                width: parent.width
                height: line.implicitHeight + K.Kit.tokens.space.s * 2
                enabled: !panel.busy
                text: ""
                Accessible.name: role.title + ", " + value.text
                onActivated: menu.openAt(pick, pick.width - menu.implicitWidth, pick.height + K.Kit.tokens.space.xs)
                RowLayout {
                    id: line
                    anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    spacing: K.Kit.tokens.space.l
                    K.TacitText { Layout.fillWidth: true; text: qsTr("%1 folder").arg(role.title) }
                    K.TacitText {
                        id: value
                        ink: role.chosen ? "meta" : "main"
                        text: role.chosen || (panel.manual[role.modelData] ? qsTr("Folder unavailable") : qsTr("Choose a folder"))
                    }
                    K.Symbol { Layout.preferredHeight: 0; text: menu.opened ? "expand_less" : "expand_more"; size: K.Kit.tokens.icon.rail; color: menu.opened ? K.Kit.tokens.inkMain : K.Kit.tokens.inkMeta }
                }
                GrammaMenu {
                    id: menu
                    items: panel.available.map(name => ({label: name, checked: role.chosen === name}))
                    // A choice is saved at once, as every setting is.
                    onPicked: index => {
                        panel.beforeAssigned = panel.assigned;
                        const changed = Object.assign({}, panel.manual, {[role.modelData]: panel.available[index]});
                        panel.manual = changed;
                        panel.assigned = Object.assign({}, panel.assigned, {[role.modelData]: changed[role.modelData]});
                        panel.busy = true;
                        panel.error = "";
                        panel.client.saveAccountFolders(panel.accountId, changed);
                    }
                }
            }
            K.TacitText {
                width: parent.width
                wrapMode: Text.Wrap
                size: "meta"
                ink: "meta"
                text: ({Archive: qsTr("Mail you archive goes here."), Spam: qsTr("Mail you mark as spam goes here."),
                        Sent: qsTr("A copy of mail you send is kept here."), Trash: qsTr("Mail you delete goes here.")})[role.modelData] ?? ""
            }
        }
    }
}
