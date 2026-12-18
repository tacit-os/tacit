.pragma library

const providers = {
    "Gmail": {domains: ["gmail.com", "googlemail.com"], imap: "imap.gmail.com:993", smtp: "smtp.gmail.com:465", appPassword: true},
    "Yahoo": {domains: ["yahoo.com", "ymail.com", "rocketmail.com"], imap: "imap.mail.yahoo.com:993", smtp: "smtp.mail.yahoo.com:465", appPassword: true},
    "AOL": {domains: ["aol.com"], imap: "imap.aol.com:993", smtp: "smtp.aol.com:465", appPassword: true},
    "iCloud": {domains: ["icloud.com", "me.com", "mac.com"], imap: "imap.mail.me.com:993", smtp: "smtp.mail.me.com:587", appPassword: true},
    "GMX": {domains: ["gmx.de", "gmx.net"], imap: "imap.gmx.net:993", smtp: "mail.gmx.net:465", enableAccess: true},
    "WEB.DE": {domains: ["web.de"], imap: "imap.web.de:993", smtp: "smtp.web.de:465", enableAccess: true},
    "Fastmail": {domains: ["fastmail.com", "fastmail.fm"], imap: "imap.fastmail.com:993", smtp: "smtp.fastmail.com:465", appPassword: true},
    "Posteo": {domains: ["posteo.de", "posteo.net", "posteo.org"], imap: "posteo.de:993", smtp: "posteo.de:465"},
    "mailbox.org": {domains: ["mailbox.org"], imap: "imap.mailbox.org:993", smtp: "smtp.mailbox.org:465"},
    "Proton Mail Bridge": {domains: [], imap: "127.0.0.1:1143", smtp: "127.0.0.1:1025", bridge: true}
};

function accountChoices() {
    return ["Google", ...Object.keys(providers).filter(name => name !== "Gmail"), "Another provider"];
}

function settings(name, address) {
    if (Object.prototype.hasOwnProperty.call(providers, name))
        return providers[name];
    const domain = address.slice(address.lastIndexOf("@") + 1).toLowerCase();
    return Object.values(providers).find(provider => provider.domains.includes(domain)) ?? null;
}

// The provider's name for an address on one of its domains; empty for any other.
function nameFor(address) {
    const domain = String(address ?? "").slice(String(address ?? "").lastIndexOf("@") + 1).toLowerCase();
    return Object.keys(providers).find(name => providers[name].domains.includes(domain)) ?? "";
}
