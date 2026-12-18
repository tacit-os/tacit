package backend

import (
	"bufio"
	"bytes"
	"strings"
	"time"
)

// Invitation is the event a mail carries in a text/calendar part (iCalendar, RFC 5545): what, when, where and who
// asks. The UI shows it above the text; taking it into a calendar belongs to a calendar service.
type Invitation struct {
	// Method is the iCalendar METHOD in lower case: "request" asks, "cancel" calls it off, "publish" only tells.
	Method  string `json:"method,omitempty"`
	Summary string `json:"summary,omitempty"`
	// Start and End are instants in RFC 3339 (UTC); for a day without a time (AllDay) they are dates, YYYY-MM-DD,
	// and End is the last day the event covers.
	Start     string   `json:"start"`
	End       string   `json:"end,omitempty"`
	AllDay    bool     `json:"all_day,omitempty"`
	Location  string   `json:"location,omitempty"`
	Organizer *Address `json:"organizer,omitempty"`
	// Repeats is the rule's frequency in lower case ("daily", "weekly", "monthly", "yearly"), empty for one event.
	Repeats   string `json:"repeats,omitempty"`
	Cancelled bool   `json:"cancelled,omitempty"`
}

// windowsZones names the Windows time zones Outlook and Exchange write as TZID, by their IANA zone.
var windowsZones = map[string]string{
	"W. Europe Standard Time": "Europe/Berlin", "Central Europe Standard Time": "Europe/Budapest",
	"Central European Standard Time": "Europe/Warsaw", "Romance Standard Time": "Europe/Paris",
	"GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Atlantic/Reykjavik",
	"E. Europe Standard Time": "Europe/Chisinau", "FLE Standard Time": "Europe/Kiev", "GTB Standard Time": "Europe/Bucharest",
	"Russian Standard Time": "Europe/Moscow", "Turkey Standard Time": "Europe/Istanbul",
	"Eastern Standard Time": "America/New_York", "Central Standard Time": "America/Chicago",
	"Mountain Standard Time": "America/Denver", "Pacific Standard Time": "America/Los_Angeles",
	"India Standard Time": "Asia/Kolkata", "SE Asia Standard Time": "Asia/Bangkok", "China Standard Time": "Asia/Shanghai",
	"Tokyo Standard Time": "Asia/Tokyo", "AUS Eastern Standard Time": "Australia/Sydney", "UTC": "UTC",
}

type icalLine struct {
	name   string
	params map[string]string
	value  string
}

// icalLines unfolds an iCalendar text (a line starting with a space or tab continues the one before) and splits each
// content line into its name, parameters and value.
func icalLines(data []byte) []icalLine {
	var unfolded []string
	scanner := bufio.NewScanner(bytes.NewReader(data))
	scanner.Buffer(make([]byte, 64<<10), 1<<20)
	for scanner.Scan() {
		line := strings.TrimRight(scanner.Text(), "\r")
		if (strings.HasPrefix(line, " ") || strings.HasPrefix(line, "\t")) && len(unfolded) > 0 {
			unfolded[len(unfolded)-1] += line[1:]
			continue
		}
		unfolded = append(unfolded, line)
	}
	var lines []icalLine
	for _, raw := range unfolded {
		head, value, ok := splitUnquoted(raw, ':')
		if !ok {
			continue
		}
		parts := splitAllUnquoted(head, ';')
		line := icalLine{name: strings.ToUpper(parts[0]), params: map[string]string{}, value: value}
		for _, param := range parts[1:] {
			if key, v, ok := strings.Cut(param, "="); ok {
				line.params[strings.ToUpper(key)] = strings.Trim(v, `"`)
			}
		}
		lines = append(lines, line)
	}
	return lines
}

// splitUnquoted cuts s at the first sep outside double quotes (a parameter value may hold a colon, as a URL does).
func splitUnquoted(s string, sep byte) (string, string, bool) {
	quoted := false
	for i := 0; i < len(s); i++ {
		switch {
		case s[i] == '"':
			quoted = !quoted
		case s[i] == sep && !quoted:
			return s[:i], s[i+1:], true
		}
	}
	return s, "", false
}

