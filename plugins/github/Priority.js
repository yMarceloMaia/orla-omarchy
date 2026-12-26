.pragma library

function failed(pr) {
    return pr.conflict || pr.decision === "CHANGES_REQUESTED" || ["FAILURE", "ERROR"].includes(pr.checks)
}

function sortAuthored(rows, newestFirst, prioritize, pendingRows) {
    if (newestFirst)
        return rows.slice().sort((a, b) => (Date.parse(b.created) || 0) - (Date.parse(a.created) || 0))
    const pending = new Set(pendingRows.map(pr => pr.id))
    const rank = pr => prioritize && failed(pr) ? 0 : pending.has(pr.id) ? 1 : 2
    return rows.slice().sort((a, b) => rank(a) - rank(b))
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

// Keep only a local reference. Never persist review text or stale check results.
function toggleHidden(saved, pr) {
    if (saved.some(item => item.id === pr.id))
        return saved.filter(item => item.id !== pr.id)
    return [{id:pr.id, repo:pr.repo, number:pr.number, title:pr.title}].concat(saved)
}

function partition(data, saved, excludedOrg) {
    if (!data.login) return data
    const live = new Map()
    const hidden = new Set(saved.map(item => item.id))
    const result = Object.assign({}, data)
    for (const name of ["authored", "reviews"]) {
        const group = data[name]
        const rows = group.rows.filter(pr => {
            if (!hidden.has(pr.id)) return true
            live.set(pr.id, pr)
            return false
        })
        result[name] = {rows, count:Math.max(0, group.count - (group.rows.length - rows.length))}
    }
    const rows = saved.filter(item => item.repo.split("/")[0].toLowerCase() !== excludedOrg.toLowerCase())
        .map(item => live.get(item.id) || Object.assign({}, item, {
            url:"https://github.com/" + item.repo + "/pull/" + item.number,
            savedOnly:true, reason:"Saved link · Outside current PR lists"
        }))
    result.hidden = {rows, count:rows.length}
    return result
}
