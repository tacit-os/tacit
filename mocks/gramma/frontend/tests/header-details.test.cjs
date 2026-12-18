const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const store = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../mail-store.js'), 'utf8'), store);
const plain = value => JSON.parse(JSON.stringify(value));

assert.deepEqual(plain(store.headerAddresses('Mara Klein <mara@example.com>, "Doe, Jane" <jane@example.com>, desk@example.org')), [
    {name: 'Mara Klein', email: 'mara@example.com'},
    {name: 'Doe, Jane', email: 'jane@example.com'},
    {name: '', email: 'desk@example.org'},
], 'A comma in quotes belongs to the name');
assert.deepEqual(plain(store.headerAddresses('<odd,one@example.com>')), [{name: '', email: 'odd,one@example.com'}],
    'A comma in angle brackets belongs to the address');
assert.deepEqual(plain(store.headerAddresses('')), []);

const details = store.headerDetails([
    {name: 'Received', value: 'from relay.example.org'},
    {name: 'To', value: 'Lorenz <lorenz@example.com>'},
    {name: 'From', value: 'Mara Klein <mara@example.com>'},
    {name: 'Subject', value: 'Palettes'},
    {name: 'Reply-To', value: 'studio@example.com'},
    {name: 'Date', value: 'Tue, 01 Dec 2026 09:00:00 +0000'},
]);
assert.deepEqual(plain(details.people).map(group => group.name), ['From', 'Reply-To', 'To'],
    'People come in a fixed order, whatever order the header had');
assert.deepEqual(plain(details.facts).map(field => field.name), ['Date', 'Subject']);
assert.deepEqual(plain(details.rest).map(field => field.name), ['Received'],
    'The other fields follow in the order they were sent, each fact once');

assert.deepEqual(plain(store.entryHeaderFields({from: 'Mara Klein', address: 'mara@example.com', to: 'lorenz@example.com', subject: 'Hi'})), [
    {name: 'From', value: 'Mara Klein <mara@example.com>'},
    {name: 'To', value: 'lorenz@example.com'},
    {name: 'Subject', value: 'Hi'},
]);
console.log('Header details passed');
