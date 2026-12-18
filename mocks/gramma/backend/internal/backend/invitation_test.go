package backend

import (
	"strings"
	"testing"
)

func ical(lines ...string) []byte {
	return []byte(strings.Join(lines, "\r\n") + "\r\n")
}

func TestReadInvitationRequest(t *testing.T) {
	got := readInvitation(ical(
		"BEGIN:VCALENDAR", "METHOD:REQUEST",
		"BEGIN:VTIMEZONE", "TZID:Europe/Berlin", "BEGIN:STANDARD", "DTSTART:19701025T030000", "END:STANDARD", "END:VTIMEZONE",
		"BEGIN:VEVENT",
		"DTSTART;TZID=Europe/Berlin:20261211T140000",
		"DTEND;TZID=Europe/Berlin:20261211T150000",
		"SUMMARY:Design review\\, round two",
		"LOCATION:Room 4\\; second floor",
		`ORGANIZER;CN="Anna Richter":mailto:anna@example.test`,
		"RRULE:FREQ=WEEKLY;BYDAY=FR",
		"END:VEVENT", "END:VCALENDAR"))
	if got == nil {
		t.Fatal("no invitation")
	}
	want := Invitation{Method: "request", Summary: "Design review, round two", Start: "2026-12-11T13:00:00Z",
		End: "2026-12-11T14:00:00Z", Location: "Room 4; second floor", Repeats: "weekly"}
	if got.Method != want.Method || got.Summary != want.Summary || got.Start != want.Start || got.End != want.End ||
		got.Location != want.Location || got.Repeats != want.Repeats || got.AllDay || got.Cancelled {
		t.Fatalf("got %+v", *got)
	}
	if got.Organizer == nil || got.Organizer.Name != "Anna Richter" || got.Organizer.Email != "anna@example.test" {
		t.Fatalf("organiser %+v", got.Organizer)
	}
}

func TestReadInvitationAllDayFoldedAndCancelled(t *testing.T) {
	got := readInvitation(ical(
		"BEGIN:VCALENDAR", "METHOD:CANCEL", "BEGIN:VEVENT",
		"DTSTART;VALUE=DATE:20261224", "DTEND;VALUE=DATE:20261227",
		"SUMMARY:Office closed over the",
		"  holidays",
		"END:VEVENT", "END:VCALENDAR"))
	if got == nil || !got.AllDay || got.Start != "2026-12-24" || got.End != "2026-12-26" || !got.Cancelled ||
		got.Summary != "Office closed over the holidays" {
		t.Fatalf("got %+v", got)
	}
}

func TestReadInvitationZones(t *testing.T) {
	for _, c := range []struct{ start, want string }{
		{"DTSTART:20260601T090000Z", "2026-06-01T09:00:00Z"},
		{"DTSTART;TZID=W. Europe Standard Time:20260601T090000", "2026-06-01T07:00:00Z"},
		{`DTSTART;TZID="Pacific Standard Time":20260105T090000`, "2026-01-05T17:00:00Z"},
	} {
		got := readInvitation(ical("BEGIN:VCALENDAR", "BEGIN:VEVENT", c.start, "END:VEVENT", "END:VCALENDAR"))
		if got == nil || got.Start != c.want || got.End != "" {
			t.Fatalf("%s: got %+v", c.start, got)
		}
	}
}

func TestReadInvitationWithoutEventOrStart(t *testing.T) {
	if got := readInvitation(ical("BEGIN:VCALENDAR", "BEGIN:VTODO", "DTSTART:20260601T090000Z", "END:VTODO", "END:VCALENDAR")); got != nil {
		t.Fatalf("a to-do is no event: %+v", got)
	}
	if got := readInvitation(ical("BEGIN:VCALENDAR", "BEGIN:VEVENT", "SUMMARY:No time", "END:VEVENT", "END:VCALENDAR")); got != nil {
		t.Fatalf("an event without a start: %+v", got)
	}
}

func TestReadMIMEKeepsTheInvitationAndOnlyTheNamedFile(t *testing.T) {
	event := "BEGIN:VCALENDAR\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nDTSTART:20261211T130000Z\r\nSUMMARY:Planning\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
	raw := "From: Anna <anna@example.test>\r\nTo: you@example.test\r\nSubject: Invitation: Planning\r\n" +
		"MIME-Version: 1.0\r\nContent-Type: multipart/mixed; boundary=outer\r\n\r\n" +
		"--outer\r\nContent-Type: multipart/alternative; boundary=inner\r\n\r\n" +
		"--inner\r\nContent-Type: text/plain\r\n\r\nYou have been invited.\r\n" +
		"--inner\r\nContent-Type: text/calendar; method=REQUEST; charset=UTF-8\r\n\r\n" + event +
		"--inner--\r\n" +
		"--outer\r\nContent-Type: application/ics; name=invite.ics\r\nContent-Disposition: attachment; filename=invite.ics\r\n\r\n" + event +
		"--outer--\r\n"
	m, err := ReadMIME(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	if m.Invitation == nil || m.Invitation.Summary != "Planning" || m.Invitation.Start != "2026-12-11T13:00:00Z" {
		t.Fatalf("invitation %+v", m.Invitation)
	}
	if len(m.Attachments) != 1 || m.Attachments[0].Filename != "invite.ics" {
		t.Fatalf("attachments %+v", m.Attachments)
	}
	if strings.TrimSpace(m.BodyText) != "You have been invited." {
		t.Fatalf("body %q", m.BodyText)
	}
}
