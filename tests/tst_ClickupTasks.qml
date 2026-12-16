import QtQuick
import QtTest
import "../plugins/clickup/Tasks.js" as Tasks

TestCase {
    name: "ClickupTasks"
    readonly property double now: new Date(2026, 11, 16, 15, 0).getTime()

    function day(offset) {
        return new Date(2026, 11, 16 + offset, 12, 0).getTime();
    }

    function test_buckets() {
        compare(Tasks.deadlineBucket(day(-1), now), 0);
        compare(Tasks.deadlineBucket(new Date(2026, 11, 16, 9, 0).getTime(), now), 1);
        compare(Tasks.deadlineBucket(day(1), now), 2);
        compare(Tasks.deadlineBucket(day(7), now), 2);
        compare(Tasks.deadlineBucket(day(9), now), 3);
        compare(Tasks.deadlineBucket(null, now), 4);
        compare(Tasks.overdueCount([{due: day(-2)}, {due: day(1)}, {due: null}], now), 1);
    }

    function test_arrange() {
        const tasks = [
            {name: "b", due: null, status: "todo", statusType: "open"},
            {name: "a", due: day(1), status: "review", statusType: "custom", priority: {level: 4}},
            {name: "c", due: day(1), status: "review", statusType: "custom", priority: {level: 1}},
            {name: "d", due: day(-3), status: "todo", statusType: "open", priority: {level: 3}}
        ];
        compare(Tasks.arrange(tasks, "deadline", now).map(t => t.name).join(""), "dcab");
        compare(Tasks.arrange(tasks, "deadline", now)[0].section, "Atrasadas");
        const byPriority = Tasks.arrange(tasks, "priority", now);
        compare(byPriority.map(t => t.name).join(""), "cdab");
        compare(byPriority[3].section, "Sem prioridade");
        compare(Tasks.arrange(tasks, "status", now).map(t => t.section).join(","), "todo,todo,review,review");
    }

    function test_format() {
        compare(Tasks.duration(90 * 60000), "1h 30min");
        compare(Tasks.duration(3 * 24 * 3600000), "3d");
        compare(Tasks.ago(now - 5 * 60000, now), "há 5min");
        compare(Tasks.ago(now - 180 * 24 * 3600000, now), "há 6 meses");
    }
}
