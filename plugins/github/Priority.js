.pragma library

function failed(pr) {
    return pr.conflict || pr.decision === "CHANGES_REQUESTED" || ["FAILURE", "ERROR"].includes(pr.checks)
}

// The badge represents just the highest-priority queue. A PR may be in several.
function badge(data, pending, unread, flags) {
    const failures = (data.authored?.rows || []).filter(failed)
    if (flags && failures.length) return {kind:"failure", count:failures.length, tab:"authored", label:"PRs needing attention"}
    if (pending) return {kind:"comments", count:pending, tab:"authored", label:"PRs with comments"}
    if (flags && data.reviews?.count) return {kind:"reviews", count:data.reviews.count, tab:"reviews", label:"Review requests"}
    if (unread) return {kind:"inbox", count:unread, tab:"inbox", label:"Unread notifications"}
    return {kind:"none", count:0, tab:"", label:"GitHub"}
}
