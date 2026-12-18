import QtQuick
import "mail-labels.js" as Labels
import QtQuick.Layouts
import Tacit.Kit as K
import "mail-providers.js" as Providers
import "mail-store.js" as Store

Item {
    id:settings
    required property var controller
    signal googleReconnectRequested()
    signal googleReconnectCanceled()
    property bool googleReconnectPending: false
    property string googleReconnectError: ""
    onVisibleChanged: if (!visible && googleReconnectPending) googleReconnectCanceled()
    readonly property var t:K.Kit.tokens
    function roleName(role) { return ({Archive: qsTr("Archive"), Spam: qsTr("Spam"), Sent: qsTr("Sent"), Trash: qsTr("Trash")})[role] ?? role; }
    readonly property real pageInset:width<t.width.list?t.space.xl:t.space.page
    readonly property bool twoColumns:width-pageInset*2>=t.width.panel*2+t.space.page
    readonly property real columnWidth:Math.min(twoColumns?t.width.rail*2:t.width.list,(width-pageInset*2-(twoColumns?t.space.page:0))/(twoColumns?2:1))
    property string editingSignature:""
    // What only this computer holds of an account (drafts, unsent mail), for the question before removing it.
    property var unsentHere: ({})
    Connections {
        target: settings.controller.mailboxClient
        ignoreUnknownSignals: true
        function onDisconnectSummaryLoaded(id, info, ok) {
            if (ok)
                settings.unsentHere = Object.assign({}, settings.unsentHere, {[id]: info.drafts + info.waiting});
        }
    }
    property string reconnectAccountId: ""
    // Accounts the person opened or closed by hand; an account that needs the person stands open until then.
    property var accountOpen: ({})
    // A failed sync is retried on its own and stays unsaid; after this many in a row the account counts as stalled
    // (an app password account is then asked for its password again, in case that is the cause).
    readonly property int retriesBeforeAsking: 10
    function stalled(sync) { return (sync?.failures ?? 0) >= retriesBeforeAsking; }
    // App password accounts to sign in again: the server refused the password, or sync has stalled.
    readonly property var passwordReconnectAccounts: controller.accounts.filter(account => {
        const sync = controller.syncStatusByAccount?.[account.id];
        return account.signIn === "password" && !account.state
            && !!sync?.failed && (!!sync.signInAgain || stalled(sync));
    })
    readonly property var reconnectAccount: passwordReconnectAccounts.find(account => account.id === reconnectAccountId) ?? null
    component Rule:Rectangle {height:1;color:Qt.alpha(settings.t.inkMain,settings.t.wash.hover+0.02)}
    component Heading:Item {
        property string text
        property bool agent:false
        id:heading
        width:settings.columnWidth;height:settings.t.height.row+settings.t.space.s
        // A section's name a size above its rows. The agent's section carries the agent's mark in its colour; the
        // words stay in the main ink.
        // The agent's mark leads its heading on the column's edge, in the agent's colour.
        K.Symbol {id:mark;visible:heading.agent;anchors.verticalCenter:words.verticalCenter;text:"sparkle";size:settings.t.icon.rail;color:settings.controller.agentInk}
        K.TacitText {id:words;x:heading.agent?mark.width+settings.t.space.s:0;anchors.verticalCenter:parent.verticalCenter;text:heading.text;size:"section";weight:"medium"}
    }
    component Setting:K.WordAction {
        id:row
        property string label
        // Whose it is, after the label in the faint ink (an account's address).
        property string detail:""
        property string value
        property string note:""
        property bool quiet:false
        // The rule under the row; off while what the row opened stands under it and draws the rule itself.
        property bool rule:true
        // A row that opens an editor in place: no chevron (a chevron is a menu), its value in the secondary ink.
        property bool edits:false
        property bool expanded:false
        // A row that opens what belongs to it in place under it (an account): the chevron turns while it is open.
        property bool expands:false
        readonly property bool opens:options.length>0||expands
        property var options:[]
        // A quiet word or number at the end of each option's line.
        property var details:[]
        // The option in force, when the value shown is worded apart from the options (-1: the one equal to value).
        property int chosen:-1
        // A state that needs the person (signed out, sync interrupted): the warning symbol and the risk ink.
        property bool alert:false
        // A state that stands still and needs nothing (an account disconnected): its value a step quieter.
        property bool paused:false
        signal picked(int index)
        width:settings.columnWidth;height:rowContent.implicitHeight+settings.t.space.l*2
        readonly property string displayValue: options.length ? Labels.display(value) : value
        text:"";Accessible.name:label+", "+displayValue
        onActivated:if(options.length)menu.openAt(row,row.width-menu.implicitWidth,row.height+settings.t.space.xs)
        ColumnLayout {
            id:rowContent
            anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
            spacing:settings.t.space.s
            RowLayout {Layout.fillWidth:true;spacing:settings.t.space.l
                // The label leads in the main ink; the value follows in the secondary ink, as the kit's Select shows it.
                K.TacitText {Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;textFormat:Text.StyledText
                    text:row.detail?row.label+"&nbsp;&nbsp;&nbsp;<font color=\""+settings.t.inkFaint+"\">"+row.detail+"</font>":row.label}
                K.Symbol {visible:row.alert;Layout.preferredHeight:0;text:"warning";size:settings.t.icon.rail;color:settings.t.risk}
                // Values stay a step under their labels in the meta ink; a value that opens its editor in place is in
                // the secondary ink, a step brighter.
                // A state that waits on the person is in the main ink after the warning symbol; the risk ink is left to
                // the risky action under it.
                K.TacitText {Layout.maximumWidth:row.width*0.45;wrapMode:Text.Wrap;text:row.displayValue;ink:row.alert?"main":row.edits?"sec":row.paused?"faint":"meta"}
                // The chevron's room is kept in every row, so all values end on one edge; symbols do not set the
                // row's height, so every row is as tall as its words.
                Item {implicitWidth:settings.t.icon.rail;Layout.preferredHeight:0
                K.Symbol {anchors.centerIn:parent;visible:row.opens;text:row.expanded||menu.opened?"expand_less":"expand_more";size:settings.t.icon.rail;color:row.expanded||menu.opened?settings.t.inkMain:settings.t.inkMeta}}
            }
            K.TacitText {visible:row.note!=="";Layout.fillWidth:true;wrapMode:Text.Wrap;text:row.note;size:"meta";ink:"meta"}
        }
        Rule {visible:row.rule;anchors.bottom:parent.bottom;width:parent.width}
        GrammaMenu {id:menu;items:row.options.map((v,i)=>({label:Labels.display(v),detail:row.details[i]??"",checked:row.chosen>=0?i===row.chosen:v===row.value}));onPicked:i=>row.picked(i)}
    }
    // A signature: its row, and under it the editor it opens in place. What is typed is kept at once; Done closes it.
    component Signature:Column {
        id:signature
        property string key
        property string label
        // Whether the provider tells its signature, which then fills the field.
        property bool fromProvider:false
        // The account, for saying why its provider's signature cannot be read.
        property var account:({})
        // Why the field starts empty: Gmail hides signatures made in its own settings, Fastmail tells it only through its
        // own sign-in, and IMAP has no signatures at all.
        readonly property string providerHint:{
            const name=account?.signIn==="google"?"Gmail":Providers.nameFor(account?.email);
            if(name==="Gmail")return qsTr("Gmail does not share signatures made in its settings. Copy yours here.");
            if(name==="Fastmail")return qsTr("Fastmail shares its signature only when you sign in with Fastmail. Enter it here.");
            if(name)return qsTr("%1 does not share its signature with mail apps. Enter it here.").arg(name);
            return qsTr("Your provider does not share its signature with mail apps. Enter it here.");
        }
        readonly property bool editing:settings.editingSignature===key
        width:settings.columnWidth
        // An account's signature, kept by its id (the preview's accounts by their names).
        readonly property string text:(settings.controller.settings.signatures??{})[key]??""
        function keep(value){settings.controller.act("setting",{key:"signatures",value:Object.assign({},settings.controller.settings.signatures??{},{[signature.key]:value})});}
        Setting {objectName:"signature-"+signature.key;label:signature.label;value:signature.editing?"":signature.text.split("\n").filter(Boolean).join(" · ");edits:true;rule:!signature.editing;onActivated:settings.editingSignature=signature.editing?"":signature.key}
        Column {
            visible:signature.editing;width:parent.width;spacing:settings.t.space.m
            topPadding:settings.t.space.xs;bottomPadding:settings.t.space.l
            // Where the provider does not tell its signature, said once, quietly, above the field.
            K.TacitText {
                width:parent.width;visible:!signature.fromProvider;wrapMode:Text.Wrap;size:"meta";ink:"meta"
                text:signature.providerHint
            }
            // On the column's edges, as the words above it.
            K.TextArea {width:parent.width;label:signature.label;text:signature.text;onEdited:{const value=text;Qt.callLater(function(){signature.keep(value);});}onDismissed:settings.editingSignature=""
                onVisibleChanged:if(visible){input.forceActiveFocus();input.cursorPosition=input.length;}}
            K.Slab {tone:"default";filled:true;text:qsTr("Done");onActivated:settings.editingSignature=""}
        }
        Rule {visible:signature.editing;width:parent.width}
    }
    // A real on or off: the label and the kit's Switch, on the rows' height and rule.
    component Toggle:Item {
        id:toggle
        property string label
        property bool checked
        property alias switchName:control.objectName
        signal toggled(bool value)
        width:settings.columnWidth;height:words.implicitHeight+settings.t.space.l*2
        K.TacitText {id:words;anchors.left:parent.left;anchors.right:control.left;anchors.rightMargin:settings.t.space.l;anchors.verticalCenter:parent.verticalCenter;wrapMode:Text.Wrap;text:toggle.label}
        K.Switch {id:control;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;label:toggle.label;checked:toggle.checked;onToggled:v=>toggle.toggled(v)}
        Rule {anchors.bottom:parent.bottom;width:parent.width}
    }
    Flickable {
        id:view;objectName:"settingsScroll"
        anchors.fill:parent;contentWidth:width;contentHeight:settingsContent.y+settingsContent.implicitHeight+settings.t.space.page;clip:true;boundsBehavior:Flickable.StopAtBounds
        ColumnLayout {
            id:settingsContent
            x:(parent.width-width)/2;y:settings.t.space.page
            width:Math.max(0,Math.min(parent.width-settings.pageInset*2,settings.twoColumns?settings.t.width.rail*4+settings.t.space.page:settings.t.width.list));spacing:settings.t.space.l
            GrammaAction {
                text: settings.controller.signedInAccountCount ? qsTr("Back to Mail") : qsTr("Back to provider selection")
                onActivated: settings.controller.act(settings.controller.signedInAccountCount ? "back" : "setup")
            }
            Rule {Layout.fillWidth:true}
            Headline {text:qsTr("Settings")}
            // The sections in two columns that stack on their own (accounts, the agent, notifications on the left;
            // sending, reading, accessibility on the right), so what opens in one never moves the other. One column
            // reads the left column, then the right, so the order is the same at every width.
            Item {
                id:columns;objectName:"settingsColumns"
                readonly property bool two:settings.twoColumns
                readonly property int columns:two?2:1
                readonly property real gap:settings.t.space.page
                readonly property real rightX:two?settings.columnWidth+settings.t.space.page:0
                Layout.fillWidth:true;Layout.topMargin:settings.t.space.l
                implicitHeight:Math.max(notificationsSection.y+notificationsSection.height,accessibilitySection.y+accessibilitySection.height)
            Column {
                id:accountsSection
                x:0;y:0;width:settings.columnWidth;spacing:0
                Heading {text:qsTr("Accounts")}
                // One row per account: its state and when it last synced. The row opens in place under itself: what
                // the account needs first (signing in again, a new password, its folders), then its actions as
                // words: removing the account last, asking first in its own words.
                Repeater {
                    model: settings.controller.accounts
                    delegate: Column {
                        id: account
                        required property var modelData
                        width: settings.columnWidth
                        spacing: 0
                        // Where the account stands and how it signs in, as the backend says.
                        readonly property string accountState: modelData.state ?? ""
                        readonly property bool signedOut: accountState === "signed_out"
                        readonly property bool cleaningUp: accountState === "stopping" || accountState === "removing"
                        readonly property var sync: settings.controller.syncStatusByAccount?.[modelData.id]
                        readonly property bool offline: signedOut || accountState === "removing"
                        readonly property bool canDisconnect: !!modelData.atProvider
                        readonly property bool googleAccount: modelData.signIn === "google"
                        readonly property bool google: googleAccount && (signedOut || (!accountState && !!sync?.signInAgain))
                        readonly property bool fastmail: modelData.signIn === "fastmail" && !accountState && !!sync?.signInAgain
                        readonly property bool password: settings.passwordReconnectAccounts.some(a => a.id === modelData.id)
                        // A role is missing only where the account reports the folders it syncs (an IMAP account);
                        // one that names its own roles reports none, and nothing can be missing.
                        readonly property var missingRoles: Object.keys(sync?.folders ?? {}).length
                            ? ["Archive", "Spam", "Sent", "Trash"].filter(role => !sync.folders[role]) : []
                        readonly property int missingCount: missingRoles.length
                        readonly property bool missingFolders: missingCount > 0
                        readonly property string syncedAt: sync?.lastSynced ? Store.pastTime(new Date(sync.lastSynced), new Date(), Labels.timeWords()) : ""
                        // What stands under the row, from the account's state (never from the items' own visibility,
                        // which is false while the block is hidden).
                        readonly property bool showGoogle: !!settings.controller.mailboxClient && google
                        readonly property bool showFastmail: fastmail
                        readonly property bool showPassword: password && settings.reconnectAccountId !== modelData.id
                        // Signed out, not a Google account: signed in again through Add account.
                        readonly property bool showSignInAgain: signedOut && !googleAccount
                        // Sync failed many times in a row and nothing the person can do is known: said quietly.
                        readonly property bool interrupted: !!sync?.failed && settings.stalled(sync) && !google && !fastmail && !password
                        readonly property bool needsPerson: cleaningUp
                            || (!offline && (google || fastmail || password || missingFolders))
                        // Sync has stopped (sign-in needed, interrupted, signed out): then when it last synced is said.
                        readonly property bool syncStopped: offline || google || fastmail || password || interrupted
                            || accountState === "stopping"
                        // How much of its mail is on this computer, in all its folders.
                        readonly property var notes: [(modelData.messageCount ?? -1) >= 0
                                ? (modelData.messageCount === 1 ? qsTr("%L1 message on this computer")
                                    : qsTr("%L1 messages on this computer")).arg(modelData.messageCount) : "",
                            sync?.lastSynced && syncStopped ? qsTr("Last synced %1").arg(syncedAt) : "",
                            signedOut ? qsTr("Mail and drafts are saved on this computer.") : "",
                            sync?.sentCopyPending ? qsTr("Mail sent. Copy in Sent pending.") : ""].filter(Boolean)
                        readonly property bool open: settings.accountOpen[modelData.id] ?? (needsPerson || google || fastmail || password)
                        readonly property bool reconnecting: settings.reconnectAccountId === modelData.id
                        // What it holds only here is asked for when it opens, for the question before removing it.
                        readonly property bool removable: canDisconnect && opened.visible
                        onRemovableChanged: if (removable && settings.controller.mailboxClient) settings.controller.mailboxClient.loadDisconnectSummary(modelData.id)
                        function toggle() {
                            const next = Object.assign({}, settings.accountOpen);
                            next[modelData.id] = !open;
                            settings.accountOpen = next;
                            if (open) return;
                            if (reconnecting) settings.reconnectAccountId = "";
                        }
                        Setting {
                            label: account.modelData.name === account.modelData.email ? account.modelData.email : account.modelData.name
                            detail: account.modelData.name === account.modelData.email ? "" : account.modelData.email
                            value: account.signedOut ? qsTr("Signed out")
                                : account.cleaningUp ? qsTr("Cleanup incomplete")
                                : account.google || account.fastmail || account.password ? qsTr("Sign-in expired")
                                : account.interrupted ? qsTr("Sync interrupted")
                                : account.missingFolders ? (account.missingCount === 1 ? qsTr("%1 folder not found").arg(settings.roleName(account.missingRoles[0])) : qsTr("Folders not found"))
                                : account.sync?.lastSynced ? qsTr("Synced %1").arg(account.syncedAt) : qsTr("Signed in")
                            alert: account.needsPerson
                            paused: account.signedOut
                            quiet: true
                            // When it last synced is said once: in the value while all is well, under it while
                            // sync has stopped.
                            // Under the row while it is closed; on the open account's edge while it is open.
                            note: opened.visible ? "" : account.notes.join("\n")
                            expands: true
                            expanded: opened.visible
                            rule: !opened.visible
                            onActivated: account.toggle()
                        }
                        // What the account opened, inset under its row so it reads as the row's own.
                        Column {
                            id: opened
                            readonly property real inner: width - leftPadding
                            width: parent.width
                            leftPadding: settings.t.space.xl
                            spacing: settings.t.space.m
                            topPadding: visible ? settings.t.space.s : 0
                            bottomPadding: visible ? settings.t.space.m : 0
                            visible: account.open || account.reconnecting
                            // What the row would say under it: when it last synced, what stays.
                            Repeater {
                                model: account.notes
                                delegate: K.TacitText {
                                    required property string modelData
                                    width: opened.inner
                                    wrapMode: Text.Wrap
                                    text: modelData
                                    size: "meta"
                                    ink: "meta"
                                }
                            }
                            K.Slab {
                                id: signIn
                                objectName: account.googleAccount ? "googleSignInAgain" : ""
                                tone: "default"
                                filled: true
                                visible: account.showGoogle
                                waiting: settings.googleReconnectPending
                                text: account.signedOut ? qsTr("Sign in again") : qsTr("Sign in to Google again")
                                onActivated: settings.googleReconnectRequested();
                            }
                            K.TacitText {
                                width: opened.inner
                                visible: account.google && (settings.googleReconnectPending || !!settings.googleReconnectError)
                                wrapMode: Text.Wrap
                                ink: settings.googleReconnectError && !settings.googleReconnectPending ? "risk" : "sec"
                                text: settings.googleReconnectPending
                                    ? qsTr("Finish signing in to Google in your browser.") : settings.googleReconnectError
                            }
                            GrammaAction {
                                objectName: account.googleAccount ? "cancelGoogleReconnect" : ""
                                visible: account.google && settings.googleReconnectPending
                                text: qsTr("Cancel sign-in")
                                onActivated: settings.googleReconnectCanceled()
                            }
                            K.Slab {
                                id: fastmailSignIn
                                tone: "default"
                                filled: true
                                visible: account.showFastmail
                                text: qsTr("Sign in to Fastmail again")
                                onActivated: settings.controller.act("setup");
                            }
                            K.Slab {
                                tone: "default"
                                filled: true
                                visible: account.showSignInAgain
                                text: qsTr("Sign in again")
                                onActivated: settings.controller.act("setup")
                            }
                            K.Slab {
                                id: reconnect
                                objectName: account.password ? "passwordReconnect-" + account.modelData.id : ""
                                tone: "default"
                                filled: true
                                visible: account.showPassword
                                text: qsTr("Enter a new app password")
                                onActivated: settings.reconnectAccountId = account.modelData.id;
                            }
                            Loader {
                                id: reconnectPrompt
                                width: opened.inner
                                active: settings.reconnectAccountId === account.modelData.id && !!settings.reconnectAccount
                                sourceComponent: ReconnectPrompt {
                                    client: settings.controller.mailboxClient
                                    account: settings.reconnectAccount
                                    onClosed: settings.reconnectAccountId = ""
                                }
                            }
                            // A folder the server did not name for Tacit: chosen here, where the account says so.
                            Loader {
                                id: folders
                                width: opened.inner
                                active: account.missingFolders
                                    && !!settings.controller.mailboxClient
                                sourceComponent: AccountFolders {
                                    client: settings.controller.mailboxClient
                                    accountId: account.modelData.id
                                    roles: account.missingRoles
                                }
                            }
                            // Removing the account, last, as a word: its credential and everything Tacit keeps of it on
                            // this computer go; the mail at the provider stays, so it is no risk. It cannot be undone, so it
                            // asks first in its own words, naming the drafts only this computer holds.
                            Column {
                                width: opened.inner
                                topPadding: settings.t.space.xs
                                spacing: settings.t.space.xs
                                visible: account.canDisconnect
                                GrammaAction {
                                    id: remove
                                    readonly property int unsent: settings.unsentHere[account.modelData.id] ?? 0
                                    objectName: "remove-" + account.modelData.id
                                    text: qsTr("Remove account")
                                    confirm: unsent > 0 ? qsTr("Remove account, %n draft(s) lost", "", unsent) : qsTr("Remove account and its local mail")
                                    onActivated: settings.controller.removeAccount(account.modelData.id)
                                }
                                K.TacitText {
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    size: "meta"
                                    ink: "meta"
                                    text: qsTr("All local mail is deleted. Mail at your provider stays.")
                                }
                            }
                        }
                        Rule {visible:opened.visible;width:parent.width}
                    }
                }
                // The section's own action, on a row's rhythm; the section's end closes it.
                Item {
                    // The button at its foot, as far from the last account's rule as rows are from their groups.
                    width:parent.width;height:addRow.height+settings.t.space.l+settings.t.space.xs
                    K.Slab {id:addRow;anchors.bottom:parent.bottom;text:qsTr("Add account");onActivated:settings.controller.act("setup")}
                }
            }
            Column {
                id:sendingSection
                x:columns.rightX;y:columns.two?0:notificationsSection.y+notificationsSection.height+columns.gap;width:settings.columnWidth;spacing:0
                Heading {text:qsTr("Sending")}
                Setting {label:qsTr("Undo after sending");value:qsTr("%1 seconds").arg(settings.controller.settings.undoSeconds);options:[5,10,20,30].map(n => qsTr("%1 seconds").arg(n));onPicked:i=>settings.controller.act("setting",{key:"undoSeconds",value:[5,10,20,30][i]})}
                // One per signed-in account, in the order the accounts stand in.
                Repeater {
                    model: settings.controller.connectedAccounts
                    delegate: Signature {
                        required property var modelData
                        key: modelData.id || modelData.name
                        account: modelData
                        label: qsTr("Signature for %1").arg(modelData.name || modelData.email)
                        fromProvider: settings.controller.readsProviderSignature?.(modelData) ?? false
                    }
                }
            }
            Column {
                id:agentSection
                x:0;y:accountsSection.y+accountsSection.height+columns.gap;width:settings.columnWidth;spacing:0
                Heading {text:qsTr("Your agent");agent:true}
                Toggle {label:qsTr("Draft replies for you to review");checked:!!settings.controller.settings.agentDrafts;onToggled:v=>settings.controller.act("setting",{key:"agentDrafts",value:v})}
                Setting {
                    objectName: "agentScopeSetting"
                    // All accounts, or one signed-in account, kept by its id (the preview's accounts by their names).
                    readonly property var accounts: settings.controller.connectedAccounts
                    readonly property var keys: ["All accounts"].concat(accounts.map(a => a.id || a.name))
                    label: qsTr("Mail it may read")
                    note: qsTr("Your agent prepares replies from this mail only. Only you send them.")
                    options: ["All accounts"].concat(accounts.map(a => a.name || a.email))
                    readonly property string scope: String(settings.controller.settings.agentScope || "All accounts").replace(/ only$/, "")
                    // An account no longer here reads no mail: said so, rather than taken for all of them.
                    chosen: keys.indexOf(scope)
                    value: chosen >= 0 ? Labels.display(options[chosen]) : qsTr("No account")
                    onPicked: index => settings.controller.act("setting", {key: "agentScope", value: keys[index]})
                }
            }
            Column {
                id:readingSection
                x:columns.rightX;y:sendingSection.y+sendingSection.height+columns.gap;width:settings.columnWidth;spacing:0
                Heading {text:qsTr("Reading")}
                Setting {
                    objectName: "textMailColourSetting"
                    readonly property var inks: ["main", "sec", "meta", "faint", "smart"]
                    label: qsTr("Font colour")
                    options: [qsTr("inkMain"), qsTr("inkSec"), qsTr("inkMeta"), qsTr("inkFaint"), qsTr("Smart")]
                    value: options[inks.indexOf(settings.controller.settings.bodyInk)]
                    onPicked: index => settings.controller.act("setting", {key: "bodyInk", value: inks[index]})
                }
                Setting {
                    objectName: "textMailWeightSetting"
                    readonly property var weights: [300, 350, 400, 450, 500, 550, 600]
                    label: qsTr("Mail text weight")
                    readonly property var names: ({300: qsTr("Light"), 350: qsTr("Semilight"), 400: qsTr("Book"), 450: qsTr("Regular"), 500: qsTr("Medium"), 550: qsTr("Semibold"), 600: qsTr("Bold")})
                    // Each step by its name, its number quiet at the line's end.
                    options: weights.map(value => names[value])
                    details: weights.map(String)
                    chosen: weights.indexOf(settings.controller.settings.bodyWeight)
                    // The row says what the menu ticks.
                    value: names[settings.controller.settings.bodyWeight] ?? String(settings.controller.settings.bodyWeight)
                    onPicked: index => settings.controller.act("setting", {key: "bodyWeight", value: weights[index]})
                }
                Setting {
                    objectName: "htmlBackgroundSetting"
                    readonly property var modes: ["none", "primary", "overlay", "auto"]
                    label: qsTr("HTML mail background")
                    options: [qsTr("None"), qsTr("Primary ink"), qsTr("Overlay"), qsTr("Auto")]
                    value: options[modes.indexOf(settings.controller.settings.htmlBackground)]
                    onPicked: index => settings.controller.act("setting", {key: "htmlBackground", value: modes[index]})
                }
                Setting {label:qsTr("Pictures from the web");value:settings.controller.settings.pictures;note:qsTr("Pictures in mail can tell the sender when you opened it.");options:["Ask first","Never","Always"];onPicked:i=>settings.controller.act("setting",{key:"pictures",value:options[i]})}
            }
            Column {
                id:notificationsSection
                x:0;y:agentSection.y+agentSection.height+columns.gap;width:settings.columnWidth;spacing:0
                Heading {text:qsTr("Notifications")}
                Setting {label:qsTr("New mail");value:settings.controller.settings.notifications;options:["From people only","All new mail","Off"];onPicked:i=>settings.controller.act("setting",{key:"notifications",value:options[i]})}
            }
            Column {
                id:accessibilitySection
                x:columns.rightX;y:readingSection.y+readingSection.height+columns.gap;width:settings.columnWidth;spacing:0
                Heading {text:qsTr("Accessibility")}
                Toggle {switchName:"reduceMotion";label:qsTr("Reduce motion");checked:settings.controller.settings.reducedMotion;onToggled:v=>settings.controller.act("setting",{key:"reducedMotion",value:v})}
            }
        }
    }
    }
    K.Glide {view:view}
    K.ScrollBar {view:view;anchors.fill:view}
}
