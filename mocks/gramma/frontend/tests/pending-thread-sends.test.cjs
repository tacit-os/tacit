const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const store = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../mail-store.js'), 'utf8'), store);

test('a tracked outgoing reply is visible in its thread while awaiting delivery', () => {
    const reply = {
        id: 'reply', account_id: 'work', conversation_id: 'thread', mailbox: 'Outbox',
        from: {email: 'me@example.test'}, subject: 'Re: Review',
        date: '2026-01-01T12:00:00Z', body_text: 'Done.'
    };
    assert.equal(store.mailboxRows([], [reply]).length, 0);
    for (const status of ['queued', 'sending']) {
        const [row] = store.mailboxRows([], [reply], {reply: status});
        assert.equal(row.id, 'reply');
        assert.equal(row.status, status);
        assert.equal(row.body, 'Done.');
    }
    assert.equal(store.mailboxRows([], [{...reply, mailbox: 'Sent'}]).length, 1);
});
