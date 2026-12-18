// Local, deterministic frontend state. No sockets, provider calls or credentials.
function copy(value) { return JSON.parse(JSON.stringify(value)); }
function message(id, from, subject, body, account, day, time, unread) {
    return {id:id, from:from, address:from.toLowerCase().replace(/[^a-z]/g, ".")+"@example.com", subject:subject, body:body, account:account, day:day, time:time, unread:!!unread, starred:false, folder:"Inbox", files:[], replies:[], generated:false};
}
function emptyMailbox() {
    var s={records:{},mailboxIds:[],accounts:[],drafts:[],sequence:0,settings:{agentDrafts:true,agentScope:"All accounts",undoSeconds:10,signatures:{Personal:"Lorenz",Work:"Lorenz\nMoss Studio"},pictures:"Ask first",notifications:"From people only",reducedMotion:false},ui:{view:"read",selected:"",folder:"Inbox",account:"All accounts",rail:false,query:"",searching:false,filter:"All mail",searchFilter:"All mail",category:"",sort:"Newest first",draftId:"",notice:"",undo:null,notification:false,provider:"",providerEmail:"",imported:0,attachment:null},now:0};
    return s;
}
// Lists store membership only; every view resolves the same message record.
var lastMessageViews = null;
var noSearchIds = [];
function stableIds(previous, next) {
    return previous && previous.length === next.length && next.every((id, index) => id === previous[index])
        ? previous : next;
}
function messageViews(state) {
    const searchIds = state.search?.ids ?? noSearchIds;
    const previous = lastMessageViews;
    if (previous?.records === state.records && previous.mailbox.ids === state.mailboxIds
            && previous.search.ids === searchIds) return previous;
    function project(ids, cached) {
        if (cached?.ids === ids && ids.every((id, index) => state.records[id] === cached.rows[index])) return cached;
        return {ids, rows: ids.map(id => state.records[id]).filter(Boolean)};
    }
    const views = {records: state.records,
        mailbox: project(state.mailboxIds, previous?.mailbox), search: project(searchIds, previous?.search)};
    lastMessageViews = views;
    return views;
}
function mailboxMessages(state) { return messageViews(state).mailbox.rows; }
function searchMessages(state) { return messageViews(state).search.rows; }
function find(state, id) { return Object.prototype.hasOwnProperty.call(state.records, id) ? state.records[id] : null; }
function upsertMessages(state, rows) {
    const records = Object.assign(Object.create(null), state.records);
    for (const row of rows) records[row.id] = row;
    return Object.assign({}, state, {records});
}
function patchMessage(state, id, changes) {
    const row = find(state, id);
    return row ? upsertMessages(state, [Object.assign({}, row, changes)]) : state;
}
function pruneMessages(state) {
    const keep = new Set(state.mailboxIds.concat(state.search?.ids ?? []));
    if (state.search?.selectedId) keep.add(state.search.selectedId);
    const ids = Object.keys(state.records);
    if (ids.every(id => keep.has(id))) return state;
    const records = Object.create(null);
    for (const id of ids) if (keep.has(id)) records[id] = state.records[id];
    return Object.assign({}, state, {records});
}
function replaceSearchRows(state, rows, query, complete = true) {
    return pruneMessages(Object.assign({}, upsertMessages(state, rows), {
        search: {query, ids: stableIds(state.search?.ids, Array.from(new Set(rows.map(row => row.id)))),
            selectedId: current(state)?.id ?? "", complete}
    }));
}
function backendViewKey(folder, account, filter, sort, category = "") {
    const key = [folder, account === "All accounts" ? "" : account, filter, sort].join("\u001f");
    return category ? key + "\u001f" + category : key;
}
function backendViewIds(views, selectedId) {
    const ids = new Set();
    for (const view of Object.values(views)) for (const id of view.ids) ids.add(id);
    if (selectedId) ids.add(selectedId);
    return Array.from(ids);
}
function replaceBackendView(state, rows, key) {
    const metadata = Object.create(null);
    const records = rows.map(row => {
        metadata[row.id] = {count: row.folderMessageCount, starred: row.folderOtherStarred};
        const record = Object.assign({}, row);
        delete record.folderMessageCount; delete record.folderStarred; delete record.folderOtherStarred;
        return record;
    });
    const updated = upsertMessages(state, records);
    const backendViews = Object.assign({}, state.backendViews, {[key]: {
        ids: rows.map(row => row.id), metadata
    }});
    return pruneMessages(Object.assign({}, updated, {
        mailboxIds: stableIds(state.mailboxIds, backendViewIds(backendViews, current(state)?.id)), backendViews
    }));
}
function removeMessages(state, ids, permanent = false) {
    const removed = new Set(ids);
    const search = state.search ? Object.assign({}, state.search, {
        ids: state.search.ids.filter(id => !removed.has(id)),
        selectedId: removed.has(state.search.selectedId) ? "" : state.search.selectedId
    }) : undefined;
    let ui = state.ui;
    if (permanent && ui.undo?.records) {
        const records = Object.assign(Object.create(null), ui.undo.records);
        for (const id of ids) delete records[id];
        const undo = removed.has(ui.undo.selected) ? null : Object.assign({}, ui.undo, {
            records, mailboxIds: ui.undo.mailboxIds.filter(id => !removed.has(id))
        });
        ui = Object.assign({}, ui, {undo});
    }
    return pruneMessages(Object.assign({}, state, {ui, mailboxIds: state.mailboxIds.filter(id => !removed.has(id)), search}));
}
function current(s){return find(s,s.ui.selected);}
function draft(s){return s.drafts.find(function(d){return d.id===s.ui.draftId;})||null;}
function agentDraft(s,id){return s.drafts.find(function(d){return d.conversation===id&&d.agent;})||null;}
function canReplyAll(thread, accounts) {
    if (!thread)
        return false;
    function addressKey(value) {
        var address = value.match(/<([^<>]+)>/);
        return (address ? address[1] : value).trim().toLowerCase();
    }
    var own = new Set(accounts.map(function(account) { return addressKey(account.email); }));
    var others = new Set();
    [thread].concat(thread.history || [], thread.replies || []).forEach(function(entry) {
        var sender = entry.outgoing ? "" : entry.address;
        [sender, entry.to, entry.cc].forEach(function(field) {
            emails(field).forEach(function(value) {
                var address = addressKey(value);
                if (address.includes("@") && !own.has(address))
                    others.add(address);
            });
        });
    });
    return others.size >= 2;
}
function replySource(s, thread, sourceId) {
    if (!thread || !sourceId || sourceId === thread.id)
        return thread;
    var received = (thread.history || []).find(function(entry) { return entry.id === sourceId; });
    if (received)
        return received;
    var sent = (thread.replies || []).find(function(entry) { return entry.id === sourceId; });
    if (!sent)
        return thread;
    var recipients = sent.to.split(",").map(function(address) { return address.trim(); }).filter(Boolean);
    var account = s.accounts.find(function(item) { return (item.id || item.name) === accountKey(thread); });
    return Object.assign({}, sent, {from:"You", address:account ? account.email : "", replyAddress:recipients[0] || "", cc:recipients.slice(1).concat(sent.cc || []).join(", ")});
}
function threadDay(date, now) {
    const calendarDay = value => Date.UTC(value.getFullYear(), value.getMonth(), value.getDate());
    const daysAgo = (calendarDay(now) - calendarDay(date)) / 86400000;
    const weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
    const months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
    const weekday = weekdays[date.getDay()];
    if (daysAgo === 0)
        return "Today";
    if (daysAgo === 1)
        return "Yesterday";
    if (daysAgo > 1 && daysAgo < 7)
        return weekday;
    const year = date.getFullYear() === now.getFullYear() ? "" : " " + date.getFullYear();
    return weekday + " " + date.getDate() + " " + months[date.getMonth()] + year;
}
function accountKey(row) {
    return row.backendAccount || row.account;
}
function accountLabel(accounts, fallback) {
    return accounts.find(account => account.id === fallback)?.name
        || ({work: "Work", personal: "Personal"})[fallback] || fallback;
}
function mailboxRows(accounts, messages, pendingSends = {}) {
    return messages.filter(entry => entry.mailbox !== "Drafts"
        && (entry.mailbox !== "Outbox" || pendingSends[entry.id]))
        .map(entry => {
            const date = new Date(entry.date);
            const row = message(entry.id, entry.from.name || entry.from.email, entry.subject,
                entry.body_text || "", accountLabel(accounts, entry.account_id),
                date.toLocaleDateString(), date.toLocaleTimeString().slice(0, 5), entry.unread);
            row.folderMessageCount = entry.folder_message_count;
            row.folderStarred = entry.folder_starred;
            row.folderOtherStarred = entry.folder_other_starred;
            row.address = entry.from.email;
            row.timestamp = date.getTime();
            row.backendAccount = entry.account_id;
            row.backendConversation = entry.conversation_id;
            row.to = (entry.to || []).map(address => address.email).join(", ");
            row.cc = (entry.cc || []).map(address => address.email).join(", ");
            row.folder = entry.mailbox;
            if (entry.mailbox === "Outbox")
                row.status = pendingSends[entry.id];
            else if (entry.mailbox === "Sent" && entry.reply_source_id)
                row.status = "sent";
            // The inbox category the provider sorted it into, and whether it is a copy of sent mail the provider
            // filed in the inbox.
            row.category = entry.category || "";
            row.sentCopy = !!entry.sent_copy;
            // Mail to oneself is sent and arrives: it stays in the inbox as well.
            row.toSelf = !!entry.to_self;
            row.trashOrigin = entry.trash_origin || "Inbox";
            row.starred = !!entry.flagged;
            row.important = !!entry.important
                || String(entry.importance || "").trim().toLowerCase() === "high";
            // How the list that sent it can be left, and whether it was left here already.
            row.unsubscribe = entry.unsubscribe ? {list: entry.unsubscribe.list,
                page: !entry.unsubscribe.one_click && !entry.unsubscribe.mail ? entry.unsubscribe.url : ""} : null;
            row.unsubscribed = !!entry.unsubscribed;
            // The event the mail carries; a whole day starts at its local midnight.
            const invitation = entry.invitation;
            const instant = (value, allDay) => !value ? 0 : allDay
                ? new Date(Number(value.slice(0, 4)), Number(value.slice(5, 7)) - 1, Number(value.slice(8, 10))).getTime()
                : new Date(value).getTime();
            row.invitation = invitation?.start ? {method: invitation.method || "", summary: invitation.summary || "",
                start: instant(invitation.start, invitation.all_day), end: instant(invitation.end, invitation.all_day),
                allDay: !!invitation.all_day, location: invitation.location || "", organizer: invitation.organizer || null,
                repeats: invitation.repeats || "", cancelled: !!invitation.cancelled} : null;
            row.remoteImages = entry.remote_images || [];
            row.remoteImagesAllowed = !!entry.remote_images_allowed;
            row.bodyHtml = entry.body_html || "";
            row.bodyParts = entry.body_parts || null;
            row.hasHtml = !!entry.has_html || !!entry.body_html;
            row.files = (entry.attachments || []).map(file => ({
                id: file.id, messageId: entry.id, backendId: file.id, name: file.filename, bytes: file.size,
                kind: file.media_type.startsWith("image/") ? "image" : "document",
                inline: file.inline || row.bodyHtml.includes('cid:' + file.id),
                width: file.width, height: file.height, inlineSource: file.inlineSource, textOffset: file.text_offset || 0
            }));
            return row;
        });
}
function mailboxDrafts(accounts, messages, sourceRows) {
    return messages.filter(entry => entry.mailbox === "Drafts").map(entry => {
        const source = sourceRows.find(row => row.backendConversation === entry.conversation_id
            && accountKey(row) === entry.account_id);
        const addresses = values => (values || []).map(address => address.email).join(", ");
        return {
            id: entry.id, backendId: entry.id, backendAccount: entry.account_id, backendConversation: entry.conversation_id, conversation: source?.id || "", sourceId: entry.reply_source_id || "",
            mode: source ? "Reply" : "New message", account: accountLabel(accounts, entry.account_id),
            to: addresses(entry.to), cc: addresses(entry.cc), bcc: addresses(entry.bcc),
            showCc: !!entry.cc?.length, showBcc: !!entry.bcc?.length, subject: entry.subject,
            body: entry.body_text || "", bodyHtml: entry.body_html || "",
            files: (entry.attachments || []).map(file => ({id: file.id, messageId: entry.id, backendId: file.id, name: file.filename, inline: file.inline, inlineSource: file.inlineSource, textOffset: file.text_offset || 0}))
        };
    });
}
function makeDraft(s,conversation,mode,agent,sourceId){
    var thread=find(s,conversation),m=replySource(s,thread,sourceId),account=thread?thread.account:(s.ui.account==="All accounts"?"Personal":s.ui.account);
    const connected = s.accounts.filter(isConnectedAccount);
    const sender = connected.find(item => (item.id || item.name) === (thread ? accountKey(thread) : s.ui.account))
        || (!thread && s.ui.account === "All accounts" ? connected.find(item => item.id === "personal") || connected[0] : null);
    if (sender) account = sender.name;
    // Each account its own signature, by its id (the preview's accounts by their names); it stands under the room
    // left for the person's words, above a forwarded message.
    var signature=signatureFor(s,sender ? (sender.id || sender.name) : account);
    var own=signature?"\n\n"+signature:"";
    return {id:"draft-"+(++s.sequence),conversation:conversation,sourceId:sourceId||"",mode:mode,account:account,backendAccount:sender?.id || thread?.backendAccount,to:m&&mode!=="Forward"?(m.replyAddress ?? m.address):"",cc:m&&mode==="Reply all"?(m.cc||""):"",bcc:"",showCc:mode==="Reply all",showBcc:false,subject:m?(mode==="Forward"?"Fwd: ":"Re: ")+thread.subject:"",body:agent&&m?(m.id==="mara"?"Hi Mara,\n\nThanks, this reads well. Two notes on the header: the sender and the date could share one line, and the attachment should sit right under the text it belongs to.\n\nI will send the rest by Wednesday, a day before your Thursday deadline.\n\n"+signature:"Hi "+m.from.split(" ")[0]+",\n\nThank you for your message. I will get back to you shortly.\n\n"+signature):mode==="Forward"&&m?own+"\n\n"+forwardHeader(m,thread)+m.body:own,files:mode==="Forward"&&m?forwardedFiles(m,thread):[],agent:!!agent,edited:false};
}
function emails(value){return String(value||"").split(/[,;]/).map(function(v){return v.trim();}).filter(Boolean);}
function validRecipients(value){var all=emails(value);return all.length>0&&all.every(function(v){return /^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(v);});}
function canSend(d){return !!d&&validRecipients(d.to)&&(!d.cc||validRecipients(d.cc))&&(!d.bcc||validRecipients(d.bcc))&&(d.body.trim()!==""||d.files.length>0);}
function matchesFolder(row, folder, account, filter) {
    if (account && account !== "All accounts" && accountKey(row) !== account) return false;
    if (folder === "Starred") { if (!row.starred || row.folder === "Trash") return false; }
    else if (folder === "Sent") { if (row.folder !== "Sent" && !row.sentCopy) return false; }
    else if (row.folder !== folder || folder === "Inbox" && row.sentCopy && !row.toSelf) return false;
    return !(filter === "Unread" && !row.unread) && !(filter === "Starred" && !row.starred)
        && !(filter === "With attachments" && !row.files.length);
}
function draftRows(state) {
    const query = state.ui.query.toLowerCase().trim();
    return state.drafts.filter(draft => state.ui.searching
        ? [draft.from, draft.address, draft.to, draft.cc, draft.bcc, draft.subject, draft.body,
            ...draft.files.map(file => file.name)].join(" ").toLowerCase().includes(query)
        : state.ui.account === "All accounts" || accountKey(draft) === state.ui.account)
        .map(draft => ({id: draft.id, draft: true, from: draft.agent ? "Your agent" : "You",
            subject: draft.subject, body: draft.body, account: draft.account,
            day: "Drafts", time: "Not sent", unread: false, files: draft.files}));
}
function matchesCategory(row, category) {
    return !category || row.category === category;
}
function results(state) {
    if (state.ui.searching)
        return (state.search?.query === state.ui.query && (state.search?.filter || "All mail") === (state.ui.searchFilter || "All mail")
            ? searchMessages(state) : []).concat(draftRows(state).filter(row => !state.ui.searchFilter || state.ui.searchFilter === "All mail"
                || state.ui.searchFilter === "With attachments" && row.files.length > 0));
    if (state.ui.folder === "Drafts") return draftRows(state);
    const {folder, account, filter, sort} = state.ui;
    const view = state.backendViews?.[backendViewKey(folder, account, filter, sort, state.ui.category || "")];
    if (!view) {
        const selected = current(state);
        return selected && matchesFolder(selected, folder, account, filter) && matchesCategory(selected, state.ui.category) ? [selected] : [];
    }
    return view.ids.map(id => find(state, id)).filter(row => row && matchesFolder(row, folder, account, filter) && matchesCategory(row, state.ui.category))
        .map(row => Object.assign({}, row, {
            folderMessageCount: view.metadata[row.id].count,
            starred: row.starred || view.metadata[row.id].starred
        }));
}
function folderCount(state, folder, account, unreadOnly = true, category = "") {
    if (folder === "Drafts") return state.drafts.filter(draft => !account || account === "All accounts" || accountKey(draft) === account).length;
    return mailboxMessages(state).filter(row => matchesFolder(row, folder, account, unreadOnly ? "Unread" : "All mail")
        && matchesCategory(row, category)).length;
}
function remember(s){s.ui.undo={records:copy(s.records),mailboxIds:s.mailboxIds.slice(),backendViews:s.backendViews?copy(s.backendViews):undefined,drafts:copy(s.drafts),accounts:copy(s.accounts),selected:s.ui.selected};}
function showReplyDraft(state) {
    const row = current(state);
    if (!row || state.ui.view !== "read")
        return;
    const saved = state.drafts.find(draft => !draft.agent && (
        draft.conversation === row.id || (draft.backendConversation
            && draft.backendConversation === row.backendConversation && accountKey(draft) === accountKey(row))));
    if (saved && row.folder !== "Trash") {
        saved.conversation = row.id;
        state.ui.draftId = saved.id;
        state.ui.view = "draft";
    }
}
function signatureFor(state, key) {
    return (state.settings.signatures || {})[key] || "";
}
// Whether an account's mail is the agent's to read: all accounts, or the one chosen (by its id; the preview's
// accounts by their names). "Work only" is how the choice was kept before.
function inAgentScope(settings, key) {
    const scope = String(settings.agentScope || "All accounts").replace(/ only$/, "");
    return scope === "All accounts" || scope === key;
}
function editDraft(state, changes) {
    const active = draft(state);
    if (!active)
        return state;
    const updated = Object.assign({}, active);
    // Another sender: its signature takes the place of the one before, while the text is plain.
    const before = signatureFor(state, active.backendAccount || active.account);
    const key = changes.backendAccount || changes.account;
    if (key && key !== (active.backendAccount || active.account) && changes.body === undefined && !active.bodyHtml) {
        const after = signatureFor(state, key);
        const at = before ? active.body.lastIndexOf(before) : -1;
        if (at >= 0)
            updated.body = active.body.slice(0, at) + after + active.body.slice(at + before.length);
        else if (after && !active.body.trim())
            updated.body = "\n\n" + after;
    }
    if (changes.body !== undefined && changes.bodyHtml === undefined)
        updated.bodyHtml = "";
    for (const key of Object.keys(changes)) {
        if (key !== "now")
            updated[key] = changes[key];
    }
    updated.edited = changes.edited === undefined ? true : changes.edited;
    return Object.assign({}, state, {
        drafts: state.drafts.map(item => item === active ? updated : item)
    });
}
function reduce(previous,action,p,queryRows = results){
    p=p||{};
    if (action === "draft") return editDraft(previous, p);
    if (["rail", "filter", "searchFilter", "sort", "category", "preview", "closePreview", "settings", "back", "setup", "provider", "providerEmail", "notice", "clearNotice"].includes(action)) {
        const s = Object.assign({}, previous, {ui: Object.assign({}, previous.ui),
            now: p.now === undefined ? previous.now : p.now});
        const u = s.ui;
        switch (action) {
        case "rail":u.rail=!u.rail;break;
        case "filter":u.filter=p.value;break;
        case "searchFilter":u.searchFilter=p.value;break;
        case "sort":u.sort=p.value;break;
        case "category":u.category=p.value;break;
        case "preview":u.attachment=p.file;break;
        case "closePreview":u.attachment=null;break;
        case "settings":u.view="settings";u.rail=false;break;
        case "back":u.view="read";u.provider="";u.attachment=null;break;
        case "setup":u.view="setup";u.provider="";u.rail=false;break;
        case "provider":u.provider=p.name;break;
        case "providerEmail":u.providerEmail=p.text;break;
        case "notice":u.notice=p.text;break;
        case "clearNotice":u.notice="";u.undo=null;break;
        }
        return s;
    }
    if (action === "unread" || action === "star") {
        let next = Object.assign({}, previous, {ui: Object.assign({}, previous.ui),
            now: p.now === undefined ? previous.now : p.now});
        const row = current(previous);
        if (row) {
            const value = action === "star" ? !row.starred : p.value === undefined ? !row.unread : !!p.value;
            next = patchMessage(next, row.id, action === "star" ? {starred: value} : {unread: value});
            next.ui.notice = action === "star" ? value ? "Starred" : "Star removed"
                : value ? "Marked unread" : "Marked read";
        }
        return next;
    }
    // Navigation only copies the changed UI branch; message objects keep identity.
    if (["search", "closeSearch", "select"].includes(action) || (action === "escape" && previous.ui.searching && previous.ui.view === "read" && !previous.ui.attachment)) {
        const next = Object.assign({}, previous, {ui: Object.assign({}, previous.ui)});
        const ui = next.ui;
        if (action === "search") {
            ui.query = p.text; ui.searching = true; ui.view = "read";
        } else if (action === "closeSearch" || action === "escape") {
            ui.searching = false; ui.query = "";
            // Back in the inbox, the tab of the mail that was chosen (one without a tab opens the first).
            if (current(previous)?.category && !matchesCategory(current(previous), ui.category))
                ui.category = current(previous).category;
            else if (current(previous) && !matchesCategory(current(previous), ui.category)) ui.category = "";
            const selected = current(previous);
            if (selected) {
                const staysInFolder = selected.folder === ui.folder || (ui.folder === "Starred" && selected.starred)
                    || (ui.folder === "Sent" && selected.sentCopy);
                if (!staysInFolder) ui.folder = selected.sentCopy ? "Sent" : selected.folder || ui.folder;
                if ((ui.account !== "All accounts" && accountKey(selected) !== ui.account)
                    || (!selected.category && ui.account === "All accounts" && ui.folder === "Inbox"
                        && inboxCategories(next).length))
                    ui.account = accountKey(selected);
                if ((ui.filter === "Unread" && !selected.unread) || (ui.filter === "Starred" && !selected.starred)
                    || (ui.filter === "With attachments" && !selected.files.length)) ui.filter = "All mail";
                if (!next.mailboxIds.includes(selected.id)) next.mailboxIds = next.mailboxIds.concat([selected.id]);
            }
        } else {
            const chosen = next.drafts.find(row => row.id === p.id);
            if (chosen) { ui.draftId = chosen.id; ui.selected = chosen.conversation; ui.view = chosen.conversation ? "draft" : "compose"; }
            else {
                ui.selected = p.id; ui.view = "read";
                const selected = find(previous, p.id);
                if (selected?.unread) {
                    next.records = Object.assign(Object.create(null), previous.records, {
                        [p.id]: Object.assign({}, selected, {unread: false})
                    });
                }
                const source = find(next, p.id);
                if (next.search && ui.searching) next.search = Object.assign({}, next.search, {selectedId: source?.id ?? ""});
                const saved = source && next.drafts.find(draft => !draft.agent && (draft.conversation === source.id
                    || (draft.backendConversation && draft.backendConversation === source.backendConversation && accountKey(draft) === accountKey(source))));
                if (saved) next.drafts = next.drafts.map(draft => draft === saved ? Object.assign({}, draft) : draft);
                showReplyDraft(next);
            }
        }
        return next;
    }

    var s=copy(previous),u=s.ui,m=current(s),d=draft(s);s.now=p.now===undefined?s.now:p.now;
    switch(action){
    case "folder":u.category="";u.folder=p.folder;u.account=p.account||"All accounts";u.searching=false;u.query="";u.view="read";u.selected="";var next=queryRows(s)[0];if(next){if(next.draft){u.draftId=next.id;u.view=next.id&&next.id.indexOf("draft-")===0?"compose":"read";var dd=s.drafts.find(function(x){return x.id===next.id;});u.selected=dd.conversation;u.view=dd.conversation?"draft":"compose";}else{u.selected=next.id;find(s,next.id).unread=false;}}break;
    case "new":var fresh=makeDraft(s,"","New message",false);s.drafts.push(fresh);u.draftId=fresh.id;u.view="compose";break;
    case "reply":
        if(!m)break;if(p.agent&&!inAgentScope(s.settings,m.backendAccount||m.account)){u.notice="This account is outside your agent’s allowed mail. Change it in Settings.";break;}var mode=p.mode||"Reply";var existing=p.agent?agentDraft(s,m.id):s.drafts.find(x=>!x.agent&&x.conversation===m.id);var reply=existing||makeDraft(s,m.id,mode,!!p.agent,p.sourceId);if(!existing)s.drafts.push(reply);u.draftId=reply.id;u.view="draft";break;
    case "mode":if(d){var thread=find(s,d.conversation);var source=replySource(s,thread,d.sourceId);d.mode=p.value;if(source){d.to=p.value==="Forward"?"":(source.replyAddress ?? source.address);d.cc=p.value==="Reply all"?(source.cc||""):"";d.showCc=p.value==="Reply all";d.subject=(p.value==="Forward"?"Fwd: ":"Re: ")+thread.subject;}}break;
    case "keepDraft":u.view="read";u.notice="Draft kept. Nothing was sent.";break;
    case "discard":if(d){remember(s);s.drafts=s.drafts.filter(function(x){return x.id!==d.id;});u.draftId="";u.view="read";u.notice="Draft moved to Trash";}break;
    case "attach":if(d&&p.url&&p.name){d.files.push({id:"local-"+(++s.sequence),name:p.name,kind:"document",inline:!!p.inline,url:p.url});}break;
    case "detach":if(d)d.files=d.files.filter(function(f){return f.id!==p.id;});break;
    case "move":if(m){remember(s);m.folder=p.folder;u.notice="Moved to "+p.folder;var rows=queryRows(s);if(!rows.some(function(x){return x.id===m.id;}))u.selected=rows.length?rows[0].id:"";}break;
    case "undo":if(u.undo){s.records=Object.assign(Object.create(null),s.records,u.undo.records);s.mailboxIds=u.undo.mailboxIds;s.drafts=u.undo.drafts;s.accounts=u.undo.accounts;u.selected=u.undo.selected;if(u.undo.backendViews){s.backendViews=Object.assign({},s.backendViews,u.undo.backendViews);s.mailboxIds=backendViewIds(s.backendViews,u.selected);}u.undo=null;u.view="read";u.notice="Undone";s=pruneMessages(s);}break;
    case "setting":s.settings[p.key]=p.value;break;
    case "escape":if(u.attachment)u.attachment=null;else if(u.view==="draft"||u.view==="compose")u.view="read";else if(u.view!=="read")u.view="read";else if(u.rail)u.rail=false;else u.selected="";break;
    }
    return s;
}

