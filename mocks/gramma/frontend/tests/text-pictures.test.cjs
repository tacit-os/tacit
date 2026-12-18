const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const store = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../mail-store.js'), 'utf8'), store);
const body = 'Hello,\n\nForm:\n\nMileage: 1000 km\n> Old';
const row = store.mailboxRows([], [{id: 'p', account_id: 'a', mailbox: 'Inbox', from: {email: 'a@example.test'},
    date: '2026-11-22', body_text: body,
    attachments: [{id: 'form', filename: 'form.png', media_type: 'image/png', size: 8, text_offset: 13},
        {id: 'terms', filename: 'terms.pdf', media_type: 'application/pdf', size: 8}]}])[0];
assert.equal(row.files[0].textOffset, 13, 'The projection keeps the place of the picture');
assert.equal(row.files[0].inline, false, 'A picture with a place in the text is not marked as a CID picture');
const split = segments => JSON.parse(JSON.stringify(segments)).map(segment => segment.picture ? segment.picture.id : segment.text);
assert.deepEqual(split(store.textWithPictures('Hello,\n\nForm:\n\nMileage: 1000 km\n', body, row.files)),
    ['Hello,\n\nForm:', 'form', '\n\nMileage: 1000 km\n'], 'The picture stands where it was sent');
assert.deepEqual(split(store.textWithPictures('Hello,\n\n', body, row.files)), ['Hello,\n\n'],
    'A picture beyond the visible text stays an attachment');
assert.deepEqual(split(store.textWithPictures('Other text, longer than thirteen', body, row.files)),
    ['Other text, longer than thirteen'], 'A picture is only placed in the text it was sent with');
console.log('Text pictures: projection, place, hidden history and changed text passed');

const state = store.upsertMessages(store.emptyMailbox(), [row]);
state.ui.selected = row.id;
const forward = store.draft(store.reduce(state, 'reply', {mode: 'Forward', sourceId: row.id}));
const header = forward.body.indexOf('---------- Forwarded message');
const picture = forward.files.find(file => file.id === 'form');
assert.equal(forward.body.slice(header, header + picture.textOffset), forward.body.slice(header).split('Form:')[0] + 'Form:',
    'A forwarded picture keeps its place after the forward header');
assert.equal(forward.files.find(file => file.id === 'terms').textOffset, 0, 'Other files have no place');
assert.equal(row.files[0].textOffset, 13, 'Forwarding leaves the received picture unchanged');
const drafts = store.mailboxDrafts([], [{id: 'd', account_id: 'a', mailbox: 'Drafts', body_text: forward.body,
    attachments: [{id: 'form', filename: 'form.png', media_type: 'image/png', text_offset: picture.textOffset}]}], []);
assert.equal(drafts[0].files[0].textOffset, picture.textOffset, 'A saved forward keeps the place of its picture');
console.log('Forwarded pictures: place, other files, received copy and saved draft passed');
