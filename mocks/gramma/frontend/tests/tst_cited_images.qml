import QtQuick
import QtTest
import ".." as Mail

Item {
    id: fixture
    width: 640; height: 480
    QtObject {
        id: client
        signal imagePoliciesChanged()
        signal messageImagesAllowed(string id, bool ok)
    }
    Component {
        id: documentComponent
        Mail.LiteHtmlView {
            width: fixture.width
            documentData: ({client, messageId: "cited-images"})
        }
    }
    TestCase {
        name: "CitedImages"
        when: windowShown
        readonly property string base: "https://images.example.invalid/"
        readonly property string pixel: "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"

        function test_alwaysPermissionDoesNotFlashPrompt_data() {
            return [{tag: "always", asset: "allow-fast", prompt: false},
                {tag: "cached", asset: "cached", prompt: false},
                {tag: "ask", asset: "blocked", prompt: true}];
        }
        function test_alwaysPermissionDoesNotFlashPrompt(row) {
            const url = base + row.asset;
            const view = createTemporaryObject(documentComponent, fixture, {html: '<p>New body</p><img src="' + url + '">'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            if (row.asset !== "cached")
                verify(!view.hasExternalImages, "Do not offer consent while the cache probe is still pending");
            if (!row.prompt)
                tryVerify(() => document.resolvedImageUrls.includes(url));
            tryCompare(view, "hasExternalImages", row.prompt);
            if (row.asset === "cached") compare(view.imageCount, 0);
            if (row.asset === "allow-fast") compare(view.imageCount, 1);
        }
        function test_brokenOriginDoesNotRetryIndefinitely() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<p>New body</p><img src="' + base + 'allow-broken">'});
            tryCompare(view, "finishedImages", 1);
            verify(!view.hasExternalImages);
            tryVerify(() => !view.loading);
            wait(500);
            compare(view.finishedImages, 1);
            compare(view.imageCount, 1);
        }
        function test_permissionRefreshDoesNotRestartCurrentDownload() {
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<p>New body</p><img src="' + base + 'allow-slow">'});
            tryVerify(() => view.loading && view.imageCount === 1);
            client.imagePoliciesChanged();
            tryCompare(view, "finishedImages", 1);
            compare(view.imageCount, 1);
            tryVerify(() => !view.loading);
            verify(!view.hasExternalImages);
        }
        function test_revealedCitedImageIsRegistered() {
            const url = base + "cached";
            const view = createTemporaryObject(documentComponent, fixture,
                {html: '<p>New body</p><div data-tacit-quoted-history hidden><img src="' + url + '"></div>'});
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            const collapsed = document.documentHeight;
            view.quotedHistoryExpanded = true;
            tryVerify(() => document.resolvedImageUrls.includes(url));
            tryVerify(() => document.documentHeight > collapsed);
            compare(findChild(view, "liteHtmlDocument"), document);
        }
        function test_revealedBackgroundUsesCachedImageWithoutReplacingView() {
            const url = base + "cited-background";
            const view = createTemporaryObject(documentComponent, fixture, {
                html: "<style>.asset{width:30px;height:30px;background-image:url('" + url + "')}</style>"
                    + "<p>New body</p><div data-tacit-quoted-history hidden><div class='asset'></div></div>",
                documentData: {client, messageId: "cited-images", sources: [{url, source: pixel}]}
            });
            tryVerify(() => view.ready);
            const document = findChild(view, "liteHtmlDocument");
            view.quotedHistoryExpanded = true;
            tryVerify(() => document.resolvedImageUrls.includes(url));
            verify(!view.hasExternalImages);
            compare(findChild(view, "liteHtmlDocument"), document);
        }
    }
}
