import QtQuick
import QtTest
import "../plugins/github/Priority.js" as Priority
import "../SlimStatus.js" as Slim

TestCase {
    name: "GithubPriority"
    function test_authored_order() {
        const recent = {id:"new", created:"2026-12-23T12:00:00Z"}
        const failed = {id:"old", conflict:true, created:"2026-12-01T12:00:00Z", updated:"2026-12-24T12:00:00Z"}
        const pending = {id:"mid", created:"2026-12-20T12:00:00Z"}
        const rows = [pending, recent, failed]
        compare(Priority.sortAuthored(rows, true, true, [pending]), [recent, pending, failed])
        compare(Priority.sortAuthored(rows, false, true, [pending]), [failed, pending, recent])
        compare(Priority.sortAuthored(rows, false, false, [pending]), rows)
        compare(rows[0].id, "mid")
    }

    function test_hidden() {
        const pr = {id:"a", repo:"Demo/app", number:172, title:"Fix", conflict:true, threads:[{}]}
        const data = {login:"me", authored:{rows:[pr],count:1}, reviews:{rows:[pr],count:23}}
        const saved = JSON.parse(JSON.stringify(Priority.toggleHidden([], pr)))
        verify(!saved[0].threads)
        const filtered = Priority.partition(data, saved, "")
        compare(filtered.authored.count, 0)
        compare(filtered.reviews.count, 22)
        compare(filtered.hidden.count, 1)
        compare(filtered.hidden.rows[0].title, "Fix")
        compare(Priority.badge(filtered, 0, 0, true).kind, "reviews")
        const restored = Priority.partition(data, Priority.toggleHidden(saved, pr), "")
        compare(restored.authored.count, 1)
        compare(restored.hidden.count, 0)
        data.authored.rows = data.reviews.rows = []
        const link = Priority.partition(data, saved, "").hidden.rows[0]
        verify(link.savedOnly)
        compare(link.url, "https://github.com/Demo/app/pull/172")
        compare(Priority.partition(data, saved, "demo").hidden.count, 0)
        compare(Priority.toggleHidden(saved, link).length, 0)
    }

    function test_priority() {
        const pr = {conflict:true, decision:"CHANGES_REQUESTED", checks:"FAILURE"}
        const data = {authored:{rows:[pr]}, reviews:{count:3}}
        const badge = Priority.badge(data, 1, 4, true)
        compare(badge.count, 1)
        compare(badge.kind, "failure")
        compare(badge.tab, "authored")
        verify(Slim.status("orla.github",{priority:badge}).alert)
        compare(Priority.badge(data, 1, 4, false).kind, "comments")
        data.authored.rows = []
        compare(Priority.badge(data, 0, 4, true).kind, "reviews")
        compare(Priority.badge(data, 0, 4, false).kind, "inbox")
        compare(Priority.badge({}, 0, 0, true).count, 0)
    }
}
