import QtQuick

Canvas {
    id: shelf

    required property bool vertical
    required property bool leftEdge
    property bool topEdge: false
    required property color rearColor
    required property color frontColor
    required property color edgeColor
    required property color faceColor
    required property bool neon
    // A thin glow, for a light shelf.
    property bool light: false
    required property real depth
    property real rounding: 0
    property bool raisedEdge: false
    renderStrategy: Canvas.Cooperative

    onRearColorChanged: requestPaint()
    onFrontColorChanged: requestPaint()
    onEdgeColorChanged: requestPaint()
    onFaceColorChanged: requestPaint()
    onNeonChanged: requestPaint()
    onLightChanged: requestPaint()
    onDepthChanged: requestPaint()
    onRoundingChanged: requestPaint()
    onRaisedEdgeChanged: requestPaint()
    onVerticalChanged: requestPaint()
    onLeftEdgeChanged: requestPaint()
    onTopEdgeChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onVisibleChanged: if (visible)
        requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.clearRect(0, 0, width, height);
        const length = vertical ? height : width;
        const thickness = vertical ? width : height;
        if (length < 48 || thickness < depth + 5)
            return;
        if (vertical) {
            if (leftEdge)
                ctx.transform(0, 1, -1, 0, width, 0);
            else
                ctx.transform(0, -1, 1, 0, 0, height);
        } else if (topEdge) {
            ctx.transform(1, 0, 0, -1, 0, height);
        }

        const inset = Math.min(25, length * 0.09);
        const rear = thickness - depth - 4;
        const front = thickness - 6;
        const corner = Math.max(0, Math.min(rounding, 36)) * depth * 0.48 / 36;
        function plane(offset) {
            const points = [[inset + 3, rear + offset], [length - inset - 3, rear + offset],
                            [length - 4, front + offset], [4, front + offset]];
            function toward(from, to) {
                const dx = to[0] - from[0], dy = to[1] - from[1];
                const fraction = Math.min(0.5, corner / Math.hypot(dx, dy));
                return [from[0] + dx * fraction, from[1] + dy * fraction];
            }
            ctx.beginPath();
            for (let i = 0; i < points.length; i++) {
                const vertex = points[i];
                const start = toward(vertex, points[(i + 3) % 4]);
                const end = toward(vertex, points[(i + 1) % 4]);
                if (i === 0)
                    ctx.moveTo(start[0], start[1]);
                else
                    ctx.lineTo(start[0], start[1]);
                ctx.quadraticCurveTo(vertex[0], vertex[1], end[0], end[1]);
            }
            ctx.closePath();
        }

        if (!raisedEdge) {
            plane(5);
            ctx.fillStyle = "#28000000";
            ctx.fill();
        }
        plane(raisedEdge ? 6 : 3);
        ctx.fillStyle = raisedEdge ? Qt.darker(faceColor, 1.25) : faceColor;
        ctx.fill();

        const finishGradient = ctx.createLinearGradient(0, rear, 0, front);
        finishGradient.addColorStop(0, rearColor);
        finishGradient.addColorStop(1, frontColor);
        plane(0);
        ctx.fillStyle = finishGradient;
        ctx.fill();
        if (neon) {
            ctx.lineJoin = "round";
            for (const [width, opacity] of light ? [[3, 0.25]] : [[12, 0.065], [8, 0.12], [4, 0.24]]) {
                ctx.lineWidth = width;
                ctx.strokeStyle = Qt.alpha(edgeColor, opacity);
                ctx.stroke();
            }
        }
        ctx.lineWidth = 1;
        ctx.strokeStyle = edgeColor;
        ctx.stroke();

        ctx.beginPath();
        ctx.moveTo(7 + corner, front - 1);
        ctx.lineTo(length - 7 - corner, front - 1);
        ctx.strokeStyle = Qt.alpha(edgeColor, 0.6);
        ctx.stroke();
    }
}
