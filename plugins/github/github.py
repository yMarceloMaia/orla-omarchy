import json
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote

ROOT = Path(__file__).resolve().parent


def inbox(org):
    # Bound the extra cost to one request per refresh, independent of PR count.
    result = subprocess.run(["gh", "api", "--hostname", "github.com", "notifications?per_page=100"],
                            capture_output=True, text=True, timeout=12, check=True)
    items = json.loads(result.stdout)
    rows = []
    for item in items:
        repo = item["repository"]["full_name"]
        if not item["unread"] or repo.partition("/")[0].lower() == org.lower():
            continue
        subject = item["subject"]
        # Only construct web links for known GitHub resources. Other types
        # (e.g. workflow notifications) open the repository's notification list.
        url = "https://github.com/notifications?query=" + quote("repo:" + repo, safe="")
        match = re.fullmatch(r"https://api\.github\.com/repos/([\w.-]+/[\w.-]+)/(issues|pulls|discussions)/([0-9]+)",
                             subject.get("url") or "")
        if match and match[1].lower() == repo.lower():
            kind = "pull" if match[2] == "pulls" else match[2]
            url = f"https://github.com/{match[1]}/{kind}/{match[3]}"
        rows.append(dict(id=item["id"], title=subject["title"], repo=repo, url=url,
                         updated=item["updated_at"], reason=item["reason"].replace("_", " ").capitalize()))
    return dict(rows=rows, count=len(rows), limited=len(items) == 100)


def statistics(days, today):
    from datetime import timedelta

    current = longest = 0
    months = [0] * 12
    details = [dict(active=0, peak=0, day=0) for _ in range(today.month)]
    for date, count in sorted(days.items()):
        if date.year != today.year or date > today:
            continue
        detail = details[date.month - 1]
        if count:
            detail["active"] += 1
        if count > detail["peak"]:
            detail.update(peak=count, day=date.day)
        months[date.month - 1] += count
        current = current + 1 if count else 0
        longest = max(current, longest)
    recent = [days.get(today - timedelta(days=i), 0) for i in range(14)]
    peak = max(days, key=days.get) if any(days.values()) else None
    return dict(today=recent[0], week=sum(recent[:7]),
                previousWeek=sum(recent[7:]) if today.timetuple().tm_yday >= 14 else None,
                activeDays=sum(value > 0 for value in days.values()),
                bestDate=peak.isoformat() if peak else "", bestCount=days.get(peak, 0),
                month=months[today.month - 1], months=months[:today.month], monthly=details, streak=current, longest=longest,
                average=round(sum(days.values()) / today.timetuple().tm_yday, 1))


def activity_query(now, exclude):
    from calendar import monthrange

    # Fetch monthly totals in the overview request. The calendar only has daily sums.
    selections = []
    for month in range(1, now.month + 1):
        prefix = f"{now.year}-{month:02d}"
        end = "$to" if month == now.month else f'"{prefix}-{monthrange(now.year, month)[1]}T23:59:59Z"'
        period = f'from:"{prefix}-01T00:00:00Z", to:{end}'
        selections.append(f"m{month}: contributionsCollection({period}) {{ ...contributionTypes }}")
        if exclude:
            selections.append(f"x{month}: contributionsCollection({period}, organizationID:$orgId) {{ ...contributionTypes }}")
    return (ROOT / "github.graphql").read_text().replace("# monthlyTypes", "\n".join(selections))


def breakdown(source, excluded, total):
    fields = {kind: "total" + kind + "Contributions"
              for kind in ("Commit", "PullRequest", "PullRequestReview", "Issue", "Repository")}
    fields["Restricted"] = "restrictedContributionsCount"
    counts = {kind: max(0, source.get(key, 0) - excluded.get(key, 0)) for kind, key in fields.items()}
    counts["Other"] = max(0, total - sum(counts.values()))
    return counts


