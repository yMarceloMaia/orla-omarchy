"""Follow a supervised command using its existing filtered log.

The terminal follows the command, not a single run: when the run ends (a restart cancels it and starts a new one),
an interactive viewer waits for the command's next run and keeps following it in the same window.
"""
import os
import select
import sqlite3
import sys
import time
from pathlib import Path

# The Omarchy shell reloads the plugin on any write in its folder, bytecode caches included.
sys.dont_write_bytecode = True
from runner import state_label


def printable(text):
    return "".join(c for c in str(text) if c.isprintable() or c == "\t")


def closed_by_user(timeout):
    """True once the user pressed Enter (or closed stdin) within timeout seconds."""
    ready, _, _ = select.select([sys.stdin], [], [], timeout)
    if ready:
        sys.stdin.readline()
    return bool(ready)


def next_run(db, project, cmd, after, current):
    db.execute("BEGIN")
    row = db.execute(
        "SELECT id FROM runs WHERE project=? AND cmd=? AND started>=? AND id!=? ORDER BY started LIMIT 1",
        (project, cmd, after, current),
    ).fetchone()
    db.commit()
    return row[0] if row else None


def follow(run_id, interactive):
    """Follow run_id and its successors. Returns True when the user already closed the viewer."""
    root = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    path = root / "orla/projects/registry.sqlite"
    db = sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)
    cursor = 0
    heading = True
    try:
        while True:
            db.execute("BEGIN")
            run = db.execute("SELECT cmd,state,ended,code,project,started FROM runs WHERE id=?", (run_id,)).fetchone()
            rows = db.execute("SELECT n,line FROM logs WHERE run=? AND n>? ORDER BY n", (run_id, cursor)).fetchall()
            db.commit()
            if not run:
                print("Run unavailable in history.")
                return False
            if heading:
                print(f"{printable(run[0])}  ·  {printable(state_label(run[1]))}\n", flush=True)
                heading = False
            for cursor, line in rows:
                print(printable(line), flush=True)
            if run[2] is None:
                time.sleep(0.5)
                continue
            code = f" (exit code {run[3]})" if run[3] is not None else ""
            print(f"\n{printable(state_label(run[1]))}{code}", flush=True)
            if not interactive:
                return False
            print("\nWaiting for the next run of this command · Enter closes", flush=True)
            successor = None
            while successor is None:
                if closed_by_user(0.5):
                    return True
                # A restart starts the new run right after the old one ends (1 s of slack for clock ordering).
                successor = next_run(db, run[4], run[0], run[2] - 1, run_id)
            print("\n" + "─" * 40 + "  restarted  " + "─" * 40 + "\n", flush=True)
            run_id, cursor, heading = successor, 0, True
    finally:
        db.close()


if __name__ == "__main__":
    interactive = sys.stdin.isatty()
    try:
        if not follow(sys.argv[1], interactive) and interactive:
            input("\nPress Enter to close.")
    except (KeyboardInterrupt, EOFError):
        pass
    except sqlite3.Error as exc:
        sys.exit(f"Could not open run history: {exc}")
