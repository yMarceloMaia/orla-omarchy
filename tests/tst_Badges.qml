import QtQuick
import QtTest
import "../Badges.js" as Badges

TestCase {
    name: "Badges"
    readonly property var apps: [
        {key: "google-chrome", name: "Google Chrome", icon: "google-chrome", command: "/usr/bin/google-chrome-stable %U"},
        {key: "WhatsApp", name: "WhatsApp", icon: "/icons/WhatsApp.png", command: "omarchy-launch-webapp https://web.whatsapp.com/"},
        {key: "chrome-app.slack.com__client-Default", name: "", icon: "", command: ""},
        {key: "org.telegram.desktop", name: "Telegram", icon: "org.telegram.desktop", command: "Telegram"}
    ]
    function row(more) { return Object.assign({key: Math.random().toString(), ts: 100, app: "", source: ""}, more); }

    function test_broken_files_are_empty() {
        for (const text of ["", "{", "null", "{}", '[null, 3, {"key": 1, "ts": 3}, {"key": "a"}]'])
            compare(Badges.parse(text), []);
    }
    function test_whose() {
        compare(Badges.owner(row({app: "Google Chrome", source: "web.whatsapp.com"}), apps), "WhatsApp");
        compare(Badges.owner(row({app: "Google Chrome", source: "app.slack.com"}), apps), "chrome-app.slack.com__client-Default");
        compare(Badges.owner(row({app: "Google Chrome", source: "github.com"}), apps), "google-chrome");
        compare(Badges.owner(row({app: "Google Chrome", source: "app.com"}), apps), "google-chrome");
        compare(Badges.owner(row({app: "Telegram", source: "Telegram"}), apps), "org.telegram.desktop");
        compare(Badges.owner(row({app: "notify-send"}), apps), "");
        compare(Badges.owner(row({}), apps), "");
    }
    function test_counts_what_was_not_seen() {
        const rows = [row({app: "Telegram"}), row({app: "Telegram", ts: 200}), row({app: "Telegram", closed_reason: "dismissed"}),
            row({app: "Telegram", closed_reason: "activated"}), row({app: "Telegram", ts: 5})];
        compare(Badges.count(rows, apps, {}, 50), {"org.telegram.desktop": 2});
        compare(Badges.count(rows, apps, {"org.telegram.desktop": 150}, 50), {"org.telegram.desktop": 1});
        compare(Badges.count(rows, apps, {"org.telegram.desktop": 200}, 50), {});
    }
    function test_once_when_in_both_files() {
        compare(Badges.count([row({key: "a", app: "Telegram", closed_reason: "dismissed"}), row({key: "a", app: "Telegram"})], apps, {}, 0), {});
        compare(Badges.count([row({key: "a", app: "Telegram"}), row({key: "a", app: "Telegram"})], apps, {}, 0), {"org.telegram.desktop": 1});
    }
}
