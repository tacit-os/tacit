import QtQuick
import QtTest
import ".." as Mail

Item {
    width: 600; height: 300
    Mail.InvitationCard {
        id: card
        width: parent.width
        locale: Qt.locale("en_GB")
        now: new Date(2026, 11, 5, 12)
        senderAddress: "anna@example.test"
    }
    TestCase {
        name: "InvitationCard"
        when: windowShown
        function at(day, hours, minutes) { return new Date(2026, 11, day, hours ?? 0, minutes ?? 0).getTime(); }
        function show(invitation) {
            card.invitation = Object.assign({method: "request", summary: "Planning", start: 0, end: 0, allDay: false,
                location: "", organizer: null, repeats: "", cancelled: false}, invitation);
        }
        function test_noEventShowsNothing() {
            card.invitation = null;
            verify(!card.visible);
            compare(card.height, 0);
        }
        function test_whenByDayDistance_data() {
            return [
                {tag: "today", start: at(5, 9), end: at(5, 10), expected: "Today, 09:00–10:00"},
                {tag: "tomorrow without an end", start: at(6, 9), end: 0, expected: "Tomorrow, 09:00"},
                {tag: "this week", start: at(8, 14), end: at(8, 15), expected: "Tuesday, 14:00–15:00"},
                {tag: "later this year", start: at(20, 14), end: at(20, 15, 30), expected: "Sunday 20 December, 14:00–15:30"},
                {tag: "over midnight", start: at(20, 22), end: at(21, 2), expected: "Sunday 20 December, 22:00 to Monday 21 December, 02:00"},
                {tag: "next year", start: new Date(2027, 0, 4, 9).getTime(), end: 0, expected: "Monday 4 January 2027, 09:00"}
            ];
        }
        function test_whenByDayDistance(row) {
            show({start: row.start, end: row.end});
            verify(card.visible);
            compare(card.when, row.expected);
        }
        function test_wholeDays() {
            show({start: at(24), end: at(24), allDay: true});
            compare(card.when, "Thursday 24 December");
            show({start: at(24), end: at(26), allDay: true});
            compare(card.when, "Thursday 24 December to Saturday 26 December");
        }
        function test_headingSaysWhatKind() {
            show({start: at(20, 9)});
            compare(findChild(card, "invitationHeading").text, "Invitation");
            show({start: at(20, 9), method: "publish"});
            compare(findChild(card, "invitationHeading").text, "Event");
            show({start: at(20, 9), cancelled: true});
            compare(findChild(card, "invitationHeading").text, "Cancelled");
        }
        function test_organiserOnlyWhenNotTheSender() {
            show({start: at(20, 9), organizer: {name: "Anna Richter", email: "Anna@example.test"}});
            verify(!findChild(card, "invitationOrganizer").visible);
            show({start: at(20, 9), organizer: {name: "Lea Hoffmann", email: "lea@example.test"}});
            verify(findChild(card, "invitationOrganizer").visible);
            compare(findChild(card, "invitationOrganizer").text, "Organised by Lea Hoffmann");
        }
        function test_placeAndRepeats() {
            show({start: at(20, 9), location: "Room 4", repeats: "weekly"});
            compare(findChild(card, "invitationPlace").text, "Room 4");
            compare(card.repeats, "Every week");
            show({start: at(20, 9)});
            verify(!findChild(card, "invitationPlace").visible);
            compare(card.repeats, "");
        }
    }
}
