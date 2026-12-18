import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    width: 1720; height: 972
    QtObject {
        id: clientProbe
        signal imagePoliciesChanged()
        signal messageImagesAllowed(string id, bool ok)
    }
    Mail.WorkspaceSession { id: session; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }
    TestCase {
        name: "ImagePromptState"
        when: windowShown
        function test_promptUsesFreshManifestBeforeLocalProbesFinish_data() {
            return [{tag: "missing", cached: false, allowed: false, prompt: true},
                {tag: "cached", cached: true, allowed: false, prompt: false},
                {tag: "automatic", cached: false, allowed: true, prompt: false}];
        }
        function test_promptUsesFreshManifestBeforeLocalProbesFinish(row) {
            K.Kit.reducedMotion = true;
            session.htmlCache.invalidate();
            const data = Fixture.initial("read");
            const kind = row.allowed ? "allow-slow" : row.cached ? "cached" : "blocked";
            const url = "https://images.example.invalid/" + kind;
            Store.find(data, "studio").bodyHtml = '<p>Local HTML body</p><img src="' + url + '">';
            session.data = data;
            session.act("select", {id: "studio"});
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
            const document = findChild(workspace, "liteHtmlDocument");
            const surface = findChild(workspace, "htmlSurface-studio");
            const button = findChild(workspace, "loadImages-studio");
            surface.lease.documentData = Object.assign({}, surface.lease.documentData, {client: clientProbe});
            tryVerify(() => document.probingImages || document.loadingOriginImages
                || document.resolvedImageUrls.includes(url));
            if (document.probingImages) verify(!button.visible);
            tryVerify(() => !document.probingImages);
            tryCompare(button, "visible", row.prompt);
            if (row.allowed) {
                tryVerify(() => document.loadingOriginImages || document.resolvedImageUrls.includes(url));
                clientProbe.imagePoliciesChanged();
                tryVerify(() => document.resolvedImageUrls.includes(url));
                compare(document.finishedOriginImages, 1);
            }
            tryCompare(surface, "opacity", 1);
            compare(findChild(surface.item, "liteHtmlDocument"), document);
        }
    }
}
