import QtQuick
import QtTest
import "../../frontend" as Mail

// Restoring from Trash brings back what was deleted and nothing else, a discarded reply draft is back at once on
// Undo, and Undo after a conversation's notice has gone means something else. Each test puts the seeded mail back.
Item {
    id: fixture
    width: 1720
    height: 972

    readonly property var session: workspace.controller
    property var updates: ({})
    Mail.Workspace {
        id: workspace
        anchors.fill: parent
        mailboxClient: testMailbox
    }
    Connections {
        target: testMailbox
        function onMessageUpdated(id, ok) {
            fixture.updates = Object.assign({}, fixture.updates, {[id]: (fixture.updates[id] ?? []).concat([ok])});
        }
    }

    SignalSpy {
        id: undone
        target: testMailbox
        signalName: "conversationTrashUndone"
    }

    TestCase {
        name: "TrashRestore"
        when: windowShown

        readonly property var review: ["seed-00", "seed-01", "seed-02", "seed-12"]

        function control(name) {
            const item = findChild(workspace, name);
            verify(item !== null, "Missing " + name);
            return item;
        }
        function folders() {
            const result = {};
            for (const message of session.threadQuery.messages)
                if (review.includes(message.id))
                    result[message.id] = message.mailbox;
            return result;
        }
        function openReview() {
            session.act("folder", {folder: "Inbox"});
            tryVerify(() => session.rows.some(row => row.id === "seed-02"), 10000);
            session.act("select", {id: "seed-02"});
            tryVerify(() => Object.keys(folders()).length === review.length, 10000);
            return folders();
        }
        function move(ids, folder) {
            fixture.updates = {};
            for (const id of ids)
                testMailbox.updateMessage(id, {mailbox: folder});
            tryVerify(() => ids.every(id => fixture.updates[id]?.[0] === true), 10000);
        }
        // Restoring sends mail sent from here back to Inbox; the seeded folders are put back as they were.
        function putBack(before) {
            const now = openReview();
            const moved = review.filter(id => now[id] !== before[id]);
            for (const id of moved)
                move([id], before[id]);
            compare(JSON.stringify(openReview()), JSON.stringify(before));
        }
        function openTrash() {
            session.act("folder", {folder: "Trash"});
            tryVerify(() => session.rows.some(row => review.includes(row.id)), 10000);
            session.act("select", {id: session.rows.find(row => review.includes(row.id)).id});
            tryVerify(() => session.selected?.folder === "Trash" && !session.threadQuery.loading
                && (session.selected.history ?? []).length === review.length - 1, 10000);
        }

        function test_eachDeletedMailComesBackOnItsOwn() {
            if (testPhase !== "create")
                return;
            const before = openReview();
            move(["seed-00", "seed-12"], "Trash");
            openTrash();
            verify(!session.wholeThreadTrashed);
            compare(control("restoreTrash").text, "Restore deleted mail");
            const other = session.selected.id === "seed-12" ? "seed-00" : "seed-12";
            const restore = control("restore-" + other);
            verify(control("restore-" + session.selected.id) !== null);
            restore.activated();
            tryVerify(() => folders()[other] !== "Trash", 10000);
            compare(folders()[session.selected.id], "Trash");
            // The one left in Trash is restored from the top; the mail itself offers it no second time.
            tryVerify(() => findChild(workspace, "restore-" + session.selected.id)?.visible === false);

            move(review.filter(id => id !== session.selected.id), "Trash");
            openTrash();
            tryVerify(() => session.wholeThreadTrashed);
            compare(control("restoreTrash").text, "Restore thread");
            control("restoreTrash").activated();
            tryVerify(() => review.every(id => folders()[id] !== "Trash"), 10000);
            putBack(before);
        }

        function test_undoBringsTheDiscardedDraftBackAtOnce() {
            if (testPhase !== "create")
                return;
            openReview();
            session.reply("Reply", false);
            tryVerify(() => !!findChild(workspace, "draftBody"));
            findChild(workspace, "draftBody").input.forceActiveFocus();
            keyClick(Qt.Key_H);
            keyClick(Qt.Key_I);
            const draftId = session.draft.id;
            tryVerify(() => !!session.savedDraftIds[draftId] && !session.draftSaving, 15000);
            const remoteId = session.savedDraftIds[draftId];
            fixture.updates = {};
            session.act("discard");
            tryVerify(() => fixture.updates[remoteId]?.[0] === true, 10000);
            compare(session.ui.view, "read");

            session.act("undo");
            compare(session.ui.view, "draft", "The draft is back before the provider answers");
            compare(session.ui.draftId, draftId);
            tryVerify(() => fixture.updates[remoteId]?.[1] === true, 10000);
            tryVerify(() => !!findChild(workspace, "draftBody"));
            wait(300);
            compare(session.ui.view, "draft", "The refreshed drafts keep it open");

            fixture.updates = {};
            session.act("discard");
            tryVerify(() => fixture.updates[remoteId]?.[0] === true, 10000);
            testMailbox.deleteTrashedMessage(remoteId);
            tryVerify(() => fixture.updates[remoteId]?.[1] === true, 10000);
        }

        function test_conversationUndoEndsWithItsNotice() {
            if (testPhase !== "create")
                return;
            const before = openReview();
            session.act("trashConversation");
            tryVerify(() => session.conversationUndoToken !== "", 10000);
            const token = session.conversationUndoToken;
            session.act("notice", {text: "Something else happened."});
            compare(session.conversationUndoToken, "");
            undone.clear();
            testMailbox.undoConversationTrash(token);
            tryVerify(() => undone.count === 1, 10000);
            compare(undone.signalArguments[0][0], true);
            putBack(before);
        }
    }
}
