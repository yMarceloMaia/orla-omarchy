import QtQuick

Canvas {
    required property bool vertical
    required property bool leftEdge
    property bool topEdge: false
    required property real contentLength

    required property var colors
    required property bool horizontal

    onColorsChanged: requestPaint()
    onHorizontalChanged: requestPaint()
    onContentLengthChanged: requestPaint()
    onVerticalChanged: requestPaint()
    onLeftEdgeChanged: requestPaint()
    onTopEdgeChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.clearRect(0, 0, width, height);
        const length = vertical ? height : width;
        const depth = vertical ? width : height;
        if (vertical) {
            ctx.translate(leftEdge ? width : 0, leftEdge ? 0 : height);
            ctx.rotate(leftEdge ? Math.PI / 2 : -Math.PI / 2);
        } else if (topEdge) {
            ctx.translate(0, height);
            ctx.scale(1, -1);
        }

        // Draw from the screen edge inward, keeping the flat top over the icons.
        const base = depth * 0.88;
        const inset = Math.max(0, (length - contentLength) / 2);
        const flare = Math.min(base * 1.35, inset);
        ctx.beginPath();
        ctx.moveTo(0, depth);
        ctx.lineTo(0, base);
        ctx.lineTo(inset - flare, base);
        ctx.bezierCurveTo(inset - flare * 0.12, base, inset - flare * 0.48, 0, inset, 0);
        ctx.lineTo(length - inset, 0);
        ctx.bezierCurveTo(length - inset + flare * 0.48, 0, length - inset + flare * 0.12, base, length - inset + flare, base);
        ctx.lineTo(length, base);
        ctx.lineTo(length, depth);
        ctx.closePath();
        // Map the bar's screen-space gradient into the rotated canvas.
        const along = vertical && !horizontal;
        const reverse = vertical ? (along ? !leftEdge : leftEdge) : topEdge;
        const fill = along ? ctx.createLinearGradient(0, 0, length, 0)
                           : ctx.createLinearGradient(0, 0, 0, depth);
        for (let i = 0; i < colors.length; ++i)
            fill.addColorStop(i / (colors.length - 1), colors[reverse ? colors.length - 1 - i : i]);
        ctx.fillStyle = fill;
        ctx.fill();
    }
}
