const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const context=vm.createContext({});vm.runInContext(fs.readFileSync(require('node:path').join(__dirname,'../mail-store.js'),'utf8'),context);
const fixtures = vm.createContext({Store: context});
vm.runInContext(fs.readFileSync(require('node:path').join(__dirname, 'fixtures/mailbox-responses.js'), 'utf8').replace(/^\.import[^\n]*\n/gm, ''), fixtures);
context.Responses=fixtures;context.Store={...context};vm.runInContext(fs.readFileSync(require("node:path").join(__dirname,"fixtures/mailbox.js"),"utf8").replace(/^\.import[^\n]*\n/gm,""),context);
const {initial,reduce,results,draft,canSend,current}=context;
const {folderCount}=context;
let s=initial('read');assert.equal(results(s).length,11);assert.equal(folderCount(s,'Inbox'),4);
assert.equal(current(initial('roastmarket')).bodyHtmlFixture,'roastmarket');
s=reduce(s,'select',{id:'studio'});assert.equal(current(s).unread,false);assert.equal(folderCount(s,'Inbox'),3);
s=reduce(s,'search',{text:'palettes'});assert(results(s).some(row=>row.folder==='Inbox'));assert(results(s).some(row=>row.folder && row.folder!=='Inbox'));s=reduce(s,'closeSearch');
s=reduce(s,'folder',{folder:'Inbox'});s=reduce(s,'select',{id:'mara'});s=reduce(s,'move',{folder:'Archive'});assert(!results(s).some(x=>x.id==='mara'));s=reduce(s,'undo');assert(results(s).some(x=>x.id==='mara'));
s=reduce(s,'reply',{mode:'Reply all',agent:true});assert(draft(s).agent);s=reduce(s,'draft',{body:'Edited by me'});assert.equal(draft(s).body,'Edited by me');s=reduce(s,'keepDraft');s=reduce(s,'reply',{agent:true});assert.equal(draft(s).body,'Edited by me');
s=reduce(s,'new');assert(!canSend(draft(s)));s=reduce(s,'draft',{to:'invalid',body:'Hi'});assert(!canSend(draft(s)));s=reduce(s,'draft',{to:'anna.richter@example.net',subject:'Hello'});assert(canSend(draft(s)));s=reduce(s,'attach',{name:'Notes.md'});assert.equal(draft(s).files.length,1);s=reduce(s,'keepDraft');s=reduce(s,'folder',{folder:'Drafts'});assert(results(s).some(x=>x.subject==='Hello'));
s=reduce(s,'setting',{key:'agentScope',value:'All accounts'});s=reduce(s,'notify');assert.equal(s.mailboxIds[0],'anna-notification');s=reduce(s,'openNotification',{reply:true});assert.equal(current(s).id,'anna-notification');assert.equal(draft(s).to,'anna.richter@example.com');
s=reduce(s,'setup');s=reduce(s,'provider',{name:'Microsoft'});s=reduce(s,'providerEmail',{text:'new@example.com'});s=reduce(s,'connect');assert.equal(s.ui.view,'importing');for(let i=0;i<7;i++)s=reduce(s,'tick');assert.equal(s.ui.view,'read');assert(s.accounts.some(a=>a.email==='new@example.com'));

let scope=initial('read');scope=reduce(scope,'select',{id:'anna'});scope=reduce(scope,'reply',{agent:true});assert.equal(scope.ui.view,'read');assert(scope.ui.notice.includes('allowed'));
let settings=initial('read');settings=reduce(settings,'setting',{key:'notifications',value:'Off'});settings=reduce(settings,'notify');assert.equal(settings.ui.notification,false);

console.log('Frontend state: all workflow checks passed');

{
    const accountId = "imap-third@example.org";
    const mailbox = context.emptyMailbox();
    mailbox.accounts = [{id: accountId, name: "Shared name"}, {id: "other", name: "Shared name"}];
    const wire = {account_id: accountId, from: {email: "sender@example.org"}, subject: "Incoming",
        conversation_id: "thread", date: "2026-11-14T10:00:00Z"};
    const loaded = fixtures.fromMailbox(mailbox, [
        {...wire, id: "incoming", mailbox: "Inbox", unread: true},
        {...wire, id: "other-incoming", account_id: "other", mailbox: "Inbox", unread: true},
        {...wire, id: "saved", mailbox: "Drafts"}
    ]);
    assert.equal(context.mailboxMessages(loaded)[0].account, "Shared name");
    assert.equal(folderCount(loaded, "Inbox", accountId), 1);
    assert.equal(loaded.drafts[0].conversation, "incoming");
    assert.equal(loaded.drafts[0].backendAccount, accountId);
    assert.equal(context.makeDraft(loaded, "incoming", "Reply", false).backendAccount, accountId);
    loaded.ui.account = accountId;
    assert.equal(context.makeDraft(loaded, "", "New message", false).backendAccount, accountId);
    // Each account its own signature, by its id.
    loaded.settings.signatures = {[accountId]: "From the shared account", other: "From the other"};
    assert(context.makeDraft(loaded, "incoming", "Reply", true).body.endsWith("From the shared account"));
    // In the person's own mail too, under the room for their words; another sender brings its own.
    assert.equal(context.makeDraft(loaded, "", "New message", false).body, "\n\nFrom the shared account");
    let own = reduce(loaded, "new");
    own = reduce(own, "draft", {account: "Shared name", backendAccount: "other", edited: false});
    assert.equal(draft(own).body, "\n\nFrom the other");
    own = reduce(own, "draft", {body: "Hello\n\nFrom the other"});
    own = reduce(own, "draft", {account: "Shared name", backendAccount: accountId});
    assert.equal(draft(own).body, "Hello\n\nFrom the shared account");
    // The agent reads all accounts, or the one chosen; a choice kept the old way still counts.
    assert(context.inAgentScope({agentScope: "All accounts"}, accountId));
    assert(context.inAgentScope({agentScope: accountId}, accountId));
    assert(!context.inAgentScope({agentScope: "other"}, accountId));
    assert(context.inAgentScope({agentScope: "Work only"}, "Work"));
}

{
 const state=context.emptyMailbox();
 const entry=(id,date,flags={})=>Object.assign({id,account_id:'work',conversation_id:'star-thread',mailbox:'Inbox',from:{email:'sender@example.test'},subject:'Thread',body_text:'Text',date},flags);
 const old=entry('old-star','2026-11-18T10:00:00Z',{flagged:true});
 const latest=entry('latest','2026-11-19T10:00:00Z');
 let loaded=fixtures.fromMailbox(state,[Object.assign({},latest,{folder_message_count:2,folder_other_starred:true})]);
 let rows=context.Store.results(loaded);
 assert.equal(rows.length,1);assert.equal(rows[0].id,'latest');assert.equal(rows[0].starred,true);
 loaded=fixtures.fromMailbox(state,[Object.assign({},latest,{folder_message_count:2,folder_other_starred:false})]);
 assert.equal(context.Store.results(loaded)[0].starred,false);
 loaded=fixtures.fromMailbox(state,[entry('gmail-label','2026-11-19T10:00:00Z',{flagged:true})]);
 assert.equal(context.Store.results(loaded)[0].starred,true);
}
