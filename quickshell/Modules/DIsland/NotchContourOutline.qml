pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import "../../Common/IslandGoodies.js" as Goodies

Item {
    id: root

    property string edge: "top"
    property real bodyWidth: 0
    property real bodyHeight: 0
    property real flareX: 0
    property real flareY: 0
    property real topLeftRadius: 0
    property real topRightRadius: 0
    property real bottomLeftRadius: 0
    property real bottomRightRadius: 0
    property color strokeColor: "transparent"
    property real strokeWidth: 1

    readonly property var contour: Goodies.notchContourSegments(root.edge, root.bodyWidth, root.bodyHeight, root.flareX, root.flareY, root.topLeftRadius, root.topRightRadius, root.bottomLeftRadius, root.bottomRightRadius)
    readonly property var segs: root.contour.segments
    readonly property real xOffset: root.contour.xOffset
    readonly property real yOffset: root.contour.yOffset

    function seg(index) {
        return index < root.segs.length ? root.segs[index] : null;
    }

    readonly property var s0: root.seg(0)
    readonly property var s1: root.seg(1)
    readonly property var s2: root.seg(2)
    readonly property var s3: root.seg(3)
    readonly property var s4: root.seg(4)
    readonly property var s5: root.seg(5)
    readonly property var s6: root.seg(6)

    width: Math.max(0, root.contour.boxWidth)
    height: Math.max(0, root.contour.boxHeight)
    visible: root.strokeWidth > 0 && root.strokeColor.a > 0 && root.segs.length > 0

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: "transparent"
            strokeColor: root.strokeColor
            strokeWidth: root.strokeWidth
            capStyle: ShapePath.FlatCap
            joinStyle: ShapePath.RoundJoin
            startX: root.contour.startX
            startY: root.contour.startY

            // Emit at most 7 segments numerically (flare, side, corner, far, corner, side, flare) with zero SVG string parsing.
            PathArc {
                id: a0
                readonly property bool isArc: root.s0?.type === "arc"
                x: isArc ? root.s0.x : root.contour.startX
                y: isArc ? root.s0.y : root.contour.startY
                radiusX: isArc ? root.s0.rx : 0
                radiusY: isArc ? root.s0.ry : 0
                direction: root.s0?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s0?.type === "line" ? root.s0.x : a0.x
                y: root.s0?.type === "line" ? root.s0.y : a0.y
            }
            PathArc {
                id: a1
                readonly property bool isArc: root.s1?.type === "arc"
                x: isArc ? root.s1.x : (root.s0 ? root.s0.x : root.contour.startX)
                y: isArc ? root.s1.y : (root.s0 ? root.s0.y : root.contour.startY)
                radiusX: isArc ? root.s1.rx : 0
                radiusY: isArc ? root.s1.ry : 0
                direction: root.s1?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s1?.type === "line" ? root.s1.x : a1.x
                y: root.s1?.type === "line" ? root.s1.y : a1.y
            }
            PathArc {
                id: a2
                readonly property bool isArc: root.s2?.type === "arc"
                x: isArc ? root.s2.x : (root.s1 ? root.s1.x : root.contour.startX)
                y: isArc ? root.s2.y : (root.s1 ? root.s1.y : root.contour.startY)
                radiusX: isArc ? root.s2.rx : 0
                radiusY: isArc ? root.s2.ry : 0
                direction: root.s2?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s2?.type === "line" ? root.s2.x : a2.x
                y: root.s2?.type === "line" ? root.s2.y : a2.y
            }
            PathArc {
                id: a3
                readonly property bool isArc: root.s3?.type === "arc"
                x: isArc ? root.s3.x : (root.s2 ? root.s2.x : root.contour.startX)
                y: isArc ? root.s3.y : (root.s2 ? root.s2.y : root.contour.startY)
                radiusX: isArc ? root.s3.rx : 0
                radiusY: isArc ? root.s3.ry : 0
                direction: root.s3?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s3?.type === "line" ? root.s3.x : a3.x
                y: root.s3?.type === "line" ? root.s3.y : a3.y
            }
            PathArc {
                id: a4
                readonly property bool isArc: root.s4?.type === "arc"
                x: isArc ? root.s4.x : (root.s3 ? root.s3.x : root.contour.startX)
                y: isArc ? root.s4.y : (root.s3 ? root.s3.y : root.contour.startY)
                radiusX: isArc ? root.s4.rx : 0
                radiusY: isArc ? root.s4.ry : 0
                direction: root.s4?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s4?.type === "line" ? root.s4.x : a4.x
                y: root.s4?.type === "line" ? root.s4.y : a4.y
            }
            PathArc {
                id: a5
                readonly property bool isArc: root.s5?.type === "arc"
                x: isArc ? root.s5.x : (root.s4 ? root.s4.x : root.contour.startX)
                y: isArc ? root.s5.y : (root.s4 ? root.s4.y : root.contour.startY)
                radiusX: isArc ? root.s5.rx : 0
                radiusY: isArc ? root.s5.ry : 0
                direction: root.s5?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s5?.type === "line" ? root.s5.x : a5.x
                y: root.s5?.type === "line" ? root.s5.y : a5.y
            }
            PathArc {
                id: a6
                readonly property bool isArc: root.s6?.type === "arc"
                x: isArc ? root.s6.x : (root.s5 ? root.s5.x : root.contour.startX)
                y: isArc ? root.s6.y : (root.s5 ? root.s5.y : root.contour.startY)
                radiusX: isArc ? root.s6.rx : 0
                radiusY: isArc ? root.s6.ry : 0
                direction: root.s6?.ccw ? PathArc.Counterclockwise : PathArc.Clockwise
            }
            PathLine {
                x: root.s6?.type === "line" ? root.s6.x : a6.x
                y: root.s6?.type === "line" ? root.s6.y : a6.y
            }
        }
    }
}
