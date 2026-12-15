import QtQuick

Loader {
    sourceComponent: Canvas {
        antialiasing: true
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const context = getContext("2d");
            const edge = Math.min(width, height);
            const arm = Math.min(12, Math.round(edge * 0.23));
            const stroke = Math.max(1.2, Math.min(2.5, edge / 15));
            const outline = stroke + 1.5;
            const left = outline / 2 + (edge >= 24 ? 1 : 0.25);
            const right = width - left;
            const bottom = height - left;

            context.reset();
            context.lineCap = "round";
            context.lineJoin = "round";
            context.beginPath();
            context.moveTo(left, bottom - arm);
            context.lineTo(left, bottom);
            context.lineTo(left + arm, bottom);
            context.moveTo(right - arm, bottom);
            context.lineTo(right, bottom);
            context.lineTo(right, bottom - arm);

            context.strokeStyle = "#35240f";
            context.lineWidth = outline;
            context.stroke();
            context.strokeStyle = "#ffd493";
            context.lineWidth = stroke;
            context.stroke();
        }
    }
}
