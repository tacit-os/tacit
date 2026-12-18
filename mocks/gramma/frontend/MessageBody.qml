import QtQuick
import Tacit.Kit as K

Item {
    id: body
    property bool animateExpansion: true
    property bool expanded: true
    property bool preparing: false
    readonly property real expandedHeight: content.height
    default property alias contents: content.data
    width: parent.width
    height: expanded ? content.height : 0
    visible: preparing || height > 0
    clip: true
    // Follow late layout changes as well as toggles, including changes during an animation.
    Behavior on height {
        enabled: body.animateExpansion
        NumberAnimation {
            duration: K.Kit.ms(body.expanded ? K.Kit.motion("arriveSmall").ms : K.Kit.motion("leave").ms)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: body.expanded ? K.Kit.motion("arriveSmall").curve : K.Kit.motion("leave").curve
        }
    }
    Column {
        id: content
        width: parent.width
        spacing: 0
    }
}
