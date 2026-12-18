import QtQuick
import QtTest
import Tacit.Kit as K
import ".." as Mail
import "fixtures/mailbox.js" as Fixture
import "../mail-store.js" as Store

Item {
    width: 1720; height: 972
    QtObject { id: clientProbe }
    Mail.WorkspaceSession { id: session; reduceAction: Fixture.reduce; queryRows: Fixture.results }
    Mail.Workspace { id: workspace; anchors.fill: parent; controller: session }
    TestCase {
        name: "HtmlCacheProbeVisibility"
        when: windowShown
        function test_localImageProbeDoesNotHideHtmlBody() {
            K.Kit.reducedMotion = true;
            const data = Fixture.initial("read");
            Store.find(data, "studio").bodyHtml = '<p>Cached HTML body remains visible.</p>'
                + '<img src="https://images.example.invalid/blocked">';
            session.data = data;
            session.act("select", {id: "studio"});
            tryVerify(() => findChild(workspace, "liteHtmlDocument")?.layoutRevision > 0);
            const browser = findChild(workspace, "liteHtmlDocument");
            const surface = findChild(workspace, "htmlSurface-studio");
            const presentation = findChild(workspace, "htmlPresentation-studio");
            const progress = findChild(workspace, "htmlLoadProgress");
            surface.lease.documentData = Object.assign({}, surface.lease.documentData, {client: clientProbe});
            tryVerify(() => browser.probingImages);
            const revision = browser.layoutRevision;
            verify(surface.item.displayReady);
            compare(browser.originImageCount, 0);
            verify(!progress.visible, "Local checks must not show remote-download progress");
            compare(surface.opacity, 1);
            verify(presentation.height > 0);
            tryVerify(() => !browser.probingImages);
            compare(surface.opacity, 1);
            compare(browser.layoutRevision, revision);
        }
    }
}
