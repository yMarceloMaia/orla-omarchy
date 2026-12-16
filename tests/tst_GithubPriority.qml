import QtQuick
import QtTest
import "../plugins/github/Priority.js" as Priority
import "../SlimStatus.js" as Slim

TestCase {
    name: "GithubPriority"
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
