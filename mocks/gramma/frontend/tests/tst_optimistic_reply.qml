import QtQuick
import QtTest
import ".." as Mail
import "../mail-store.js" as Store

Item {
    id: fixture
    width: 1150
    height: 850
    Mail.HtmlCache { id: cache }

    Component {
        id: readerComponent
        Mail.Reader { anchors.fill: parent }
    }

    TestCase {
        name: "OptimisticReply"
        when: windowShown

        Component {
            id: sessionComponent
            Mail.WorkspaceSession {}
        }
        Component {
            id: clientComponent
            QtObject {
                property bool enabled: false
                property string restoredJob: ""
                signal draftSaved(string localId, string remoteId)
                signal outboxChanged(var job)
                signal sendRejected(string draftId)
                signal threadPrefetched(int ticket, var messages, bool ok)
                signal threadPrefetchImagesLoaded(int ticket, var messages)
                signal threadLoaded(int revision, var messages, bool ok)
                signal draftsLoaded(int revision, var messages, bool ok)
                signal mailboxFirstPage(int revision, var messages)
                signal mailboxLoaded(int revision, var messages, bool ok)
                signal failed()
                signal imagePolicyLoaded(string id, int revision, var result, bool ok)
                function loadAccounts() {}
                function loadThread(account, conversation, revision) {}
                function loadDrafts(account, revision) {}
                function loadMailboxCounts(revision) {}
                function imagePolicy(id, policy, revision) {}
                function saveDraft(localId, remoteId, draft) {}
                function sendDraft(id, undoSeconds) {}
                function undoSend(id) { restoredJob = id; }
            }
        }

        function test_replyImmediatelyLeavesEditorAndReturnsOnFailure() {
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            const message = Object.assign(Store.message("original", "Sender", "Subject",
                "Hello", "Work", "Today", "12:00", false), {
                backendAccount: "work", backendConversation: "thread"
            });
            const data = Store.upsertMessages(Store.emptyMailbox(), [message]);
            data.ui.selected = message.id;
            session.data = data;
            session.reply("Reply", false, message.id);
            const id = session.draft.id;
            session.act("send", {body: "Retain this reply.", to: "sender@example.test"});

            compare(session.ui.view, "read");
            compare(session.optimisticReplies[id].draft.body, "Retain this reply.");
            verify(session.hasPending);
            client.draftSaved(id, "saved-reply");
            client.outboxChanged({id: "job", message_id: "saved-reply", state: "failed"});
            compare(client.restoredJob, "job");
            client.outboxChanged({id: "job", message_id: "saved-reply", state: "cancelled"});

            compare(session.ui.view, "draft");
            compare(session.draft.id, id);
            compare(session.draft.body, "Retain this reply.");
            compare(session.ui.notice, "Message delivery failed. Draft restored.");
            compare(Object.keys(session.optimisticReplies).length, 0);
        }

        function test_undoBringsTheReplyBackAsItWasWritten() {
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            const message = Object.assign(Store.message("original", "Sender", "Subject",
                "Hello", "Work", "Today", "12:00", false), {
                backendAccount: "work", backendConversation: "thread"
            });
            const data = Store.upsertMessages(Store.emptyMailbox(), [message]);
            data.ui.selected = message.id;
            session.data = data;
            session.reply("Reply", false, message.id);
            const id = session.draft.id;
            const html = "<p>Keep <strong>this</strong>.</p>";
            session.act("send", {body: "Keep this.", bodyHtml: html, to: "sender@example.test"});
            client.draftSaved(id, "saved-reply");
            client.outboxChanged({id: "job", message_id: "saved-reply", state: "queued", undo_until: Date.now() + 10000});
            compare(session.ui.view, "read");
            verify(session.undoAvailable);
            session.act("undo");
            compare(client.restoredJob, "job");
            client.outboxChanged({id: "job", message_id: "saved-reply", state: "cancelled"});

            compare(session.ui.view, "draft");
            compare(session.draft.id, id);
            compare(session.draft.body, "Keep this.");
            compare(session.draft.bodyHtml, html);
            compare(session.ui.notice, "Sending cancelled. Draft restored.");
            verify(!session.undoAvailable);
        }

        function test_confirmedReplyRemainsUntilItsThreadLoads_data() {
            return [{tag: "job confirmed", job: true}, {tag: "missed status update", job: false}];
        }
        function test_confirmedReplyRemainsUntilItsThreadLoads(row) {
            cache.invalidate();
            const session = createTemporaryObject(sessionComponent, this);
            const client = createTemporaryObject(clientComponent, this);
            session.mailboxClient = client;
            const original = {id: "original", account_id: "work", conversation_id: "thread",
                mailbox: "Inbox", from: {email: "sender@example.test"}, date: "2026-01-01T12:00:00Z"};
            const message = Store.mailboxRows([], [original])[0];
            const data = Store.upsertMessages(Store.emptyMailbox(), [message]);
            data.ui.selected = message.id;
            session.data = data;
            client.threadLoaded(session.threadQuery.revision, [original], true);
            session.htmlCache = cache;
            const reader = createTemporaryObject(readerComponent, fixture, {controller: session});
            session.reply("Reply", false, message.id);
            const id = session.draft.id;
            session.act("send", {body: "Keep this reply in the thread.", bodyHtml: "<p>Keep this reply in the thread.</p>",
                to: "sender@example.test"});
            session.messageExpansion = {[id]: true};
            const surface = findChild(reader, "htmlSurface-" + id);
            verify(surface);
            tryVerify(() => surface.item?.ready);
            const document = findChild(surface, "liteHtmlDocument");
            verify(document);
            waitForRendering(surface);
            const layoutRevision = document.layoutRevision;
            client.draftSaved(id, "saved-reply");
            const sentAt = "2026-01-01T12:01:00Z";
            if (row.job) {
                client.outboxChanged({id: "job", message_id: "saved-reply", state: "sent", sent_at: sentAt});
                compare(session.optimisticReplies[id].sentAt, Date.parse(sentAt));
            }
            compare(findChild(reader, "htmlSurface-" + id), surface);
            compare(findChild(reader, "deliveryStatus-" + id).text.includes("Sending"), !row.job);
            client.threadLoaded(session.threadQuery.revision, [original], true);
            verify(session.optimisticReplies[id]);
            client.threadLoaded(session.threadQuery.revision, [original, {
                id: "saved-reply", account_id: "work", conversation_id: "thread",
                mailbox: "Sent", reply_source_id: "original", from: {email: "me@example.test"},
                body_text: "Keep this reply in the thread.", date: sentAt
            }], true);
            tryVerify(() => !session.optimisticReplies[id]);
            compare(session.confirmedReplyPresentations["saved-reply"].sentAt, Date.parse(sentAt));
            compare(session.confirmedReplyPresentations["saved-reply"].id, id);
            compare(session.messageExpansion[id], true);
            compare(findChild(reader, "htmlSurface-saved-reply"), surface);
            compare(findChild(surface, "liteHtmlDocument"), document);
            compare(document.layoutRevision, layoutRevision);
            compare(session.selected.history.find(row => row.id === "saved-reply").body,
                "Keep this reply in the thread.");
            // The reader's messages bind to the session, so the reader goes first.
            reader.destroy();
            wait(0);
        }
    }
}
