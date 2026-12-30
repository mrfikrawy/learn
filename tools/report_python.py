"""Write a table of every Python code task: where it was proved before, and what happened now.

    python report_python.py ../content/python ../docs/python-proof.md

It runs the same proof as verify_lessons.py (solution passes, starter fails) and records the
time of each run, the Python version and the platform, so the result can be compared between
this cloud machine, GitHub's macOS runner and Mohammed's Mac.
"""

import json
import pathlib
import platform
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).parent))

import verify_lessons  # noqa: E402


def main():
    folder, target = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    rows, counts = [], {"passed": 0, "failed": 0, "skipped": 0}
    for path in sorted(folder.glob("floor-*.json")):
        floor = json.loads(path.read_text(encoding="utf-8"))
        for lesson in floor["lessons"] + floor["test"]:
            if lesson["kind"] != "code":
                continue
            gone = verify_lessons.missing(lesson)
            if gone:
                counts["skipped"] += 1
                rows.append((lesson["id"], lesson.get("verifiedOn", ""), "skipped", "needs " + ", ".join(gone), ""))
                continue
            start = time.monotonic()
            _, problems = verify_lessons.verify(lesson)
            seconds = f"{time.monotonic() - start:.2f}"
            state = "failed" if problems else "passed"
            counts[state] += 1
            rows.append((lesson["id"], lesson.get("verifiedOn", ""), state, "; ".join(problems), seconds))
    lines = [
        "# Python Tower: proof on real libraries",
        "",
        f"Python {platform.python_version()} on {platform.system()} {platform.machine()}, written by `tools/report_python.py`.",
        "Each row ran the solution (it must pass every check) and the starter (it must fail at least one).",
        "The time is for both runs together, each in its own process.",
        "",
        f"**{counts['passed']} passed, {counts['failed']} failed, {counts['skipped']} skipped.**",
        "",
        "| Lesson | Proved before on | Now | Notes | Seconds |",
        "|---|---|---|---|---|",
    ]
    lines += [f"| {a} | {b} | {c} | {d} | {e} |" for a, b, c, d, e in rows]
    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{counts['passed']} passed, {counts['failed']} failed, {counts['skipped']} skipped")
    sys.exit(1 if counts["failed"] else 0)


if __name__ == "__main__":
    main()
