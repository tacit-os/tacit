const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const store = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../mail-store.js'), 'utf8'), store);
const mail = (id, extra) => Object.assign({id, account_id: 'a', mailbox: 'Inbox', conversation_id: id,
    from: {email: 'me@gmail.com'}, date: '2026-12-03', attachments: [], sent_copy: true}, extra);
const [self, reply] = store.mailboxRows([], [mail('self', {to_self: true}), mail('reply')]);
assert.equal(store.matchesFolder(self, 'Inbox', 'All accounts', 'All mail'), true, 'Mail to oneself arrives in the inbox');
assert.equal(store.matchesFolder(self, 'Sent', 'All accounts', 'All mail'), true, 'and is sent');
assert.equal(store.matchesFolder(reply, 'Inbox', 'All accounts', 'All mail'), false, 'A sent copy in an inbox thread stays out');
assert.equal(store.matchesFolder(reply, 'Sent', 'All accounts', 'All mail'), true);
console.log('Mail to oneself: inbox and sent passed');
