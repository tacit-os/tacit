import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Tacit.Kit as K
import "mail-store.js" as MailStore

// The three dots beside a sender and the header the mail arrived with. Resting the pointer on the dots for as long as
// a tooltip waits shows the header until the pointer leaves the dots and the card; a passing pointer opens nothing.
// A press or Enter keeps it open, so its addresses can be selected and copied; a press elsewhere or Esc closes it.
Item {
    id: details

    required property var client
    required property var entry
    readonly property var t: K.Kit.tokens

    property bool pinned: false
    property bool peeking: false
    readonly property bool shown: pinned || peeking
    property var fields: []
    property string loadedId: ""
    readonly property var content: MailStore.headerDetails(fields)

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    function load() {
        const id = entry.id ?? "";
        if (loadedId === id)
            return;
        loadedId = id;
        fields = MailStore.entryHeaderFields(entry);
        if (client && id)
            client.loadHeaders(id);
    }
    function pin() {
        load();
        pinned = true;
        card.forceActiveFocus();
    }
    function close() {
        pinned = false;
        peeking = false;
    }
    onEntryChanged: if ((entry.id ?? "") !== loadedId) { loadedId = ""; close(); }
    onShownChanged: if (shown) load()

    Connections {
        target: details.client
        ignoreUnknownSignals: true
        function onHeadersLoaded(id, headers, ok) {
            // Only the answer for the mail shown now; an empty header keeps the main fields.
            if (ok && id === details.loadedId && headers.length)
                details.fields = headers;
        }
    }

    K.IconButton {
        id: button
        objectName: "headerDetailsButton"
        anchors.centerIn: parent
        symbol: "more_horiz"
        size: details.t.icon.rail
        label: qsTr("Header details")
        checked: details.pinned
        onActivated: details.pinned ? details.close() : details.pin()
    }

    // As long as a tooltip waits: the pointer must rest on the dots before the header shows.
    Timer {
        interval: 600
        running: button.hovered && !details.shown
        onTriggered: details.peeking = true
    }
    Timer {
        // A short grace lets the pointer cross the gap between the dots and the card.
        interval: K.Kit.ms(details.t.motion.hover.ms) + 100
        running: details.peeking && !details.pinned && !button.hovered && !cardHover.hovered
        onTriggered: details.peeking = false
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.ApplicationShortcut
        enabled: details.shown
        onActivated: {
            const wasPinned = details.pinned;
            details.close();
            if (wasPinned)
                button.forceActiveFocus();
        }
    }

    Popup {
        id: popup
        objectName: "headerDetailsCard"
        parent: button
        visible: details.shown
        y: button.height + details.t.space.xs
        x: 0
        margins: details.t.space.l
        padding: 0
        width: Math.min(520, details.Window.width - 2 * details.t.space.l)
        height: Math.min(card.implicitHeight, details.Window.height * 0.6)
        // Presses on the dots toggle; a press anywhere else closes.
        closePolicy: details.pinned ? Popup.CloseOnPressOutsideParent : Popup.NoAutoClose
        onClosed: details.close()
        background: null
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: K.Kit.ms(details.t.motion.fadeFast.ms) }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: K.Kit.ms(details.t.motion.hover.ms) }
        }

        contentItem: Rectangle {
            id: card
            implicitHeight: lines.implicitHeight + 2 * details.t.space.m
            radius: details.t.radius.slab
            color: details.t.overlay
            border.width: 1
            border.color: Qt.alpha(details.t.inkMain, 0.10)
            activeFocusOnTab: false
            Accessible.role: Accessible.Pane
            Accessible.name: qsTr("Header details")

            HoverHandler { id: cardHover }

            Flickable {
                id: scroller
                anchors.fill: parent
                anchors.margins: details.t.space.m
                contentHeight: lines.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: lines
                    width: scroller.width
                    spacing: details.t.space.s

                    Repeater {
                        model: details.content.people
                        delegate: RowLayout {
                            id: group
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: details.t.space.m
                            FieldName { text: group.modelData.name }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: details.t.space.xs
                                Repeater {
                                    model: group.modelData.people
                                    delegate: ColumnLayout {
                                        id: person
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 0
                                        FieldText {
                                            visible: person.modelData.name !== ""
                                            text: person.modelData.name
                                            color: details.t.inkMain
                                        }
                                        FieldText {
                                            objectName: "headerAddress"
                                            text: person.modelData.email
                                            color: person.modelData.name !== "" ? details.t.inkSec : details.t.inkMain
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Repeater {
                        model: details.content.facts
                        delegate: RowLayout {
                            id: fact
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: details.t.space.m
                            FieldName { text: fact.modelData.name }
                            FieldText { text: fact.modelData.value; color: details.t.inkMain }
                        }
                    }

                    // Every other field as it was sent, in its order: the rest of what the header says.
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: details.t.space.xs
                        Layout.bottomMargin: details.t.space.xs
                        implicitHeight: 1
                        color: Qt.alpha(details.t.inkMain, 0.10)
                        visible: details.content.rest.length > 0
                    }
                    Repeater {
                        model: details.content.rest
                        delegate: RowLayout {
                            id: raw
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: details.t.space.m
                            FieldName { text: raw.modelData.name; code: true }
                            FieldText {
                                text: raw.modelData.value
                                color: details.t.inkSec
                                font.family: details.t.font.code
                                font.pixelSize: details.t.size.fileText
                            }
                        }
                    }
                }
            }
            K.ScrollBar { view: scroller; anchors.fill: scroller }
        }
    }

    // A field's name: the meta ink, right-aligned in a column wide enough for "DKIM-Signature".
    component FieldName: K.TacitText {
        property bool code: false
        Layout.preferredWidth: 120
        Layout.alignment: Qt.AlignTop
        horizontalAlignment: Text.AlignRight
        size: "meta"
        ink: "overlayMeta"
        cut: code ? "code" : "main"
        elide: Text.ElideRight
    }
    // A field's value: selectable, so an address can be copied.
    component FieldText: TextEdit {
        Layout.fillWidth: true
        readOnly: true
        selectByMouse: true
        wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
        selectedTextColor: details.t.inkOnAccent
        selectionColor: details.t.accent
        font.family: details.t.font.main
        font.pixelSize: details.t.size.meta
        font.weight: details.t.weight.regular
        font.variableAxes: ({wght: details.t.weight.regular, wdth: 100})
        font.hintingPreference: Font.PreferNoHinting
        renderType: TextEdit.NativeRendering
        activeFocusOnTab: false
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
}
