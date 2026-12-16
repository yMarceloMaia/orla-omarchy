import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

spec = importlib.util.spec_from_file_location("clickup", Path(__file__).resolve().parents[1] / "plugins/clickup/clickup.py")
clickup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(clickup)

ME = 7


def task(id, **extra):
    return dict(id=id, name="Task " + id, status=dict(status="in progress", color="#ff0000", type="custom"),
                list=dict(name="Sprint"), space=dict(id="s1"), folder=dict(name="Squad", hidden=False), **extra)


class FakeApi:
    def __init__(self, mine, others, error=None):
        self.mine, self.others, self.error, self.calls = mine, others, error, []

    def __call__(self, token, path, params=()):
        self.calls.append((path, dict(params)))
        if path == "user":
            return dict(user=dict(id=ME))
        if path.endswith("/space"):
            return dict(spaces=[dict(id="s1", name="Produto")])
        params = dict(params)
        if "assignees[]" in params:
            return dict(tasks=self.mine, last_page=True)
        if self.error:
            raise self.error
        return dict(tasks=self.others, last_page=len(self.others) < 100)


class ClickUpTest(unittest.TestCase):
    def test_task_row_fields(self):
        row = clickup.task_row(task("a", priority=dict(priority="urgent", color="#f50000"),
                                    tags=[dict(name="bug", tag_bg="#123456"), dict(name="x", tag_bg="red;")],
                                    checklists=[dict(items=[dict(resolved=True), dict(resolved=False)])],
                                    due_date="1700000000000", start_date=None, time_estimate="3600000",
                                    date_updated="1700000000001", parent="p1", custom_id="DEV-1"), {"s1": "Produto"})
        self.assertEqual(row["priority"], dict(level=1, label="Urgente", color="#f50000"))
        self.assertEqual(row["tags"], [dict(name="bug", color="#123456"), dict(name="x", color="")])
        self.assertEqual(row["checklist"], dict(done=1, total=2))
        self.assertEqual((row["space"], row["folder"], row["list"]), ("Produto", "Squad", "Sprint"))
        self.assertEqual((row["due"], row["start"], row["estimate"]), (1700000000000, None, 3600000))
        self.assertEqual((row["parent"], row["reference"], row["statusColor"]), ("p1", "DEV-1", "#ff0000"))

    def test_hidden_folder_and_missing_priority(self):
        row = clickup.task_row(task("a", priority=None) | dict(folder=dict(name="hidden", hidden=True)))
        self.assertIsNone(row["priority"])
        self.assertEqual(row["folder"], "")
        self.assertIsNone(row["checklist"])

    def test_following_filters_and_parent_names(self):
        others = [task("c", creator=dict(id=ME)),
                  task("w", creator=dict(id=1), watchers=[dict(id=ME)]),
                  task("x", creator=dict(id=1), watchers=[]),
                  task("assigned", creator=dict(id=ME), assignees=[dict(id=ME)]),
                  task("a", creator=dict(id=ME))]
        api = FakeApi([task("a"), task("sub", parent="a")], others)
        with patch.object(clickup, "fetch", api):
            result = clickup.read_tasks("pk_x", "1")
            following = clickup.read_following("pk_x", "1", now=10**12)
        self.assertEqual([row["id"] for row in result["tasks"]], ["a", "sub"])
        self.assertEqual(result["tasks"][1]["parentName"], "Task a")
        self.assertEqual({row["id"]: row["reason"] for row in following["following"]},
                         {"c": "Criada por você", "w": "Observando", "a": "Criada por você"})
        follow_params = api.calls[-1][1]
        self.assertEqual(follow_params["date_updated_gt"], 10**12 - clickup.FOLLOW_WINDOW)

    def test_following_page_limit(self):
        api = FakeApi([], [task(str(i), creator=dict(id=ME)) for i in range(100)])
        with patch.object(clickup, "fetch", api):
            result = clickup.read_following("pk_x", "1", now=0)
        self.assertTrue(result["followingLimited"])
        self.assertEqual(len(result["following"]), 100)
        self.assertEqual(len(api.calls), 2 + clickup.FOLLOW_PAGE_LIMIT)

    def test_details(self):
        def fake(token, path, params=()):
            if path.endswith("/comment"):
                return dict(comments=[dict(comment_text="old", user=dict(username="ana"), date="1", reply_count=0),
                                      dict(comment_text="new  text", user=dict(username="bia"), date="2", reply_count=2)])
            return dict(current_status=dict(total_time=dict(by_minute=90, since="5")))
        with patch.object(clickup, "fetch", fake):
            details = clickup.read_details("pk_x", "abc")
        self.assertEqual([c["text"] for c in details["comments"]], ["new text", "old"])
        self.assertEqual(details["comments"][0]["replies"], 2)
        self.assertEqual((details["commentCount"], details["statusSince"], details["statusMinutes"]), (2, 5, 90))

    def test_details_without_time_in_status(self):
        def fake(token, path, params=()):
            if path.endswith("/comment"):
                return dict(comments=[])
            raise HTTPError("u", 401, "ClickApp disabled", {}, None)
        with patch.object(clickup, "fetch", fake):
            details = clickup.read_details("pk_x", "abc")
        self.assertEqual(details["commentCount"], 0)
        self.assertNotIn("statusSince", details)

    def test_details_rejects_bad_id(self):
        self.assertEqual(clickup.details("../x")["error"], "network")


if __name__ == "__main__":
    unittest.main()
