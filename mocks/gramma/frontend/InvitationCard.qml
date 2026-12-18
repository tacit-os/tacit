import QtQuick
import Tacit.Kit as K

// The event a mail carries (an invitation, or its cancellation), above the mail's text: what, when, where and who
// asks, in this computer's time. Taking it into a calendar belongs to a calendar service and comes with one.
Rectangle {
    id: card

    // {method, summary, start, end, allDay, location, organizer: {name, email}, repeats, cancelled}; start and end
    // are times in milliseconds (for a whole day, its local midnight).
    property var invitation: null
    // The sender's address: an organiser who sent the mail is not named twice.
    property string senderAddress: ""
    // Today, for the day's words; a test sets it.
    property date now: new Date()

    readonly property var t: K.Kit.tokens
    property var locale: Qt.locale(Qt.uiLanguage || Qt.locale().name)
    readonly property var organizer: invitation?.organizer ?? null
    readonly property bool organizerShown: !!organizer?.email
        && organizer.email.toLowerCase() !== senderAddress.toLowerCase()

    // A day by its distance from today, as the mail list says it: today, tomorrow, a weekday within the week, else
    // the date, with its year only when it is not this one.
    function dayLabel(at) {
        const day = new Date(at.getFullYear(), at.getMonth(), at.getDate());
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const days = Math.round((day - today) / 86400000);
        if (days === 0)
            return qsTr("Today");
        if (days === 1)
            return qsTr("Tomorrow");
        if (days > 1 && days < 7)
            return locale.toString(at, "dddd");
        return locale.toString(at, at.getFullYear() === now.getFullYear()
            ? qsTr("dddd d MMMM") : qsTr("dddd d MMMM yyyy"));
    }
    function clock(at) { return locale.toString(at, "HH:mm"); }
    function sameDay(a, b) { return a.toDateString() === b.toDateString(); }

    // When, in one line: the day and the hours, or the days.
    readonly property string when: {
        if (!invitation)
            return "";
        const start = new Date(invitation.start);
        const end = invitation.end ? new Date(invitation.end) : null;
        if (invitation.allDay)
            return end && !sameDay(start, end) ? qsTr("%1 to %2").arg(dayLabel(start)).arg(dayLabel(end)) : dayLabel(start);
        if (!end)
            return qsTr("%1, %2").arg(dayLabel(start)).arg(clock(start));
        if (sameDay(start, end))
            return qsTr("%1, %2–%3").arg(dayLabel(start)).arg(clock(start)).arg(clock(end));
        return qsTr("%1, %2 to %3, %4").arg(dayLabel(start)).arg(clock(start)).arg(dayLabel(end)).arg(clock(end));
    }
    readonly property string repeats: ({
        daily: qsTr("Every day"), weekly: qsTr("Every week"), monthly: qsTr("Every month"), yearly: qsTr("Every year")
    })[invitation?.repeats ?? ""] ?? ""

    objectName: "invitation"
    visible: !!invitation
    height: visible ? details.implicitHeight + 2 * t.space.m : 0
    radius: t.radius.panel
    color: Qt.alpha(t.inkMain, t.wash.action)
    Accessible.role: Accessible.Grouping
    Accessible.name: [heading.text, title.text, whenLine.text, repeatsLine.text, placeLine.text, organizerLine.text]
        .filter(Boolean).join(", ")

    Column {
        id: details
        x: card.t.space.m
        y: card.t.space.m
        width: card.width - 2 * x
        spacing: card.t.space.xs

        Row {
            spacing: card.t.space.s
            K.Symbol {
                anchors.verticalCenter: parent.verticalCenter
                text: "calendar"
                size: card.t.icon.rail
                color: card.t.inkMeta
            }
            K.TacitText {
                id: heading
                objectName: "invitationHeading"
                anchors.verticalCenter: parent.verticalCenter
                text: card.invitation?.cancelled ? qsTr("Cancelled")
                    : card.invitation?.method === "request" ? qsTr("Invitation") : qsTr("Event")
                size: "meta"
                ink: "meta"
            }
        }
        K.TacitText {
            id: title
            objectName: "invitationTitle"
            width: parent.width
            visible: text !== ""
            text: card.invitation?.summary ?? ""
            weight: "strong"
            // a cancelled event is still read, one step quieter
            ink: card.invitation?.cancelled ? "sec" : "main"
            wrapMode: Text.Wrap
        }
        K.TacitText {
            id: whenLine
            objectName: "invitationWhen"
            width: parent.width
            text: card.when
            ink: "sec"
            wrapMode: Text.Wrap
        }
        K.TacitText {
            id: repeatsLine
            width: parent.width
            visible: text !== ""
            text: card.repeats
            ink: "sec"
        }
        K.TacitText {
            id: placeLine
            objectName: "invitationPlace"
            width: parent.width
            visible: text !== ""
            text: card.invitation?.location ?? ""
            ink: "sec"
            wrapMode: Text.Wrap
        }
        K.TacitText {
            id: organizerLine
            objectName: "invitationOrganizer"
            width: parent.width
            visible: card.organizerShown
            text: card.organizerShown ? qsTr("Organised by %1").arg(card.organizer.name || card.organizer.email) : ""
            size: "meta"
            ink: "meta"
            wrapMode: Text.Wrap
        }
    }
}
