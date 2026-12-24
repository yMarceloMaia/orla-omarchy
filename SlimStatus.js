.pragma library

// Counts describe the widget contents. A running service can outlive its panel.
function status(id, widget) {
    if (!widget) return {};
    switch (id) {
    case "orla.vpn":
        return {running: widget.connected > 0, pending: widget.transitioning || widget.awaitingAuth,
                alert: !!widget.service?.error || widget.service?.available === false};
    case "orla.reminders":
        return {count: widget.pendingCount, alert: widget.overdueCount > 0};
    case "orla.notes":
        return {count: widget.count};
    case "orla.tray":
        return {count: widget.files?.count};
    case "orla.clickup":
        return widget.overdueCount > 0 ? {count: widget.overdueCount, alert: true} : {count: widget.tasks?.length};
    case "orla.github":
        if (widget.priority?.count)
            return {count: widget.priority.count, alert: ["failure", "comments"].includes(widget.priority.kind), badgeColor: widget.badgeColor};
        return widget.commentCount > 0 ? {count: widget.commentCount, alert: true}
            : {count: widget.unreadCount || widget.pushSuggestions?.length};
    case "orla.http":
        return {running: widget.running, alert: widget.failed};
    case "orla.docker":
        return {running: widget.activeCount > 0};
    case "orla.project-monitor":
    case "orla.project-commands":
        return {running: widget.activeRuns?.length > 0, alert: widget.recentFailures?.length > 0};
    case "orla.usage":
        return {alert: widget.accounts?.some(account => account.windows?.some(w => w.used >= 90))};
    default:
        return {};
    }
}
