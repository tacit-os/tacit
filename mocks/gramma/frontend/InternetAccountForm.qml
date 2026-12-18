import QtQuick
import QtQuick.Layouts
import Tacit.Kit as K
import "mail-providers.js" as Providers

Flickable {
    id: form
    required property var client
    required property real columnWidth
    property string providerName: ""
    readonly property var providerSettings: Providers.settings(providerName, validEmail)
    signal canceled()
    signal connected()
    signal fastmailSignIn()
    property bool submitting: false
    property string failure: ""
    property bool showingFailureDetails: false
    property bool showingLoginUsername: false
    readonly property var tokens: K.Kit.tokens
    readonly property bool canConnect: !submitting && !!email.text.trim() && !!imap.text.trim()
        && !!smtp.text.trim() && !!password.text
        && (!providerSettings?.bridge || !!username.text.trim())
    readonly property string validEmail: {
        const entered = email.text.trim();
        const domain = Providers.settings(providerName, "")?.domains[0];
        const address = entered && !entered.includes("@") && domain ? entered + "@" + domain : entered;
        const pattern = /^[^\s@.,;<>]+(?:\.[^\s@.,;<>]+)*@(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$/i;
        return pattern.test(address) ? address : "";
    }
    contentWidth: width
    contentHeight: Math.max(height, fields.y + fields.implicitHeight + tokens.space.page)
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    // What a person still has to do at their provider before the account connects: where to go and what to make
    // there, in the provider's own words for it.
    function hintFor(name) {
        switch (name) {
        case "Gmail":
            return qsTr("Gmail connects best through Google’s own sign-in. Go back to the providers and choose Google.")
        case "Yahoo":
            return qsTr("Yahoo needs an app password here, not your usual password. On Yahoo’s Account security page, choose Create app password under External connections, then enter it below.")
        case "AOL":
            return qsTr("AOL needs an app password here, not your usual password. On AOL’s Account security page, choose Generate app password, then enter it below.")
        case "iCloud":
            return qsTr("iCloud needs an app-specific password here, not your Apple Account password. Create one at account.apple.com under Sign-In and Security, then enter it below.")
        case "GMX":
            return qsTr("GMX lets mail apps in once you allow it. In GMX’s settings, open POP3/IMAP under Email and allow access, then enter your GMX password below.")
        case "WEB.DE":
            return qsTr("WEB.DE lets mail apps in once you allow it. In WEB.DE’s settings, open POP3/IMAP under Email and allow access, then enter your WEB.DE password below.")
        case "Fastmail":
            return qsTr("Signing in with Fastmail is the simplest way. To use a password instead, create an app password under Privacy & Security in Fastmail’s settings and enter it below.")
        case "Posteo":
            return qsTr("Enter your Posteo address and password. Posteo needs nothing else.")
        case "mailbox.org":
            return qsTr("Enter your mailbox.org password. If you use two-factor authentication, create an app password under Security in mailbox.org’s settings and enter that instead.")
        case "Proton Mail Bridge":
            return qsTr("Start Proton Mail Bridge and select SSL for IMAP and SMTP. Use the username and password shown in Bridge. The Bridge certificate must be trusted by your system.")
        }
        return qsTr("Use your password or an app password if required. Enter server addresses with their TLS ports, for example imap.example.com:993 and smtp.example.com:465.")
    }

    function validServer(address) {
        const parts = /^(?:\[[^\[\]\s\/\\]+\]|[^:\[\]\s\/\\]+):([0-9]+)$/.exec(address);
        return !!parts && Number(parts[1]) >= 1 && Number(parts[1]) <= 65535;
    }

    function submit() {
        if (!canConnect)
            return;
        showingFailureDetails = false;
        const errors = [];
        if (!validEmail)
            errors.push(qsTr("Enter a valid email address, including the domain after @."));
        if (!validServer(imap.text.trim()))
            errors.push(qsTr("Enter a valid incoming mail server (IMAP), including its port."));
        if (!validServer(smtp.text.trim()))
            errors.push(qsTr("Enter a valid outgoing mail server (SMTP), including its port."));
        failure = errors.join("\n");
        if (failure)
            return;

        email.text = validEmail;
        submitting = true;
        client.connectInternetAccount({
            email: email.text.trim(),
            username: username.text.trim(),
            imap: imap.text.trim(),
            smtp: smtp.text.trim(),
            password: password.text
        });
        password.text = "";
    }

    Connections {
        target: form.client
        function onInternetAccountConnected(ok, error) {
            if (!form.submitting)
                return;
            form.submitting = false;
            if (ok) {
                form.connected();
                return;
            }
            const errors = {
                "invalid input": qsTr("The mail service rejected the account details without identifying a field."),
                conflict: qsTr("This account is already connected or is still being disconnected. Check Accounts in Settings."),
                imap_setup_failed: qsTr("Could not sign in to the incoming mail server. Check its address and your credentials."),
                smtp_setup_failed: qsTr("Could not sign in to the outgoing mail server. Check its address and your credentials."),
                credential_store_failed: qsTr("Could not save the password. Check that your system keychain is available and unlocked.")
            };
            form.failure = errors[error] || qsTr("No further error details were received. Check that the mail service is running and try again.");
            password.focusIn();
        }
    }

    function updateSuggestions() {
        username.suggest(providerSettings?.bridge ? "" : validEmail);
        imap.suggest(providerSettings?.imap ?? "");
        smtp.suggest(providerSettings?.smtp ?? "");
    }

    onValidEmailChanged: updateSuggestions()
    onProviderSettingsChanged: updateSuggestions()
    Component.onCompleted: updateSuggestions()

    component SuggestedField: K.Field {
        property bool manuallyEdited: false
        onEdited: manuallyEdited = true

        function suggest(value) {
            if (!manuallyEdited)
                text = value;
        }
    }

    ColumnLayout {
        id: fields
        x: (form.width - width) / 2
        y: Math.max(form.tokens.space.xl, form.height - implicitHeight - form.tokens.space.page)
        width: form.columnWidth
        spacing: form.tokens.space.l
        GrammaAction {
            text: qsTr("Back to providers")
            enabled: !form.submitting
            onActivated: form.canceled()
        }
        Headline {
            Layout.fillWidth: true
            text: form.providerName ? qsTr("Connect %1").arg(form.providerName) : qsTr("Connect a mail account")
        }
        GrammaAction {
            objectName: "fastmailOAuthSignIn"
            visible: form.providerName === "Fastmail"
            enabled: !form.submitting
            text: qsTr("Sign in with Fastmail")
            onActivated: form.fastmailSignIn()
        }
        K.TacitText {
            objectName: "providerHint"
            Layout.fillWidth: true
            // the chosen provider's, or for another provider the one the address belongs to
            text: form.hintFor(form.providerName && form.providerName !== "Another provider"
                ? form.providerName : Providers.nameFor(form.validEmail))
            wrapMode: Text.Wrap
            ink: "sec"
        }
        K.Field {
            id: email
            objectName: "accountEmail"
            Layout.fillWidth: true
            enabled: !form.submitting
            hint: qsTr("Email address")
            input.inputMethodHints: Qt.ImhEmailCharactersOnly
        }
        K.InlineLink {
            visible: !username.visible
            enabled: !form.submitting
            text: qsTr("Use a different login username")
            onActivated: {
                form.showingLoginUsername = true;
                username.focusIn();
            }
        }
        SuggestedField {
            id: username
            visible: form.showingLoginUsername || !!form.providerSettings?.bridge
            objectName: "accountUsername"
            Layout.fillWidth: true
            enabled: !form.submitting
            hint: form.providerSettings?.bridge ? qsTr("Bridge username") : qsTr("Login username")
        }
        SuggestedField {
            id: imap
            objectName: "accountIncomingServer"
            Layout.fillWidth: true
            enabled: !form.submitting
            hint: qsTr("Incoming server (IMAP)")
        }
        SuggestedField {
            id: smtp
            objectName: "accountOutgoingServer"
            Layout.fillWidth: true
            enabled: !form.submitting
            hint: qsTr("Outgoing server (SMTP)")
        }
        K.Field {
            id: password
            objectName: "accountAppPassword"
            Layout.fillWidth: true
            enabled: !form.submitting
            hint: form.providerSettings?.bridge ? qsTr("Bridge password")
                : form.providerSettings?.appPassword ? qsTr("App password") : qsTr("Password or app password")
            input.echoMode: TextInput.Password
            input.inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
            onAccepted: form.submit()
        }
        K.Slab {
            objectName: "connectInternetAccount"
            tone: "default"
            filled: true
            maxWidth: fields.width
            text: form.submitting ? qsTr("Checking your connection…") : qsTr("Connect")
            waiting: !form.canConnect
            onActivated: form.submit()
        }
        Flow {
            Layout.fillWidth: true
            visible: !!form.failure
            spacing: form.tokens.space.xs
            K.TacitText {
                width: Math.min(implicitWidth, fields.width)
                wrapMode: Text.Wrap
                text: qsTr("Could not connect this account.")
            }
            K.InlineLink {
                objectName: "accountFailureDetailsLink"
                text: qsTr("Details")
                onActivated: form.showingFailureDetails = true
            }
        }
    }

    Item {
        parent: form
        width: form.width
        height: form.height
        z: 1
        visible: form.showingFailureDetails || failurePanel.visible
        Shortcut {
            sequence: "Escape"
            enabled: form.showingFailureDetails
            onActivated: form.showingFailureDetails = false
        }
        MouseArea {
            anchors.fill: parent
            enabled: form.showingFailureDetails
            onClicked: form.showingFailureDetails = false
        }
        K.DockedPanel {
            id: failurePanel
            objectName: "accountFailureDetailsPanel"
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            openWidth: Math.min(form.tokens.width.panel, form.width)
            open: form.showingFailureDetails
            label: qsTr("Connection details")

            MouseArea { anchors.fill: parent }
            Flickable {
                anchors.fill: parent
                anchors.margins: form.tokens.space.l
                contentWidth: width
                contentHeight: details.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ColumnLayout {
                    id: details
                    width: parent.width
                    spacing: form.tokens.space.l
                    Headline {
                        Layout.fillWidth: true
                        text: failurePanel.label
                    }
                    K.TacitText {
                        objectName: "accountFailureDescription"
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: form.failure
                    }
                    GrammaAction {
                        Layout.leftMargin: form.tokens.space.m + form.tokens.space.xs
                        text: qsTr("Close")
                        onActivated: form.showingFailureDetails = false
                    }
                }
            }
        }
    }
}
