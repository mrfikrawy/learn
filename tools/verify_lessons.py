"""Prove the Python lessons: every solution must pass its checks and every starter must fail them.

    python verify_lessons.py ../content/python                 every code lesson this Python can run
    python verify_lessons.py ../content/python py-07-1 py-12   only these lessons or floors

Run it with the app's own Python, the one that has the packages. It exits with 1 if a lesson fails.
Lessons that need a missing package, the lab helper or PostgreSQL are listed as skipped, not passed.
"""

import concurrent.futures
import importlib.util
import json
import os
import pathlib
import subprocess
import sys

RUNNER = pathlib.Path(__file__).with_name("check_runner.py")
IMPORT_NAME = {"pyjwt": "jwt", "pydantic-settings": "pydantic_settings"}


def missing(lesson):
    names = [p.split("[")[0] for p in lesson.get("packages", [])]
    gone = [n for n in names if importlib.util.find_spec(IMPORT_NAME.get(n, n)) is None]
    if lesson.get("usesLab") and importlib.util.find_spec("lab") is None:
        gone.append("lab.py")
    if lesson.get("needsPostgres") and not os.environ.get("PGHOST"):
        gone.append("PostgreSQL (set PGHOST)")
    return gone


def run(code, exercise):
    job = {"code": code, "checks": exercise["checks"], "files": exercise.get("files", {}), "timeout": 20}
    done = subprocess.run([sys.executable, str(RUNNER)], input=json.dumps(job), capture_output=True, text=True)
    try:
        return json.loads(done.stdout)
    except json.JSONDecodeError:
        return {"passed": False, "error": {"type": "Runner", "message": done.stderr[-500:]}, "checks": []}


def verify(lesson):
    exercise = lesson.get("exercise", lesson)
    problems = []
    solution = run(exercise["solution"], exercise)
    if not solution["passed"]:
        if solution["error"]:
            problems.append(f"solution stops: {solution['error']['type']}: {solution['error']['message']}")
        for check in solution["checks"]:
            if not check["ok"]:
                why = check["error"]["message"] if check["error"] else f"got {check['got']}, expected {check['expected']}"
                problems.append(f"solution fails “{check['label']}”: {why}")
    if run(exercise["starter"], exercise)["passed"]:
        problems.append("the starter already passes")
    return lesson["id"], problems


def main():
    folder, wanted = pathlib.Path(sys.argv[1]), tuple(sys.argv[2:])
    lessons = []
    for path in sorted(folder.glob("floor-*.json")):
        floor = json.loads(path.read_text(encoding="utf-8"))
        lessons += [x for x in floor["lessons"] + floor["test"] if x["kind"] == "code"]
    if wanted:
        lessons = [x for x in lessons if x["id"].startswith(wanted)]
    skipped = {x["id"]: gone for x in lessons if (gone := missing(x))}
    ready = [x for x in lessons if x["id"] not in skipped]
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as pool:
        results = dict(pool.map(verify, ready))
    failed = {name: problems for name, problems in results.items() if problems}
    for name, problems in failed.items():
        print(name, *problems, sep="\n    ")
    for name, gone in skipped.items():
        print(f"skipped {name}: needs {', '.join(gone)}")
    print(f"{len(ready) - len(failed)} passed, {len(failed)} failed, {len(skipped)} skipped, {len(lessons)} in total")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
