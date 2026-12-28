import QtQuick

// Small line icons drawn on a 16-unit grid, so the panel does not depend on an icon font.
Canvas {
    id: icon
    required property string name
    property color color: "white"
    property real stroke: 1.5
    implicitWidth: 16
    implicitHeight: 16
    antialiasing: true
    onNameChanged: requestPaint()
    onColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
        const c = getContext("2d");
        c.reset();
        c.scale(width / 16, height / 16);
        c.strokeStyle = color;
        c.fillStyle = color;
        c.lineWidth = stroke;
        c.lineCap = "round";
        c.lineJoin = "round";
        c.beginPath();
        switch (name) {
        case "eye":
        case "eye-off":
            c.moveTo(1, 8);
            c.bezierCurveTo(5, 1.5, 11, 1.5, 15, 8);
            c.bezierCurveTo(11, 14.5, 5, 14.5, 1, 8);
            c.moveTo(10, 8);
            c.arc(8, 8, 2, 0, 2 * Math.PI);
            if (name === "eye-off") {
                c.moveTo(2, 2);
                c.lineTo(14, 14);
            }
            c.stroke();
            return;
        case "play":
            c.moveTo(5, 3.2);
            c.lineTo(12.6, 8);
            c.lineTo(5, 12.8);
            c.closePath();
            c.fill();
            return;
        case "stop":
            c.roundedRect(4, 4, 8, 8, 1.6, 1.6);
            c.fill();
            return;
        case "restart":
            c.arc(8, 8.4, 4.6, Math.PI * 0.2, Math.PI * 1.72, false);
            c.stroke();
            c.beginPath();
            c.moveTo(11.9, 2.3);
            c.lineTo(11.7, 5.1);
            c.lineTo(8.9, 4.9);
            c.stroke();
            return;
        case "terminal":
            c.roundedRect(2, 3, 12, 10, 2, 2);
            c.stroke();
            c.beginPath();
            c.moveTo(4.8, 6.4);
            c.lineTo(6.8, 8.2);
            c.lineTo(4.8, 10);
            c.moveTo(8.4, 10.2);
            c.lineTo(11.2, 10.2);
            c.stroke();
            return;
        case "logs":
            c.moveTo(3, 4.5);
            c.lineTo(13, 4.5);
            c.moveTo(3, 8);
            c.lineTo(13, 8);
            c.moveTo(3, 11.5);
            c.lineTo(9, 11.5);
            c.stroke();
            return;
        case "pin":
        case "pinned": {
            for (let i = 0; i < 10; i++) {
                const r = i % 2 ? 2.6 : 5.6;
                const a = -Math.PI / 2 + i * Math.PI / 5;
                const x = 8 + r * Math.cos(a), y = 8.6 + r * Math.sin(a);
                if (i)
                    c.lineTo(x, y);
                else
                    c.moveTo(x, y);
            }
            c.closePath();
            if (name === "pinned")
                c.fill();
            else
                c.stroke();
            return;
        }
        case "edit":
            c.moveTo(3.5, 12.5);
            c.lineTo(4.2, 9.6);
            c.lineTo(10.6, 3.2);
            c.lineTo(12.8, 5.4);
            c.lineTo(6.4, 11.8);
            c.closePath();
            c.stroke();
            return;
        case "trash":
            c.moveTo(3, 4.6);
            c.lineTo(13, 4.6);
            c.moveTo(6.3, 4.4);
            c.lineTo(6.8, 2.8);
            c.lineTo(9.2, 2.8);
            c.lineTo(9.7, 4.4);
            c.moveTo(4.4, 4.8);
            c.lineTo(5.2, 13.2);
            c.lineTo(10.8, 13.2);
            c.lineTo(11.6, 4.8);
            c.stroke();
            return;
        case "more":
            for (const x of [3.5, 8, 12.5]) {
                c.beginPath();
                c.arc(x, 8, 1.25, 0, Math.PI * 2);
                c.fill();
            }
            return;
        case "chevron":
            c.moveTo(6, 3.6);
            c.lineTo(10.4, 8);
            c.lineTo(6, 12.4);
            c.stroke();
            return;
        case "sliders":
            c.moveTo(2.5, 4.5);
            c.lineTo(13.5, 4.5);
            c.moveTo(2.5, 8);
            c.lineTo(13.5, 8);
            c.moveTo(2.5, 11.5);
            c.lineTo(13.5, 11.5);
            c.stroke();
            for (const [x, y] of [[10.5, 4.5], [5.5, 8], [9, 11.5]]) {
                c.beginPath();
                c.arc(x, y, 1.8, 0, Math.PI * 2);
                c.fillStyle = color;
                c.fill();
            }
            return;
        case "copy":
            c.roundedRect(5.4, 5.4, 8, 8, 1.6, 1.6);
            c.moveTo(3, 10.4);
            c.lineTo(3, 4.2);
            c.quadraticCurveTo(3, 3, 4.2, 3);
            c.lineTo(10.4, 3);
            c.stroke();
            return;
        case "external":
            c.moveTo(9, 3);
            c.lineTo(13, 3);
            c.lineTo(13, 7);
            c.moveTo(13, 3);
            c.lineTo(7.6, 8.4);
            c.moveTo(11.4, 9.6);
            c.lineTo(11.4, 13);
            c.lineTo(3, 13);
            c.lineTo(3, 4.6);
            c.lineTo(6.4, 4.6);
            c.stroke();
            return;
        case "health":
            c.moveTo(2, 8.6);
            c.lineTo(5, 8.6);
            c.lineTo(6.8, 4.4);
            c.lineTo(9.2, 12.4);
            c.lineTo(11, 8.6);
            c.lineTo(14, 8.6);
            c.stroke();
            return;
        case "clock":
            c.arc(8, 8, 5.6, 0, Math.PI * 2);
            c.moveTo(8, 4.8);
            c.lineTo(8, 8);
            c.lineTo(10.4, 9.6);
            c.stroke();
            return;
        case "calendar":
            c.roundedRect(2.4, 3.4, 11.2, 10.2, 2, 2);
            c.moveTo(2.4, 6.8);
            c.lineTo(13.6, 6.8);
            c.moveTo(5.4, 2);
            c.lineTo(5.4, 4.4);
            c.moveTo(10.6, 2);
            c.lineTo(10.6, 4.4);
            c.stroke();
            return;
        case "scissors":
            c.arc(4, 4.2, 1.9, 0, Math.PI * 2);
            c.moveTo(5.9, 11.8);
            c.arc(4, 11.8, 1.9, 0, Math.PI * 2);
            c.moveTo(5.5, 5.4);
            c.lineTo(13.6, 11.6);
            c.moveTo(5.5, 10.6);
            c.lineTo(13.6, 4.4);
            c.stroke();
            return;
        case "link":
            c.moveTo(6.6, 11.2);
            c.lineTo(4.9, 11.2);
            c.arc(4.9, 8, 3.2, Math.PI / 2, Math.PI * 1.5);
            c.lineTo(6.6, 4.8);
            c.moveTo(9.4, 4.8);
            c.lineTo(11.1, 4.8);
            c.arc(11.1, 8, 3.2, -Math.PI / 2, Math.PI / 2);
            c.lineTo(9.4, 11.2);
            c.moveTo(5.8, 8);
            c.lineTo(10.2, 8);
            c.stroke();
            return;
        case "dock":
            c.roundedRect(1.8, 2.6, 12.4, 10.8, 2, 2);
            c.moveTo(5, 10.6);
            c.lineTo(11, 10.6);
            c.stroke();
            return;
        case "drop":
            c.moveTo(8, 1.8);
            c.bezierCurveTo(10.6, 5, 12.6, 7.2, 12.6, 9.8);
            c.bezierCurveTo(12.6, 12.4, 10.6, 14.2, 8, 14.2);
            c.bezierCurveTo(5.4, 14.2, 3.4, 12.4, 3.4, 9.8);
            c.bezierCurveTo(3.4, 7.2, 5.4, 5, 8, 1.8);
            c.stroke();
            return;
        case "grid":
            for (const x of [2.6, 9])
                for (const y of [2.6, 9])
                    c.roundedRect(x, y, 4.4, 4.4, 1.2, 1.2);
            c.stroke();
            return;
        case "check":
            c.moveTo(3.4, 8.4);
            c.lineTo(6.6, 11.4);
            c.lineTo(12.6, 4.8);
            c.stroke();
            return;
        case "back":
            c.moveTo(10, 3.6);
            c.lineTo(5.6, 8);
            c.lineTo(10, 12.4);
            c.stroke();
            return;
        case "chevron-down":
            c.moveTo(3.6, 6);
            c.lineTo(8, 10.4);
            c.lineTo(12.4, 6);
            c.stroke();
            return;
        case "search":
            c.arc(7, 7, 4.2, 0, Math.PI * 2);
            c.moveTo(10.2, 10.2);
            c.lineTo(13.4, 13.4);
            c.stroke();
            return;
        case "folder":
            c.moveTo(2.2, 4.4);
            c.lineTo(6.2, 4.4);
            c.lineTo(7.6, 5.8);
            c.lineTo(13.8, 5.8);
            c.lineTo(13.8, 12.6);
            c.lineTo(2.2, 12.6);
            c.closePath();
            c.stroke();
            return;
        case "plus":
            c.moveTo(8, 3);
            c.lineTo(8, 13);
            c.moveTo(3, 8);
            c.lineTo(13, 8);
            c.stroke();
            return;
        case "flag":
            c.moveTo(4, 14);
            c.lineTo(4, 2.6);
            c.lineTo(12.6, 2.6);
            c.lineTo(10.4, 5.6);
            c.lineTo(12.6, 8.6);
            c.lineTo(4, 8.6);
            c.stroke();
            return;
        case "comment":
            c.moveTo(3, 3.4);
            c.lineTo(13, 3.4);
            c.lineTo(13, 10.4);
            c.lineTo(7.4, 10.4);
            c.lineTo(4.6, 13);
            c.lineTo(4.6, 10.4);
            c.lineTo(3, 10.4);
            c.closePath();
            c.stroke();
            return;
        case "download":
        case "upload": {
            const down = name === "download";
            c.moveTo(8, 2.4);
            c.lineTo(8, 9.8);
            c.moveTo(4.8, down ? 6.8 : 5.4);
            c.lineTo(8, down ? 10 : 2.2);
            c.lineTo(11.2, down ? 6.8 : 5.4);
            c.moveTo(2.8, 10.6);
            c.lineTo(2.8, 13.4);
            c.lineTo(13.2, 13.4);
            c.lineTo(13.2, 10.6);
            c.stroke();
            return;
        }
        case "save":
            c.moveTo(4, 2.6);
            c.lineTo(12, 2.6);
            c.lineTo(12, 13.4);
            c.lineTo(8, 10.2);
            c.lineTo(4, 13.4);
            c.closePath();
            c.stroke();
            return;
        case "compare":
            c.roundedRect(2.2, 3, 4.6, 10, 1.2, 1.2);
            c.roundedRect(9.2, 3, 4.6, 10, 1.2, 1.2);
            c.stroke();
            return;
        case "globe":
            c.arc(8, 8, 5.8, 0, Math.PI * 2);
            c.moveTo(2.2, 8);
            c.lineTo(13.8, 8);
            c.moveTo(8, 2.2);
            c.bezierCurveTo(4.4, 5.4, 4.4, 10.6, 8, 13.8);
            c.bezierCurveTo(11.6, 10.6, 11.6, 5.4, 8, 2.2);
            c.stroke();
            return;
        case "close":
            c.moveTo(4.2, 4.2);
            c.lineTo(11.8, 11.8);
            c.moveTo(11.8, 4.2);
            c.lineTo(4.2, 11.8);
            c.stroke();
            return;
        }
    }
}
