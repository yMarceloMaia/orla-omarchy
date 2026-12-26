import QtQuick

GithubTile {
    raisedFill: host.cfg.tileFill === "raised"
    required property var host
    edge: host.edge
    ink: host.ink
    accent: host.accent
    inboxEnabled: host.service.inboxEnabled
    vertical: host.vertical
    leftEdge: host.leftEdge
    topEdge: host.topEdge === true
    surface: host.background
    panelRadius: host.panelRadius ?? 12
    glass: !!host.glass
    glassOpacity: host.glassOpacity ?? 0.72
    readonly property bool manualCompact: host.cfg.githubCompact === true
    readonly property int dockExtraWidth: manualCompact ? 0 : 105
    compact: manualCompact || host.compact === true
    onToggleCompact: host.set("githubCompact", !manualCompact)
    maxPanelWidth: host.screenWidth - 16
    maxPanelHeight: host.screenHeight - host.extent - 16
    service: host.service
    prioritize: host.cfg["plugin.orla.github.config.priority"] !== false
    activity: host.service.githubData
    pendingRows: host.service.pendingRows
    onVisited: pr => host.service.markSeen(pr)
    errorText: host.service.githubError
    busy: host.service.busy
    pushSuggestions: host.service.pushSuggestions
    onRefresh: host.service.refresh()
    readonly property bool keepOpen: opened
    onOpenedChanged: if (opened) {
        if (!busy && (errorText || !activity.updated || Date.now() - Date.parse(activity.updated) >= 60000))
            refresh()
        else
            host.service.scanPushes(true)
    }
}
