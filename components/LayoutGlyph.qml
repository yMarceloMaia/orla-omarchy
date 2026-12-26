import QtQuick

// A miniature of one dock layout along the bottom of a screen: its outline and where the icons sit.
Canvas {
    id: glyph
    required property string layout
    required property color ink
    implicitWidth: 72
    implicitHeight: 38
    onLayoutChanged: requestPaint()
    onInkChanged: requestPaint()
    onPaint: {
        const c = getContext("2d");
        c.reset();
        c.scale(width / 72, height / 38);
        const surface = Qt.alpha(ink, 0.26), icon = Qt.alpha(ink, 0.9);
        const box = (x, y, w, h, r, fill) => {
            c.beginPath();
            c.roundedRect(x, y, w, h, r, r);
            c.fillStyle = fill;
            c.fill();
        };
        const shape = (...steps) => {
            c.beginPath();
            steps.forEach((p, i) => i === 0 ? c.moveTo(...p) : p.length === 2 ? c.lineTo(...p) : c.bezierCurveTo(...p));
            c.closePath();
            c.fillStyle = surface;
            c.fill();
        };
        let icons = [20, 28, 36, 44], y = 23, size = 7;
        switch (layout) {
        case "islands":
            icons = [16, 27, 38, 49];
            for (const x of icons)
                box(x - 2, 20, 11, 13, 3, surface);
            break;
        case "segments":
            icons = [13, 22, 31, 50];
            box(9, 19, 33, 15, 5, surface);
            box(46, 19, 15, 15, 5, surface);
            break;
        case "shelf":
            y = 19;
            shape([19, 24], [53, 24], [60, 33], [12, 33]);
            box(12, 33, 48, 2, 0, Qt.alpha(ink, 0.45));
            break;
        case "notch":
            y = 25;
            shape([0, 38], [0, 36], [9, 36, 9, 20, 17, 20], [55, 20], [63, 20, 63, 36, 72, 36], [72, 38]);
            break;
        case "omarchy":
            y = 27;
            box(0, 23, 72, 15, 0, surface);
            break;
        case "slim":
            y = 31;
            size = 4;
            box(0, 28, 72, 10, 0, surface);
            break;
        default:
            box(15, 19, 42, 15, 5, surface);
        }
        for (const x of icons)
            box(x, y, size, size, size / 3.5, icon);
    }
}
