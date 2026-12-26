import QtQuick
import QtTest
import "../SlimStatus.js" as SlimStatus

TestCase {
    name: "SlimStatus"

    function test_vpn() {
        const vpn = {connected: 0, activeFocus: true, service: {available: true}};
        const state = () => SlimStatus.status("orla.vpn", vpn);
        verify(!state().running && !state().pending && !state().alert);
        vpn.connected = 1;
        verify(state().running);
        vpn.connected = 0;
        vpn.awaitingAuth = true;
        verify(state().pending && !state().running);
        vpn.awaitingAuth = false;
        vpn.service.available = false;
        verify(state().alert && !state().pending);
    }

    function test_counts() {
        const reminders = {pendingCount: 3, overdueCount: 1};
        const state = () => SlimStatus.status("orla.reminders", reminders);
        compare(state().count, 3);
        verify(state().alert);
        reminders.overdueCount = 0;
        verify(!state().alert);
        compare(SlimStatus.status("orla.notes", {count: 0}).count, 0);
        compare(SlimStatus.status("orla.tray", {files: {count: 2}}).count, 2);
        compare(SlimStatus.status("orla.github", {pushSuggestions: [{}]}).count, 1);
        compare(SlimStatus.status("orla.clickup", {tasks: [{}, {}]}).count, 2);
        const clickup = SlimStatus.status("orla.clickup", {tasks: [{}, {}], overdueCount: 1});
        compare(clickup.count, 1);
        verify(clickup.alert);
    }

    function test_github_comments() {
        const github = {commentCount: 2, pushSuggestions: [{}]};
        const state = () => SlimStatus.status("orla.github", github);
        compare(state().count, 2);
        verify(state().alert);
        github.commentCount = 0;
        github.unreadCount = 4;
        compare(state().count, 4);
        verify(!state().alert);
        github.unreadCount = 0;
        compare(state().count, 1);
        verify(!state().alert);
    }

    function test_http() {
        verify(SlimStatus.status("orla.http", {running: true, failed: false}).running);
        verify(SlimStatus.status("orla.http", {running: false, failed: true}).alert);
    }

    function test_usage() {
        const period = {used: 89};
        const usage = {accounts: [{windows: [period]}]};
        verify(!SlimStatus.status("orla.usage", usage).alert);
        period.used = 90;
        verify(SlimStatus.status("orla.usage", usage).alert);
    }
}
