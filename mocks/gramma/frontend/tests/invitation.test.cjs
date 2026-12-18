const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const store = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../mail-store.js'), 'utf8'), store);
const rows = invitation => store.mailboxRows([], [{id: 'i', account_id: 'a', mailbox: 'Inbox', from: {email: 'a@example.test'},
    date: '2026-12-05T09:00:00Z', body_text: 'Hello', invitation}])[0];

// A timed event keeps its instants
const timed = rows({method: 'request', summary: 'Planning', start: '2026-12-11T13:00:00Z', end: '2026-12-11T14:00:00Z',
    location: 'Room 4', organizer: {name: 'Anna', email: 'anna@example.test'}, repeats: 'weekly'}).invitation;
assert.equal(timed.start, Date.parse('2026-12-11T13:00:00Z'));
assert.equal(timed.end, Date.parse('2026-12-11T14:00:00Z'));
assert.equal(timed.allDay, false);
assert.equal(timed.summary, 'Planning');
assert.equal(timed.organizer.email, 'anna@example.test');
assert.equal(timed.repeats, 'weekly');

// A whole day is its local midnight, not UTC's
const day = rows({start: '2026-12-24', end: '2026-12-26', all_day: true, cancelled: true}).invitation;
assert.equal(day.start, new Date(2026, 11, 24).getTime());
assert.equal(day.end, new Date(2026, 11, 26).getTime());
assert.equal(day.allDay, true);
assert.equal(day.cancelled, true);

// No event, or one without a start, is none
assert.equal(rows(undefined).invitation, null);
assert.equal(rows({summary: 'No time'}).invitation, null);
console.log('Invitation passed');
