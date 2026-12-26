# Orla plugins · API v1

Official widgets live under `plugins/<name>/` in this repository. Personal and third-party plugins can live in separate repositories. Install a third-party plugin by placing its directory under `~/.config/orla/plugins/` with the manifest at the top of that directory. Enable it in **Dock settings → Widgets**. To remove it, disable it and delete its directory. Preferences live in `~/.config/orla/settings.json`.

## Minimal example

Create a folder called `clock` with these two files.

**manifest.json**

```json
{
  "apiVersion": 1,
  "id": "example.clock",
  "name": "Clock",
  "description": "The time in hours and minutes.",
  "widget": "Widget.qml"
}
```

`description` is optional. It shows under the name in **Dock settings → Widgets**, so keep it to one short sentence.

**Widget.qml**

```qml
import QtQuick

Rectangle {
    id: tile
    required property var host
    implicitWidth: label.implicitWidth + 16
    implicitHeight: host.edge
    radius: 8
    color: host.surface

    Text {
        id: label
        anchors.centerIn: parent
        color: tile.host.ink
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: label.text = Qt.formatTime(new Date(), "HH:mm")
    }
}
```

## Plugin contract

- Choose a stable ID made of lowercase letters and digits, with dots or hyphens between segments. Official IDs take precedence. Third-party plugins start disabled.
- Orla creates one widget per monitor and supplies the required `host` property. Use `implicitWidth` and `implicitHeight` to size the item. Set a `keepOpen` boolean while an interactive popup needs the dock to stay visible.
- The widget receives `host.background`, `host.surface`, `host.accent`, and `host.ink`. Use `host.edge` for the icon size. The host also exposes `extent`, `vertical`, `leftEdge`, `topEdge`, `screenWidth`, `screenHeight`, and `shown`.
- In the Segments layout `host.flatTiles` is true and the dock draws one capsule behind all widgets, with a hairline between them. Orla hides the `background` of a Control until it is hovered or `keepOpen` is set. Other items can drop their own fill while `host.flatTiles` is true. Expose `keepFace: true` if the background carries information.
- `host.session` holds the `clients`, `workspaces` and `monitors` the dock knows, and `host.monitor` is the monitor the widget is on. `host.appFor(client)` finds the desktop entry of a window. `host.command("workspace", "3")` switches workspace and `host.command("overview-focus", client.address)` goes to a window.
- `import "../../components"` gives a local widget Orla's own parts, such as `TileFace`, `DockPanel`, `IconButton` and `LineIcon`. Orla keeps `~/.config/orla/components` pointing at them. They can change between versions.
- In the Slim layout (`host.slim`), expose `slimText` to show a short text in place of the tile. Every widget can be dragged to the left, center or right there. To draw the widget yourself, set `ownsSlim: true` and use as much `implicitWidth` as you need, or `implicitHeight` on a side dock.
- List the ids of the bar widgets yours stands in for in `covers`, such as `["omarchy.workspaces"]`. The Slim dock then leaves Omarchy's own out.
- Use `host.panelRadius` for popup and panel backgrounds to follow the dock corner setting.
- Widgets with wider summaries can expose `dockExtraWidth` for the space they need beyond `host.preferredEdge`. Use only `host.edge` in width when `host.compact` is true. Calculate `dockExtraWidth` from the preferred layout independently of responsive compaction.
- Expose `ownsDockDrag: true` if the dock tile handles its own left-button drag. Orla adds a reorder grip along the top edge of that tile.
- Use `host.preference("key", defaultValue)` and `host.savePreference("key", value)`. Preference keys accept letters, digits, hyphens, and underscores. Preferences are scoped to the plugin ID.
- Set `"service": "Service.qml"` in the manifest to share data or polling across monitors. The service declares `required property var host` and runs once per enabled dock session. Widgets access it through `host.service`. Disabling the plugin unloads the service and widget instances.
- Entry paths are relative to the manifest. Plugin QML runs with the permissions of the desktop user. Review third-party plugins before enabling them.

For complete examples, see [File Tray](plugins/tray/) and [GitHub Activity](plugins/github/).