def github_activity(org, include_inbox=True):
    from datetime import date, datetime, timezone

    now = datetime.now(timezone.utc)
    year = str(now.year)
    cmd = ["gh", "api", "--hostname", "github.com", "graphql", "-f",
           "from=" + year + "-01-01T00:00:00Z", "-f", "to=" + now.isoformat()]
    search = "is:pr is:open"
    if org:
        if not isinstance(org, str) or not re.fullmatch(r"[a-zA-Z0-9-]+", org):
            raise ValueError("Invalid organization")
        org_id = subprocess.check_output(["gh", "api", "--hostname", "github.com", "orgs/" + org,
                                          "--jq", ".node_id"], text=True, timeout=20).strip()
        cmd.extend(["-f", "orgId=" + org_id])
        search += " -user:" + org
    issues_query = "is:issue is:open assignee:@me sort:updated-desc" + (" -org:" + org if org else "")
    cmd.extend(["-f", "issuesQuery=" + issues_query, "-F", "exclude=" + str(bool(org)).lower(),
                "-f", "reviewsQuery=" + search + " review-requested:@me",
                "-f", "authoredQuery=" + search + " author:@me"])

    base_query = (ROOT / "github.graphql").read_text()

    def fetch(query, *variables):
        result = subprocess.run(cmd + ["-f", "query=" + query, *variables], capture_output=True, text=True, timeout=30, check=True)
        return json.loads(result.stdout)["data"]

    try:
        data = fetch(activity_query(now, bool(org)), "-F", "overview=true")
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
        # Retry without the extra monthly contribution queries.
        data = fetch(base_query, "-F", "overview=true")
    authored = data["authored"]
    page = authored
    while page["pageInfo"]["hasNextPage"]:
        page = fetch(base_query, "-F", "overview=false", "-f", "cursor=" + page["pageInfo"]["endCursor"])["authored"]
        authored["nodes"].extend(page["nodes"])
    cal = data["viewer"]["contributionsCollection"]["contributionCalendar"]
    levels = ["NONE", "FIRST_QUARTILE", "SECOND_QUARTILE", "THIRD_QUARTILE", "FOURTH_QUARTILE"]
    excluded = {day["date"]: day["contributionCount"]
                for week in data["viewer"]["excluded"]["contributionCalendar"]["weeks"]
                for day in week["contributionDays"]} if org else {}
    daily = {}
    total = 0
    weeks = []
    for week in cal["weeks"]:
        days = [-1] * 7
        for day in week["contributionDays"]:
            if day["date"].startswith(year):
                count = max(0, day["contributionCount"] - excluded.get(day["date"], 0))
                daily[date.fromisoformat(day["date"])] = count
                total += count
                original = day["contributionCount"]
                days[day["weekday"]] = max(1, round(levels.index(day["contributionLevel"]) * count / original)) if count else 0
        weeks.append(days)
    payload = dict(total=total, weeks=weeks, search=search, login=data["viewer"]["login"], alerts={})
    payload["stats"] = statistics(daily, now.date())
    viewer = data["viewer"]
    stats = payload["stats"]
    stats["types"] = breakdown(viewer["contributionsCollection"], viewer.get("excluded") or {}, total)
    for month, detail in enumerate(stats["monthly"], 1):
        if f"m{month}" not in viewer:
            continue
        detail["types"] = breakdown(viewer.get(f"m{month}") or {}, viewer.get(f"x{month}") or {},
                                    stats["months"][month - 1])
    payload["updated"] = now.isoformat()
    payload["issues"] = dict(count=data["issues"]["issueCount"], search=issues_query, rows=[
        dict(id=issue["id"], title=issue["title"], repo=issue["repository"]["nameWithOwner"],
             number=issue["number"], url=issue["url"], updated=issue["updatedAt"],
             labels=[label["name"] for label in (issue.get("labels") or {}).get("nodes", []) if label])
        for issue in data["issues"]["nodes"] if issue and "id" in issue])
    if include_inbox:
        try:
            payload["inbox"] = inbox(org)
        except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError):
            payload["inbox"] = dict(rows=[], error="Inbox unavailable. Check your connection and gh notification access.")
    for group in ("reviews", "authored"):
        rows = []
        for pr in filter(None, data[group]["nodes"]):
            if group == "authored":
                payload["alerts"][pr["url"]] = dict(count=pr["totalCommentsCount"], merge=pr["mergeable"],
                                                     created=pr["createdAt"], repo=pr["repository"]["nameWithOwner"],
                                                     number=pr["number"])
            threads = pr.get("reviewThreads") or {}
            unresolved = [t for t in threads.get("nodes", []) if t and not t["isResolved"]]
            links = []
            for thread in unresolved:
                comments = thread.get("comments") or {}
                first = next(filter(None, comments.get("nodes") or []), None)
                if first:
                    links.append(dict(path=thread["path"], line=thread.get("line"), url=first["url"],
                                      outdated=thread.get("isOutdated", False),
                                      author=(first.get("author") or {}).get("login"),
                                      preview=" ".join((first.get("bodyText") or "").split())[:240],
                                      replies=max(0, comments.get("totalCount", 1) - 1)))
            commits = pr["commits"]["nodes"]
            rollup = commits[-1]["commit"]["statusCheckRollup"] if commits else None
            rows.append(dict(id=pr["id"], comments=pr["totalCommentsCount"], title=pr["title"], url=pr["url"], repo=pr["repository"]["nameWithOwner"],
                             head=pr["headRefName"], base=pr["baseRefName"], conflict=pr.get("mergeable") == "CONFLICTING",
                             unresolved=len(unresolved), threads=links, moreThreads=threads.get("pageInfo", {}).get("hasNextPage", False),
                             headRepo=(pr.get("headRepository") or {}).get("nameWithOwner"),
                             created=pr.get("createdAt"), draft=pr["isDraft"], decision=pr["reviewDecision"], updated=pr["updatedAt"],
                             additions=pr["additions"], deletions=pr["deletions"], files=pr["changedFiles"],
                             number=pr["number"], checks=rollup["state"] if rollup else "NONE"))
        payload[group] = dict(count=data[group]["issueCount"], rows=rows)
    return payload


if __name__ == "__main__":
    try:
        payload = github_activity(sys.argv[1] if len(sys.argv) > 1 else "", "--no-inbox" not in sys.argv[2:])
    except FileNotFoundError:
        payload = {"error": "Install the GitHub CLI (gh) to connect your account."}
    except (subprocess.SubprocessError, ValueError, KeyError, TypeError):
        payload = {"error": "Could not reach GitHub. Check your connection and gh login."}
    print(json.dumps(payload))
