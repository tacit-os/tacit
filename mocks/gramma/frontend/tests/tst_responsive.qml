import QtQuick
import QtTest
import Gramma.Mailbox
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    id:fixture
    width:1720;height:972
    MailLanguage {id:language}
    Mail.WorkspaceSession {id:state; reduceAction: Fixture.reduce; queryRows: Fixture.results}
    Mail.Workspace {id:workspace;anchors.fill:parent;controller:state}
    Component {
        id: clientComponent
        QtObject {
            property var calls: []
            property var sent: []
            signal mailboxInvalidated()
            signal threadLoaded(int revision, var messages, bool ok)
            signal mailboxLoaded(int revision, var messages, bool ok)
            signal draftSaved(string localId, string remoteId)
            signal outboxChanged(var job)
            signal sendRejected(string draftId)
            signal failed()
            function loadAccounts() {}
            function loadThread(account, conversation, revision) {}
            function loadDrafts(account, revision) {}
            function loadMailboxCounts(revision) {}
            function imagePolicy(id, policy, revision) {}
            function saveDraft(localId, remoteId, draft) {}
            function sendDraft(id, undoSeconds) { sent = sent.concat([{id}]); }
        }
    }

    TestCase {
        name:"MailResponsive"
        when:windowShown
        function init(){fixture.width=1720;fixture.height=972;state.messageExpansion={};state.threadScrollPositions=new Map();state.data=Fixture.initial("read");K.Kit.reducedMotion=true;workspace.compactReading=true;wait(40);}
        function item(name){var result=findChild(workspace,name);verify(result!==null,"Missing "+name);return result;}
        function inside(control){var at=control.mapToItem(workspace,0,0);verify(at.x>=-1&&at.y>=-1,control.objectName+" starts outside the window at "+at);verify(at.x+control.width<=workspace.width+1&&at.y+control.height<=workspace.height+1,control.objectName+" ends outside the window");}
        function test_sizes_data(){return [
            {tag:"minimum",w:400,h:600},
            {tag:"narrow",w:560,h:500},
            {tag:"short",w:820,h:400},
            {tag:"medium",w:1024,h:768},
            {tag:"wide",w:1720,h:972}
        ];}
        function test_sizes(data){
            fixture.width=data.w;fixture.height=data.h;wait(60);
            const scroll = item("readingScroll");
            scroll.contentY = 0;
            inside(item("readerPane"));inside(item("messageSubject"));inside(item("readingScroll"));
            verify(item("readingScroll").height>0,"Reading area must retain visible space");
            var size=item("messageSubject").font.pixelSize;
            compare(size,K.Kit.tokens.size.headline,"Window resizing must not scale typography");
            state.reply("Reply all",false);wait(80);
            const to = item("draftTo");
            scroll.contentY = Math.max(0, Math.min(to.mapToItem(scroll.contentItem, 0, 0).y,
                scroll.contentHeight - scroll.height));
            inside(item("draftTo"));
            verify(item("draftBody").width>0,"Body editor must have usable width");
            var editor=item("mailEditor"), body=item("draftBody");
            var footer=item("editorFooter");
            if (footer.mapToItem(scroll,0,footer.height).y>scroll.height)
                scroll.contentY=Math.max(0,scroll.contentHeight-scroll.height);
            inside(item("editorFooter"));inside(item("sendDraft"));
            verify(body.width<=editor.width+1,"The body must not exceed its reading column");
            verify(body.input.width<=body.width+1,"Text wrapping must use the actual body width");
        }
        function test_compactNavigation(){
            fixture.width=560;fixture.height=600;wait(50);
            verify(!item("inboxPane").visible);verify(item("readerPane").visible);
            var back=item("backToInbox");mouseClick(back,back.width/2,back.height/2);wait(50);
            verify(item("inboxPane").visible);verify(!item("readerPane").visible);
            inside(item("mailSearch"));inside(item("newMessage"));
            verify(!item("searchFilter").visible);
            var list=item("messageList"),row=list.view.itemAtIndex(1);verify(row!==null);
            const selectedId = row.messageId;
            mouseClick(row,row.width/2,row.height/2);wait(50);
            compare(state.ui.selected,selectedId);verify(item("readerPane").visible);verify(!item("inboxPane").visible);
            fixture.width=1720;wait(50);verify(item("inboxPane").visible);verify(item("readerPane").visible);
        }
        function test_composeStartsAtRecipients(){
            fixture.width=560;fixture.height=600;state.act("new");wait(80);
            compare(item("readingScroll").contentY,0);
            inside(item("draftFrom"));inside(item("draftTo"));inside(item("draftSubject"));
        }
        function test_aLongSenderStaysInsideThePanel_data(){return [
            {tag:"named by its address",name:"a.very.long.address.for.testing@mail.example",email:"a.very.long.address.for.testing@mail.example"},
            {tag:"long name and address",name:"A very long account name for testing the From line",email:"a.very.long.address.for.testing@mail.example"}
        ];}
        function test_aLongSenderStaysInsideThePanel(row){
            const data=Fixture.initial("read");
            data.accounts=data.accounts.map(account=>Object.assign({},account,{name:row.name,email:row.email}));
            data.accounts=[data.accounts[0]];
            state.data=data;wait(40);
            fixture.width=1024;fixture.height=768;wait(60);
            state.act("new");wait(80);
            const from=item("draftFrom"), editor=item("mailEditor");
            if(row.name===row.email)compare(from.text,row.email,"an account named by its address says it once");
            verify(from.mapToItem(editor,from.width,0).x<=editor.width-editor.panelPadding+1,"The sender ends inside the panel");
            const to=item("draftTo");
            verify(to.mapToItem(editor,to.width,0).x<=editor.width-editor.panelPadding+1,"The fields keep the panel's width");
        }
        // German words are long enough to put the send actions on a line of their own.
        function test_sendActionsKeepRightOnTheirOwnLine(){
            const data=Fixture.initial("read");
            data.settings=Object.assign({},data.settings,{agentDrafts:true});
            state.data=data;language.select("de");wait(40);
            // With a mail client, Draft with agent joins the footer.
            state.mailboxClient=createTemporaryObject(clientComponent,this);wait(40);
            let ownLine=false;
            for(const width of [560,720,820,1024,1280,1720]){
                fixture.width=width;fixture.height=900;wait(60);
                state.act("new");wait(80);
                const footer=item("editorFooter"), send=item("sendDraft");
                ownLine=ownLine||item("editorFooterActions").columns===1;
                const right=send.mapToItem(footer,send.width,0).x;
                verify(Math.abs(right-footer.width)<=1,"Send ends at the footer's right edge at "+width+" px: "+right+" of "+footer.width);
            }
            language.select("en");state.mailboxClient=null;
            verify(ownLine,"some width puts the send actions on their own line");
        }
        function test_narrowSettingsAndSetup(){
            fixture.width=560;fixture.height=600;state.act("settings");wait(60);
            var columns=item("settingsColumns"), scroll=item("settingsScroll");
            compare(columns.columns,1);compare(scroll.contentWidth,scroll.width);
            var at=columns.mapToItem(workspace,0,0);
            verify(at.x>=0&&at.x+columns.width<=workspace.width+1,"Settings must not overflow horizontally");
            state.act("setup");wait(60);inside(item("provider-Google"));inside(item("provider-Another provider"));
        }
        function test_setupProviderColumn(){
            fixture.width=1720;fixture.height=972;
            state.data=Store.emptyMailbox();
            state.act("setup");
            const content=item("setupContent");
            const google=item("provider-Google");
            const other=item("provider-Another provider");
            const back=item("setupBackToMail");
            tryCompare(content,"width",560);
            verify(!back.visible);
            const left=content.mapToItem(workspace,0,0).x;
            for (const row of [google,other]) {
                const label=findChild(row,"providerName");
                compare(label.mapToItem(workspace,0,0).x,left);
                compare(row.width,content.width);
            }
            const account={id:"personal",name:"Personal",email:"mail@example.test",signIn:"password",atProvider:true};
            state.data=Object.assign({},state.data,{accounts:[account]});
            tryCompare(back,"visible",true);
            state.data=Object.assign({},state.data,{accounts:[Object.assign({},account,{state:"signed_out"})]});
            tryCompare(back,"visible",false);
        }
        function test_setupProviderHover(){
            fixture.width=1320;fixture.height=780;
            state.act("setup");
            const row=item("provider-Google");
            const marker=findChild(row,"providerMarker");
            mouseMove(row,row.width/2,row.height/2);
            tryCompare(marker,"visible",true);
            compare(marker.width,2);
            mousePress(row,row.width/2,row.height/2);
            tryCompare(marker,"width",3);
            mouseMove(workspace,5,5);
            mouseRelease(workspace,5,5);
            tryCompare(marker,"width",2);
        }
        function test_longSubject(){
            fixture.width=560;fixture.height=600;
            var data=Store.copy(state.data);Store.find(data,"mara").subject="A much longer subject that needs several lines in a narrow window and must never overlap the message toolbar or the thread";state.data=data;wait(60);
            var subject=item("messageSubject"), scroll=item("readingScroll");
            // This checks title geometry; initial thread targeting is tested separately.
            scroll.movementStarted();
            scroll.contentY = 0;
            var titleBottom=subject.mapToItem(workspace,0,subject.height).y;
            var firstMessage=item("history-lena-first");
            verify(firstMessage.mapToItem(workspace,0,0).y>=titleBottom,"Thread must follow the full wrapped subject");
            inside(subject);inside(scroll);
        }
    }
}
