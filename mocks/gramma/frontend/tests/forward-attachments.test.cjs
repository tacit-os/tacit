const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const store = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../mail-store.js'), 'utf8'), store);

test('a forward carries a persistable reference to the received attachment', () => {
    const state = store.emptyMailbox();
    const [message] = store.mailboxRows([], [{
        id: 'received', account_id: 'work', mailbox: 'Inbox',
        from: {email: 'sender@example.test'}, subject: 'Review',
        date: '2026-01-01T12:00:00Z', body_text: 'Please review.',
        attachments: [{id: 'cached-pdf', filename: 'review.pdf', media_type: 'application/pdf'}]
    }]);
    const inbox = store.upsertMessages(state, [message]);
    inbox.ui.selected = message.id;
    const forward = store.draft(store.reduce(inbox, 'reply', {mode: 'Forward', sourceId: message.id}));
    assert.equal(forward.files.length, 1);
    assert.equal(forward.files[0].backendId, 'cached-pdf');
    assert.equal(forward.files[0].inline, false);
    const reply = store.draft(store.reduce(inbox, 'reply', {mode: 'Reply', sourceId: message.id}));
    assert.equal(reply.files.length, 0);
});
