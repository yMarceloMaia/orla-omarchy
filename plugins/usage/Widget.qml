import QtQuick

UsageTile {
    raisedFill: host.cfg.tileFill === "raised"
    required property var host
    edge: host.edge
    preferredEdge: host.preferredEdge ?? host.edge
    ink: host.ink
    vertical: host.vertical
    condensed: host.compact === true
    leftEdge: host.leftEdge
    topEdge: host.topEdge === true
    surface: host.background
    // A single account is told apart by the color of its tile.
    readonly property bool keepFace: compact
    panelRadius: host.panelRadius ?? 14
    glass: !!host.glass
    glassOpacity: host.glassOpacity ?? 0.72
    profile: host.cfg.usageCompact === true ? "Claude" : (host.cfg.usageCompact || "all")
    summaryPeriod: host.preference("summaryPeriod", "Weekly")
    onSelectSummaryPeriod: period => host.savePreference("summaryPeriod", period)
    accounts: host.service.planUsage
    busy: host.service.busy
    onRefresh: host.service.refresh()
    onSelectProfile: name => host.set("usageCompact", name)
    readonly property bool keepOpen: opened
    onShowAccountHintChanged: host.tip(this, showAccountHint)
}
