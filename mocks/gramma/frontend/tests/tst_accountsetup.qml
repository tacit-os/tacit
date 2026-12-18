import QtQuick
import QtTest
import ".." as Mail

Item {
    width: 900
    height: 720

    QtObject {
        id: mockClient
        property int attempts: 0
        property int googleAttempts: 0
        property int googleCancels: 0
        property int fastmailAttempts: 0
        property int fastmailCancels: 0
        function connectFastmailAccount() { ++fastmailAttempts; }
        function cancelFastmailAccount() { ++fastmailCancels; }
        function connectGoogleAccount() { ++googleAttempts; }
        function cancelGoogleAccount() { ++googleCancels; }
        signal internetAccountConnected(bool ok, string error)
        function connectInternetAccount(settings) {
            ++attempts;
            test.compare(settings.email, "mail@example.test");
            test.compare(settings.imap, "imap.example.test:993");
            test.compare(settings.smtp, "smtp.example.test:465");
            test.compare(settings.password, "fixture-only");
        }
    }

    Mail.InternetAccountForm {
        id: form
        anchors.fill: parent
        client: mockClient
        columnWidth: 400
    }

    QtObject {
        id: setupController
        readonly property var accounts: []
        readonly property var ui: ({provider: "", view: "setup"})
        readonly property var mailboxClient: mockClient
    }

    Component {
        id: setupComponent
        Mail.AccountSetup {
            width: 900
            height: 720
            controller: setupController
        }
    }

    Component {
        id: validationForm
        Mail.InternetAccountForm {
            anchors.fill: parent
            columnWidth: 400
            client: QtObject {
                property var submitted: null
                signal internetAccountConnected(bool ok, string error)
                function connectInternetAccount(settings) { submitted = settings; }
            }
        }
    }

    TestCase {
        id: test
        name: "InternetAccountSetup"
        when: windowShown

        function test_googleSignInCanBeCanceled() {
            const setup = createTemporaryObject(setupComponent, form.parent);
            verify(setup !== null);
            const google = findChild(setup, "provider-Google");
            const cancel = findChild(setup, "cancelGoogleSignIn");
            verify(google !== null && cancel !== null);
            tryVerify(() => google.width > 0 && google.mapToItem(setup, 0, 0).y > 0);
            google.forceActiveFocus();
            keyClick(Qt.Key_Space);
            compare(mockClient.googleAttempts, 1);
            verify(cancel.visible);
            verify(!google.enabled);
            cancel.activated();
            compare(mockClient.googleCancels, 1);
            verify(google.enabled);
            verify(!cancel.visible);
        }

        function test_fastmailOAuthUsesTheBrowserFlow() {
            const setup = createTemporaryObject(setupComponent, form.parent);
            verify(setup !== null);
            findChild(setup, "provider-Fastmail").clicked();
            const signIn = findChild(setup, "fastmailOAuthSignIn");
            verify(signIn.visible);
            signIn.activated();
            compare(mockClient.fastmailAttempts, 1);
            const cancel = findChild(setup, "cancelGoogleSignIn");
            verify(cancel.visible);
            cancel.activated();
            compare(mockClient.fastmailCancels, 1);
            verify(!cancel.visible);
        }

        function test_formSitsAtBottomAndScrollsInShortWindow() {
            const viewport = form.parent;
            const originalHeight = viewport.height;
            const submit = findChild(form, "connectInternetAccount");
            compare(findChild(form, "accountEmail").width, form.columnWidth);
            const bottom = () => submit.mapToItem(form, 0, submit.height).y;
            tryCompare(form, "contentHeight", originalHeight);
            compare(Math.round(bottom()), originalHeight - form.tokens.space.page);

            try {
                viewport.height = 320;
                tryVerify(() => form.contentHeight > form.height);
                form.contentY = form.contentHeight - form.height;
                compare(Math.round(bottom()), form.height - form.tokens.space.page);
            } finally {
                viewport.height = originalHeight;
                form.contentY = 0;
            }
        }

        function test_autofillUpdatesOnlySuggestedFields() {
            const email = findChild(form, "accountEmail");
            const username = findChild(form, "accountUsername");
            const imap = findChild(form, "accountIncomingServer");
            const smtp = findChild(form, "accountOutgoingServer");
            const password = findChild(form, "accountAppPassword");
            email.text = "test@gmx.";
            compare(username.text, "");
            compare(imap.text, "");
            compare(smtp.text, "");

            email.text = "test@GMX.DE";
            compare(username.text, "test@GMX.DE");
            compare(imap.text, "imap.gmx.net:993");
            compare(smtp.text, "mail.gmx.net:465");
            compare(password.text, "");

            imap.text = "custom.example.test:993";
            imap.edited();
            email.text = "other@gmail.com";
            compare(username.text, "other@gmail.com");
            compare(imap.text, "custom.example.test:993");
            compare(smtp.text, "smtp.gmail.com:465");

            email.text = "other@example.test";
            compare(username.text, "other@example.test");
            compare(imap.text, "custom.example.test:993");
            compare(smtp.text, "");
            compare(password.text, "");
            imap.manuallyEdited = false;
            email.text = "";
        }

        function test_providerChoicePrefillsServers_data() {
            return [
                {tag: "Yahoo", imap: "imap.mail.yahoo.com:993", smtp: "smtp.mail.yahoo.com:465"},
                {tag: "AOL", imap: "imap.aol.com:993", smtp: "smtp.aol.com:465"},
                {tag: "iCloud", imap: "imap.mail.me.com:993", smtp: "smtp.mail.me.com:587"},
                {tag: "GMX", imap: "imap.gmx.net:993", smtp: "mail.gmx.net:465"},
                {tag: "WEB.DE", imap: "imap.web.de:993", smtp: "smtp.web.de:465"},
                {tag: "Fastmail", imap: "imap.fastmail.com:993", smtp: "smtp.fastmail.com:465"},
                {tag: "Posteo", imap: "posteo.de:993", smtp: "posteo.de:465"},
                {tag: "mailbox.org", imap: "imap.mailbox.org:993", smtp: "smtp.mailbox.org:465"},
                {tag: "Proton Mail Bridge", imap: "127.0.0.1:1143", smtp: "127.0.0.1:1025", bridge: true}
            ];
        }

        function test_providerChoicePrefillsServers(row) {
            const setup = createTemporaryObject(setupComponent, form.parent);
            verify(setup !== null);
            compare(findChild(setup, "provider-Microsoft"), null);
            const provider = findChild(setup, "provider-" + row.tag);
            verify(provider !== null && provider.enabled);
            provider.clicked();

            const imap = findChild(setup, "accountIncomingServer");
            const smtp = findChild(setup, "accountOutgoingServer");
            const username = findChild(setup, "accountUsername");
            const password = findChild(setup, "accountAppPassword");
            const submit = findChild(setup, "connectInternetAccount");
            findChild(setup, "accountEmail").text = "user@custom.example";
            compare(imap.text, row.imap);
            compare(smtp.text, row.smtp);
            compare(username.text, row.bridge ? "" : "user@custom.example");
            compare(password.text, "");
            if (row.bridge) {
                password.text = "bridge-test-password";
                verify(!submit.enabled);
                username.text = "bridge-user";
                verify(submit.enabled);
            }
        }

        function test_passwordAddressValidation_data() {
            return [
                {tag: "Fastmail short address", provider: "Fastmail", entered: "mail.user", expected: "mail.user@fastmail.com"},
                {tag: "Fastmail full address", provider: "Fastmail", entered: "mail.user@fastmail.com", expected: "mail.user@fastmail.com"},
                {tag: "custom domain retained", provider: "Fastmail", entered: "mail.user@custom.example", expected: "mail.user@custom.example"},
                {tag: "partial domain rejected", provider: "Fastmail", entered: "mail.user@", expected: ""},
                {tag: "manual setup needs domain", provider: "", entered: "mail.user", expected: ""},
                {tag: "invalid server port", provider: "Fastmail", entered: "mail.user", expected: "", invalidPort: true}
            ];
        }

        function test_passwordAddressValidation(row) {
            const accountForm = createTemporaryObject(validationForm, form.parent, {providerName: row.provider});
            verify(accountForm);
            const email = findChild(accountForm, "accountEmail");
            email.text = row.entered;
            findChild(accountForm, "accountIncomingServer").text = row.invalidPort
                ? "imap.example.test:65536" : "imap.example.test:993";
            findChild(accountForm, "accountOutgoingServer").text = "smtp.example.test:465";
            findChild(accountForm, "accountAppPassword").text = "fixture-only";
            accountForm.submit();
            if (row.expected) {
                compare(accountForm.client.submitted?.email, row.expected);
                compare(accountForm.client.submitted?.username, row.expected);
                compare(email.text, row.expected);
            } else {
                compare(accountForm.client.submitted, null);
                findChild(accountForm, "accountFailureDetailsLink").activated();
                const detail = findChild(accountForm, "accountFailureDescription");
                compare(detail.text, row.invalidPort
                    ? "Enter a valid incoming mail server (IMAP), including its port."
                    : "Enter a valid email address, including the domain after @.");
            }
        }

        function test_connectionDetailsOpenAndClose() {
            const setup = createTemporaryObject(setupComponent, form.parent);
            verify(setup);
            findChild(setup, "provider-Another provider").clicked();
            // Use a submission to deliver the error through the same path as the backend.
            findChild(setup, "accountEmail").text = "mail@example.test";
            findChild(setup, "accountIncomingServer").text = "imap.example.test:993";
            findChild(setup, "accountOutgoingServer").text = "smtp.example.test:465";
            findChild(setup, "accountAppPassword").text = "fixture-only";
            findChild(setup, "connectInternetAccount").activated();
            mockClient.internetAccountConnected(false, "smtp_setup_failed");
            const link = findChild(setup, "accountFailureDetailsLink");
            const panel = findChild(setup, "accountFailureDetailsPanel");
            verify(link.visible);
            verify(!panel.open);
            link.forceActiveFocus();
            keyClick(Qt.Key_Return);
            tryVerify(() => panel.visible);
            compare(panel.label, "Connection details");
            verify(findChild(panel, "accountFailureDescription").text.includes("outgoing mail server"));
            keyClick(Qt.Key_Escape);
            tryVerify(() => !panel.visible);
        }

        function test_passwordClearedOnSubmit_data() {
            return [{tag: "click", keyboard: false}, {tag: "enter", keyboard: true}];
        }

        function test_passwordClearedOnSubmit(row) {
            mockClient.attempts = 0;
            const submit = findChild(form, "connectInternetAccount");
            const password = findChild(form, "accountAppPassword");
            verify(!submit.enabled);
            compare(password.input.echoMode, TextInput.Password);
            findChild(form, "accountEmail").text = "mail@example.test";
            findChild(form, "accountIncomingServer").text = "imap.example.test:993";
            findChild(form, "accountOutgoingServer").text = "smtp.example.test:465";
            password.text = "fixture-only";
            verify(submit.enabled);
            if (row.keyboard) {
                password.focusIn();
                keyClick(Qt.Key_Return);
            } else {
                mouseClick(submit);
            }
            compare(mockClient.attempts, 1);
            compare(password.text, "");
            verify(!submit.enabled);
            mockClient.internetAccountConnected(false, "imap_setup_failed");
            verify(!form.submitting);
            verify(form.failure.length > 0);
        }
    }
}
