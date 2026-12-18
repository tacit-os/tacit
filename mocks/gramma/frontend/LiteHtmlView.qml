import QtQuick
import Gramma.Html
import "mail-store.js" as MailStore
import Tacit.Kit as K

Item {
    id: view

    readonly property var slot: parent
    property var documentData: slot?.documentData ?? ({})
    readonly property Item scrollViewport: slot?.owner?.scrollViewport ?? null
    property string html: documentData.html ?? ""
    property string searchTerm: documentData.searchTerm ?? ""
    readonly property int searchMatchCount: document.searchMatchCount
    readonly property var t: K.Kit.tokens
    readonly property color quoteRuleColor: Qt.alpha(t.inkMain, t.wash.current + 0.04)
    property string backgroundMode: documentData.background ?? "none"
    readonly property string appliedBackground: document.fallbackBackground(html, backgroundMode, t.inkMain, t.overlay)
    readonly property real fallbackPadding: appliedBackground === "none" ? 0 : t.space.s
    readonly property bool ready: document.layoutRevision > 0
    readonly property bool loading: !ready || document.loadingOriginImages
    readonly property bool displayReady: ready && !document.loadingOriginImages
    readonly property bool imagePromptReady: ready
    readonly property bool hasExternalImages: document.hasMissingImages
    readonly property var resolvedImages: document.resolvedImageUrls
    readonly property var failedImages: document.failedImageUrls
    readonly property int imageCount: document.originImageCount
    readonly property int finishedImages: document.finishedOriginImages
    readonly property real progress: imageCount > 0 ? finishedImages / imageCount : (ready ? 1 : 0)
    readonly property real quotedHistoryToggleY: document.quoteToggleY
    readonly property bool quotedHistoryAnimating: quoteResize.running
    property bool quotedHistoryExpanded: documentData.historyExpanded ?? false
    Behavior on implicitHeight {
        enabled: view.ready && view.quotedHistoryToggleY > 0 && !K.Kit.reducedMotion
        NumberAnimation {
            id: quoteResize
            duration: K.Kit.ms(K.Kit.tokens.motion.arriveSmall.ms)
            easing.type: Easing.OutCubic
        }
    }
    implicitHeight: document.documentHeight

    // The pictures sent with the mail that the HTML shows in place; they have no chip, so their menu saves them.
    readonly property var pictures: (documentData.attachments ?? []).filter(file => file.inline && file.kind === "image")
    function pictureAt(x, y) {
        const source = document.imageAt(x, y);
        return source.startsWith("cid:") ? pictures.find(file => file.id === source.slice(4)) ?? null : null;
    }
    function openPictureMenu(files, x, y) {
        if (!files.length || !documentData.savePicture)
            return;
        pictureMenu.files = files;
        pictureMenu.openAt(document, x, y);
    }

    function scrollHorizontally(delta) {
        if (Number.isFinite(delta))
            horizontal.contentX = Math.max(0, Math.min(horizontal.contentWidth - horizontal.width,
                horizontal.contentX + delta));
    }

    Connections {
        target: view.documentData.client ?? null
        ignoreUnknownSignals: true
        function onImagePoliciesChanged() { document.retryImages(); }
        function onMessageImagesAllowed(id, ok) {
            if (ok && id === document.messageId)
                document.retryImages();
        }
    }

    Flickable {
        id: horizontal
        objectName: "htmlHorizontalViewport"
        anchors.fill: parent
        contentWidth: document.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        clip: true

        LiteHtmlItem {
            id: document
            objectName: view.visible ? "liteHtmlDocument" : ""
            width: Math.max(horizontal.width, documentWidth)
            height: documentHeight
            layoutWidth: Math.floor(horizontal.width)
            viewport: {
                let offset = 0;
                for (let item = view; item && item !== view.scrollViewport; item = item.parent)
                    offset += item.y;
                return Qt.rect(horizontal.contentX, view.scrollViewport ? -offset : 0,
                    horizontal.width, view.scrollViewport?.height ?? Math.min(720, height));
            }
            searchTerm: view.searchTerm
            messageId: view.documentData.messageId ?? ""
            daemonImages: !!view.documentData.client
            inlineSources: {
                const sources = Object.create(null);
                for (const file of view.documentData.attachments ?? [])
                    if (file.inline && file.inlineSource)
                        sources[file.id] = file.inlineSource;
                for (const image of view.documentData.sources ?? [])
                    sources[image.url] = image.source;
                return sources;
            }

            smartInkGround: view.documentData.smartInk
                ? view.t.windowGround : "transparent"
            smartDefaultInk: view.t.inkMeta
            smartInk: view.t.inkMain
            highlight: Qt.alpha(view.t.accent, 0.4)

            html: {
                const background = view.appliedBackground === "primary" ? view.t.inkMain
                    : view.appliedBackground === "overlay" ? view.t.overlay : "transparent";
                const rule = view.quoteRuleColor;
                const rgba = "rgba(" + Math.round(rule.r * 255) + "," + Math.round(rule.g * 255)
                    + "," + Math.round(rule.b * 255) + "," + rule.a + ")";
                const style = "<style>body{margin:0;color:" + (view.documentData.smartInk ? document.smartDefaultColor : view.t.inkMain)
                    + ";background:" + background + ";padding:" + view.fallbackPadding + "px;font:" + view.t.size.body + "px sans-serif}"
                    + "img{max-width:100%}a{color:" + view.t.accent + "}"
                    + "[data-tacit-quoted-history]{display:" + (view.quotedHistoryExpanded ? "block" : "none")
                    + " !important;padding-left:" + (view.documentData.quoteInset ?? view.t.space.m) + "px"
                    // As much room under the quote, to the end of its line, as above it from the start of its line.
                    + ";padding-bottom:" + Math.max(0, (view.documentData.quoteEndGap ?? 0) - view.fallbackPadding) + "px"
                    + "}[data-tacit-quoted-history] blockquote{margin-left:0;padding-left:" + view.t.space.m
                    + "px;border-left:1px solid " + rgba + "}"
                    + "[data-tacit-quoted-history]>blockquote{margin-left:0 !important;padding-left:0;border-left:0}</style>";
                const withQuoteToggle = view.html.replace(/<div data-tacit-quoted-history(?:="")? hidden>/,
                    '<div id="gramma-quote-toggle-slot" style="height:' + (view.t.height.action + view.t.space.m)
                    + 'px"></div><div data-tacit-quoted-history="">');
                return MailStore.withReaderStyles(withQuoteToggle, style);
            }
            onLinkRequested: link => Qt.openUrlExternally(link)
            Keys.onPressed: event => {
                if (event.matches(StandardKey.Copy)) {
                    document.copySelection();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) {
                    // The keyboard has no picture under it: offer every picture of the mail.
                    view.openPictureMenu(view.pictures, horizontal.contentX + view.t.space.m, view.t.space.m);
                    event.accepted = view.pictures.length > 0;
                }
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: point => {
                    const file = view.pictureAt(point.position.x, point.position.y);
                    if (file)
                        view.openPictureMenu([file], point.position.x, point.position.y);
                }
            }
        }
    }
    GrammaMenu {
        id: pictureMenu
        objectName: "pictureMenu"
        property var files: []
        items: files.length === 1 ? [{label: qsTr("Save picture")}]
            : files.map(file => ({label: qsTr("Save %1").arg(file.name)}))
        onPicked: index => view.documentData.savePicture(pictureMenu.files[index])
    }
}
