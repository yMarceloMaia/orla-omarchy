"""Read values out of a response, and test them."""
import json
import re

from transfer import header

STEP = re.compile(r"""\.?([^.\[\]"']+)|\[(-?\d+)\]|\[(?:"([^"]*)"|'([^']*)')\]""")


class Missing(Exception):
    pass


def walk(data, path):
    path = path.strip()
    if path.startswith("$"):
        path = path[1:]
    at = 0
    while at < len(path):
        step = STEP.match(path, at)
        if not step:
            raise Missing(f"Invalid path near “{path[at:at + 20]}”")
        at = step.end()
        key = next(group for group in step.groups() if group is not None)
        try:
            data = data[int(key)] if isinstance(data, list) else data[key]
        except (KeyError, IndexError, ValueError, TypeError):
            raise Missing(f"{path or '$'} was not found") from None
    return data


def plain(value):
    return value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)


class Answer:
    def __init__(self, response, text):
        self.response, self.text = response, text
        self.parsed = None

    def json(self):
        if self.parsed is None:
            try:
                self.parsed = (json.loads(self.text or ""),)
            except ValueError:
                raise Missing("The response is not JSON") from None
        return self.parsed[0]

    def read(self, source, path=""):
        response = self.response
        if source in ("status", "time", "size"):
            return round(response[source])
        if source == "header":
            if not any(name.lower() == path.strip().lower() for name, _ in response["headers"]):
                raise Missing(f"There is no {path} header")
            return header(response["headers"], path.strip())
        if source == "cookie":
            for cookie in response["cookies"]:
                if cookie["name"] == path.strip():
                    return cookie["value"]
            raise Missing(f"There is no {path} cookie")
        if source == "json":
            return walk(self.json(), path)
        if source == "regex":
            try:
                found = re.search(path, self.text or "")
            except re.error as error:
                raise Missing(f"Invalid pattern: {error}") from None
            if not found:
                raise Missing("The pattern did not match")
            return found[1] if found.re.groups else found[0]
        return self.text or ""


def number(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        raise Missing(f"{plain(value)[:60]} is not a number") from None


def compare(actual, op, wanted):
    if op in ("lt", "gt"):
        return number(actual) < number(wanted) if op == "lt" else number(actual) > number(wanted)
    if op == "contains":
        return wanted in ([plain(item) for item in actual] if isinstance(actual, list) else plain(actual))
    if op == "matches":
        try:
            return bool(re.search(wanted, plain(actual)))
        except re.error as error:
            raise Missing(f"Invalid pattern: {error}") from None
    if op == "type":
        names = {str: "string", bool: "boolean", int: "number", float: "number", list: "array", dict: "object", type(None): "null"}
        return names[type(actual)] == wanted.strip().lower()
    same = plain(actual) == wanted
    if not same:
        try:
            same = json.loads(wanted) == actual and not isinstance(actual, str)
        except ValueError:
            pass
    return same if op == "eq" else not same


WORDS = dict(eq="equals", ne="is not", lt="is less than", gt="is greater than", contains="contains", matches="matches", type="is of type", exists="exists", missing="is missing")


def assertions(context, answer):
    results = []
    for row in context.request.get("assertions") or []:
        if row.get("enabled", True) is False:
            continue
        source, path, op = row.get("source", "status"), context.text(row.get("path", "")), row.get("op", "eq")
        wanted = context.text(row.get("value", ""))
        name = " ".join(part for part in (source, path, WORDS.get(op, op), "" if op in ("exists", "missing") else wanted) if part)
        ok, detail = False, ""
        try:
            actual = answer.read(source, path)
            ok = op != "missing" and (op == "exists" or compare(actual, op, wanted))
            detail = "" if ok else "Got " + context.mask(plain(actual))[:200]
        except Missing as error:
            ok, detail = op == "missing", str(error)
        results.append(dict(name=context.mask(name), ok=ok, detail="" if ok else detail))
    return results


def extract(context, answer):
    found, problems = [], []
    for row in context.request.get("extract") or []:
        if row.get("enabled", True) is False or not str(row.get("name") or "").strip():
            continue
        try:
            value = plain(answer.read(row.get("source", "json"), context.text(row.get("path", ""))))
            found.append(dict(scope=row.get("scope") or "environment", name=row["name"].strip(), value=value, secret=row.get("secret") is not False))
        except Missing as error:
            problems.append(f"{row['name']} was not saved: {error}.")
    return found, problems
