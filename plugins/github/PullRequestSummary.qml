import QtQuick
import QtQuick.Layouts

RowLayout {
    id: summary
    required property var pr
    required property var paletteSource
    property bool pending: false
    property bool expanded: false
    readonly property color ink: paletteSource.ink
    readonly property color muted: paletteSource.muted
    readonly property color danger: paletteSource.light ? "#aa3036" : "#ff9994"
    readonly property color success: paletteSource.tone
    readonly property bool blocked: pr.conflict || pr.decision === "CHANGES_REQUESTED"
    readonly property color statusColor: blocked ? danger : pr.draft ? muted : success
    readonly property string branch: pr.head && pr.base ? pr.head + " → " + pr.base : ""
    readonly property string review: {
        const parts = []
        if (pr.draft) parts.push("Draft")
        if (pr.conflict) parts.push("Conflict")
        const decision = ({APPROVED:"Approved", CHANGES_REQUESTED:"Changes requested", REVIEW_REQUIRED:"Review required"})[pr.decision]
        if (decision) parts.push(decision)
        if (pr.unresolved) parts.push(pr.unresolved + (pr.moreThreads ? "+" : "") + " unresolved")
        return parts.join("  ·  ")
    }
    spacing: 9
    Canvas {
        Layout.alignment: Qt.AlignTop
        Layout.topMargin: 2
        implicitWidth: 16
        implicitHeight: 16
        property color stroke: summary.statusColor
        onStrokeChanged: requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.clearRect(0,0,16,16)
            c.lineWidth = 1.6
            c.strokeStyle = stroke
            for (const [x,y] of [[3,3],[3,13],[13,13]]) {
                c.beginPath()
                c.arc(x,y,2,0,Math.PI*2)
                c.stroke()
            }
            c.beginPath()
            c.moveTo(3,5); c.lineTo(3,11)
            c.moveTo(13,11); c.lineTo(13,6); c.quadraticCurveTo(13,3,10,3); c.lineTo(8,3)
            c.moveTo(10,1); c.lineTo(8,3); c.lineTo(10,5)
            c.stroke()
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        Text {
            Layout.fillWidth: true
            text: summary.pr.title || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: summary.expanded ? 4 : 2
            elide: Text.ElideRight
            color: summary.ink
            font.pixelSize: summary.expanded ? 16 : 14
            font.weight: Font.DemiBold
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: summary.pr.repo + "  #" + summary.pr.number
                textFormat: Text.PlainText
                color: Qt.alpha(summary.ink, 0.8)
                elide: Text.ElideMiddle
                font.pixelSize: 12
            }
            Text {
                visible: summary.pr.comments > 0
                text: summary.pr.comments + (summary.pr.comments === 1 ? " comment" : " comments")
                color: summary.pending ? summary.paletteSource.accent : summary.muted
                font.pixelSize: 11
                font.bold: summary.pending
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: summary.branch
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                color: summary.muted
                font.pixelSize: 11
            }
            Text { visible: summary.width > 340; text: summary.pr.files + (summary.pr.files === 1 ? " file" : " files"); color: summary.muted; font.pixelSize: 11 }
            Text { text: "+" + summary.pr.additions; color: summary.success; font.pixelSize: 11 }
            Text { text: "−" + summary.pr.deletions; color: summary.danger; font.pixelSize: 11 }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: summary.review || "Open"
                color: summary.blocked ? summary.danger : summary.pr.decision === "APPROVED" ? summary.success : summary.muted
                font.pixelSize: 12
                elide: Text.ElideRight
            }
            Rectangle {
                implicitWidth: 7; implicitHeight: 7; radius: 4
                color: ({SUCCESS:summary.success, FAILURE:summary.danger, ERROR:summary.danger, PENDING:"#d3a546", EXPECTED:"#d3a546"})[summary.pr.checks] || summary.muted
            }
            Text {
                text: ({SUCCESS:"Passed", FAILURE:"Failed", ERROR:"Error", PENDING:"Pending", EXPECTED:"Waiting"})[summary.pr.checks] || "No checks"
                color: summary.muted
                font.pixelSize: 11
            }
        }
    }
}