func splitAllUnquoted(s string, sep byte) []string {
	var parts []string
	for {
		head, rest, ok := splitUnquoted(s, sep)
		parts = append(parts, head)
		if !ok {
			return parts
		}
		s = rest
	}
}

// icalText undoes iCalendar's escapes in a text value.
func icalText(value string) string {
	return strings.TrimSpace(strings.NewReplacer(`\n`, "\n", `\N`, "\n", `\,`, ",", `\;`, ";", `\\`, `\`).Replace(value))
}

// icalTime reads a DATE or DATE-TIME value: in UTC (a trailing Z), in its TZID's zone, or, with neither, in local time.
func icalTime(line icalLine) (time.Time, bool, bool) {
	value := strings.TrimSpace(line.value)
	if line.params["VALUE"] == "DATE" || len(value) == 8 {
		day, err := time.ParseInLocation("20060102", value, time.UTC)
		return day, true, err == nil
	}
	if strings.HasSuffix(value, "Z") {
		at, err := time.Parse("20060102T150405Z", value)
		return at, false, err == nil
	}
	zone := time.Local
	if tzid := line.params["TZID"]; tzid != "" {
		if iana, ok := windowsZones[tzid]; ok {
			tzid = iana
		}
		if loaded, err := time.LoadLocation(strings.TrimPrefix(tzid, "/")); err == nil {
			zone = loaded
		}
	}
	at, err := time.ParseInLocation("20060102T150405", value, zone)
	return at, false, err == nil
}

// readInvitation reads the first event of an iCalendar text; nil when it has none with a start.
func readInvitation(data []byte) *Invitation {
	var invitation Invitation
	inEvent, seen, done := false, false, false
	var start, end time.Time
	var hasEnd bool
	for _, line := range icalLines(data) {
		switch {
		case line.name == "METHOD" && !inEvent:
			invitation.Method = strings.ToLower(strings.TrimSpace(line.value))
		case line.name == "BEGIN" && strings.EqualFold(line.value, "VEVENT") && !done:
			inEvent = true
		case line.name == "END" && strings.EqualFold(line.value, "VEVENT") && inEvent:
			inEvent, done = false, true
		case !inEvent:
		case line.name == "SUMMARY":
			invitation.Summary = icalText(line.value)
		case line.name == "LOCATION":
			invitation.Location = icalText(line.value)
		case line.name == "STATUS":
			invitation.Cancelled = invitation.Cancelled || strings.EqualFold(strings.TrimSpace(line.value), "CANCELLED")
		case line.name == "ORGANIZER":
			email := strings.TrimSpace(line.value)
			if strings.HasPrefix(strings.ToLower(email), "mailto:") {
				email = email[len("mailto:"):]
			}
			invitation.Organizer = &Address{Name: strings.TrimSpace(line.params["CN"]), Email: email}
		case line.name == "RRULE":
			for _, part := range strings.Split(line.value, ";") {
				if key, v, ok := strings.Cut(part, "="); ok && strings.EqualFold(key, "FREQ") {
					invitation.Repeats = strings.ToLower(v)
				}
			}
		case line.name == "DTSTART":
			if at, allDay, ok := icalTime(line); ok {
				start, invitation.AllDay, seen = at, allDay, true
			}
		case line.name == "DTEND":
			if at, _, ok := icalTime(line); ok {
				end, hasEnd = at, true
			}
		}
	}
	if !seen {
		return nil
	}
	invitation.Cancelled = invitation.Cancelled || invitation.Method == "cancel"
	if invitation.AllDay {
		invitation.Start = start.Format(time.DateOnly)
		// DTEND of a day is the day after the last one
		if hasEnd && end.After(start) {
			invitation.End = end.AddDate(0, 0, -1).Format(time.DateOnly)
		}
		return &invitation
	}
	invitation.Start = start.UTC().Format(time.RFC3339)
	if hasEnd && end.After(start) {
		invitation.End = end.UTC().Format(time.RFC3339)
	}
	return &invitation
}
