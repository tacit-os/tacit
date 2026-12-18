.pragma library

function display(value) {
    switch (value) {
    case "Inbox": return qsTranslate("MailLabels", "Inbox");
    case "Starred": return qsTranslate("MailLabels", "Starred");
    case "Drafts": return qsTranslate("MailLabels", "Drafts");
    case "Outbox": return qsTranslate("MailLabels", "Outbox");
    case "Sent": return qsTranslate("MailLabels", "Sent");
    case "Archive": return qsTranslate("MailLabels", "Archive");
    case "Spam": return qsTranslate("MailLabels", "Spam");
    case "Trash": return qsTranslate("MailLabels", "Trash");
    case "On": return qsTranslate("MailLabels", "On");
    case "Off": return qsTranslate("MailLabels", "Off");
    case "All accounts": return qsTranslate("MailLabels", "All accounts");
    case "Ask first": return qsTranslate("MailLabels", "Ask first");
    case "Never": return qsTranslate("MailLabels", "Never");
    case "Always": return qsTranslate("MailLabels", "Always");
    case "From people only": return qsTranslate("MailLabels", "From people only");
    case "All new mail": return qsTranslate("MailLabels", "All new mail");
    case "Today": return qsTranslate("MailLabels", "Today");
    case "Yesterday": return qsTranslate("MailLabels", "Yesterday");
    case "Your agent": return qsTranslate("MailLabels", "Your agent");
    case "You": return qsTranslate("MailLabels", "You");
    case "Not sent": return qsTranslate("MailLabels", "Not sent");
    case "Star removed": return qsTranslate("MailLabels", "Star removed");
    case "Marked unread": return qsTranslate("MailLabels", "Marked unread");
    case "Marked read": return qsTranslate("MailLabels", "Marked read");
    case "Undone": return qsTranslate("MailLabels", "Undone");
    case "Draft kept. Nothing was sent.": return qsTranslate("MailLabels", "Draft kept. Nothing was sent.");
    case "Draft moved to Trash": return qsTranslate("MailLabels", "Draft moved to Trash");
    case "This account is outside your agent’s allowed mail. Change it in Settings.": return qsTranslate("MailLabels", "This account is outside your agent’s allowed mail. Change it in Settings.");
    default: return value;
    }
}

// The words mail-store.js says times in, in the language of the translation: "yesterday at 18:10", "Mon at 08:00".
// The day and month names come from the language the app is shown in, as the mail list's dates do, so they match the
// words around them.
function timeWords() {
    const tr = text => qsTranslate("MailTimes", text);
    const locale = Qt.locale(Qt.uiLanguage || "en");
    return {
        tr: tr,
        weekday: date => locale.toString(date, tr("ddd")),
        date: date => locale.toString(date, tr("d MMM"))
    };
}