function highlight(text, query, ink, background) {
    function escape(value) {
        return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    var q=String(query||"").trim().replace(/[.*+?^${}()|[\]\\]/g,"\\$&");
    const parts = q ? String(text).split(new RegExp("(" + q + ")", "gi")) : [String(text)];
    return parts.map((part, index) => {
        const escaped = escape(part);
        if (index % 2 === 0)
            return escaped;
        if (background)
            return '<span style="color:' + ink + ';background-color:' + background + ';">' + escaped + '</span>';
        return ink ? '<font color="' + ink + '">' + escaped + '</font>' : '<b>' + escaped + '</b>';
    }).join("").replace(/\n/g, "<br>");
}

// Keep any author doctype and place reader defaults before the author's styles.
function withReaderStyles(html, style) {
    const preamble = /^(?:\s|<!--[\s\S]*?-->)*(?:<!doctype\b[^>]*>(?:\s|<!--[\s\S]*?-->)*)?/i.exec(html)[0];
    const content = html.slice(preamble.length);
    const root = /^(<html\b(?:[^>"']|"[^"]*"|'[^']*')*>(?:\s|<!--[\s\S]*?-->)*)/i.exec(content);
    const rootTag = root?.[0] ?? "";
    const inner = content.slice(rootTag.length);
    const head = /^<head\b(?:[^>"']|"[^"]*"|'[^']*')*>/i.exec(inner);
    if (head) {
        const rest = inner.slice(head[0].length);
        return preamble + rootTag + head[0] + style + rest;
    }

    const readerHead = "<head>" + style + "</head>";
    if (root || /^<body\b/i.test(inner))
        return preamble + rootTag + readerHead + inner;
    return preamble + "<html>" + readerHead + "<body>" + inner + "</body></html>";
}

// grammad already identified these spans. Preserve their order and HTML context;
// this only adds visibility wrappers, never performs quotation detection.
function quotedBodyHTML(parts, fallback) {
    if (!parts?.length) return fallback;
    return parts.map(part => part.kind === "quotedHistory"
        ? '<div data-tacit-quoted-history="" hidden>' + part.content + '</div>'
        : part.content).join("");
}
function quotedBodyText(parts, fallback, expanded) {
    if (!parts?.length) return fallback;
    return parts.filter(part => expanded || part.kind !== "quotedHistory")
        .map(part => part.content).join("");
}

// Splits plain text at the places its pictures were sent, while the text before each place is the mail's own.
function forwardHeader(message, thread) {
    return "---------- Forwarded message ----------\nFrom: " + message.from + " <" + message.address + ">\nSubject: "
        + thread.subject + "\n\n";
}

// A forwarded picture keeps its place in the text, counted from the forward header so text written above it does not move it.
function forwardedFiles(message, thread) {
    const header = forwardHeader(message, thread).length;
    return copy(message.files || []).map(file => file.textOffset > 0
        ? Object.assign(file, {textOffset: header + file.textOffset}) : file);
}

function textWithPictures(text, body, files) {
    const pictures = (files || []).filter(file => file.kind === "image" && file.textOffset > 0
        && file.textOffset <= text.length && body.slice(0, file.textOffset) === text.slice(0, file.textOffset))
        .sort((a, b) => a.textOffset - b.textOffset);
    const segments = [];
    let start = 0;
    for (const picture of pictures) {
        segments.push({text: text.slice(start, picture.textOffset)}, {picture});
        start = picture.textOffset;
    }
    segments.push({text: text.slice(start)});
    return segments;
}

function visibleBodyParagraphs(text) {
    return text.trim() ? text.replace(/^(?:[ \t]*\r?\n)+|(?:\r?\n[ \t]*)+$/g, "").split(/\r?\n\r?\n/) : [];
}

// An account is connected while it is not signed out or being removed.
function isConnectedAccount(account) {
    return !account.state;
}


// The inbox categories, in the order of their tabs, for an account whose mail arrives sorted before it says so.
var inboxCategoryIds = ["personal", "promotions", "social", "updates"];

// The inbox categories shared by the accounts in view: their tabs, or none when the accounts differ.
function inboxCategories(state) {
    const accounts = state.accounts.filter(account => isConnectedAccount(account)
        && (state.ui.account === "All accounts" || account.id === state.ui.account));
    const categories = accounts[0]?.categories ?? [];
    return categories.length && accounts.every(account => JSON.stringify(account.categories ?? []) === JSON.stringify(categories))
        ? categories : [];
}

// The fields that name people, in the order the header details list them.
var addressHeaderNames = ["From", "Reply-To", "Sender", "To", "Cc", "Bcc"];

// Splits an address field ('Mara Klein <mara@example.com>, "Doe, Jane" <jane@example.com>') into people. A comma
// inside quotes or angle brackets belongs to the name or the address.
function headerAddresses(value) {
    const parts = [];
    let current = "", quoted = false, angle = 0;
    for (const ch of String(value || "")) {
        if (ch === '"') quoted = !quoted;
        else if (!quoted && ch === "<") angle++;
        else if (!quoted && ch === ">") angle = Math.max(0, angle - 1);
        if (ch === "," && !quoted && angle === 0) {
            parts.push(current);
            current = "";
        } else {
            current += ch;
        }
    }
    parts.push(current);
    return parts.map(part => part.trim()).filter(Boolean).map(part => {
        const match = part.match(/^(.*?)\s*<([^<>]*)>\s*$/);
        if (!match)
            return {name: "", email: part};
        return {name: match[1].trim().replace(/^"(.*)"$/, "$1").replace(/\\(.)/g, "$1"), email: match[2].trim()};
    });
}

// The header details: who the mail names, then when and what, then every other field as it was sent.
function headerDetails(fields) {
    const all = Array.from(fields || []).map(field => ({name: String(field.name), value: String(field.value)}));
    const named = name => all.filter(field => field.name.toLowerCase() === name.toLowerCase());
    const people = addressHeaderNames.map(name => ({name: name,
        people: named(name).reduce((found, field) => found.concat(headerAddresses(field.value)), [])}))
        .filter(group => group.people.length);
    const facts = ["Date", "Subject"].map(name => named(name)[0]).filter(Boolean);
    const shown = addressHeaderNames.concat(["Date", "Subject"]).map(name => name.toLowerCase());
    return {people: people, facts: facts, rest: all.filter(field => !shown.includes(field.name.toLowerCase()))};
}

// The main fields of a mail that has no header of its own to show (the preview's mail).
function entryHeaderFields(entry) {
    const fields = [{name: "From", value: entry.address ? (entry.from ? entry.from + " <" + entry.address + ">" : entry.address) : entry.from}];
    if (entry.to) fields.push({name: "To", value: entry.to});
    if (entry.cc) fields.push({name: "Cc", value: entry.cc});
    if (entry.subject) fields.push({name: "Subject", value: entry.subject});
    return fields.filter(field => field.value);
}

function fill(text, ...values) {
    return values.reduce((said, value, i) => said.split("%" + (i + 1)).join(value), text);
}

function clock(when) {
    return String(when.getHours()).padStart(2, "0") + ":" + String(when.getMinutes()).padStart(2, "0");
}

// How many days `when` lies after today: 0 today, 1 tomorrow.
function daysAway(when, now) {
    const day = date => new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
    return Math.round((day(when) - day(now)) / 86400000);
}

// A time that has passed, as a row's facts say it: "09:42", "yesterday at 18:10", "Mon at 08:00", "12 Jan at 08:00".
// `words` are the translated ones from mail-labels.js (`timeWords`).
function pastTime(when, now, words) {
    const days = daysAway(when, now);
    // Today needs no day: "Synced 09:40".
    if (days === 0) return clock(when);
    if (days === -1) return fill(words.tr("yesterday at %1"), clock(when));
    return fill(words.tr("%1 at %2"), days > -7 && days < 0 ? words.weekday(when) : words.date(when), clock(when));
}
