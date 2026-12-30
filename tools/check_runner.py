"""Run one exercise's checks against the learner's code on real CPython.

    python check_runner.py job.json      (or the job on stdin)

job    {"code": str, "checks": str, "files": {relative path: text}, "timeout": seconds}
prints one JSON object:
       {"ran": bool, "passed": bool, "stdout": str, "stderr": str, "error": {...} | null,
        "checks": [{"label", "ok", "hint", "error", "got", "expected"}]}

The app starts this file in its own process. It is process separation, not a sandbox.
"""

import ast
import asyncio
import contextlib
import importlib
import io
import json
import linecache
import os
import re
import selectors
import signal
import subprocess
import sys
import tempfile
import time
import traceback
import types

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from towers_runtime import clock, console  # noqa: E402  (needs the path above)

LEARNER_FILE = "main.py"
EQ = "_eq"


class LessonClock:
    """Lesson time moves only when code waits: sleep(300) returns at once and the clock is 300 s later.

    So checks about timeouts, caches and expiry are instant and give the same numbers on every Mac.
    It covers the time module, asyncio, and (through towers_runtime.clock) datetime.now(),
    datetime.utcnow() and date.today().
    """

    def __init__(self):
        self.ahead = 0.0
        for name in ("time", "monotonic", "perf_counter"):
            setattr(time, name, self.frozen(getattr(time, name)()))
        time.sleep = self.wait
        # asyncio looks up selectors.DefaultSelector when it makes a loop; nothing else is affected
        ours = {**vars(selectors), "DefaultSelector": self.skipping(selectors.DefaultSelector)}
        asyncio.selector_events.selectors = types.SimpleNamespace(**ours)
        clock.install()

    def frozen(self, start):
        return lambda: start + self.ahead

    def wait(self, seconds):
        self.ahead += seconds

    def skipping(clock, base):
        class Selector(base):
            def select(self, timeout=None):
                sockets = len(self.get_map()) > 1  # the loop's own pipe is always there
                if not timeout or sockets:
                    return super().select(timeout)
                ready = super().select(0)
                if not ready:
                    clock.ahead += timeout
                return ready
        return Selector


def short(value, limit=220):
    try:
        text = repr(value)
    except Exception:
        return None
    return text if len(text) <= limit else text[: limit - 3] + "..."


def describe(exc, code):
    """Type, message and the learner's own line, with nothing from this runner."""
    if isinstance(exc, SyntaxError):
        return {"type": type(exc).__name__, "message": exc.msg, "line": exc.lineno or 0, "traceback": ""}
    frames = [f for f in traceback.extract_tb(exc.__traceback__) if os.path.basename(f.filename) == LEARNER_FILE]
    own = traceback.format_list(frames)
    return {
        "type": type(exc).__name__,
        "message": str(exc),
        "line": frames[-1].lineno if frames else 0,
        "traceback": "Traceback (most recent call last):\n" + "".join(own) + "".join(traceback.format_exception_only(exc)),
    }


class RememberBothSides(ast.NodeTransformer):
    """Inside T("...", lambda: a == b) turn a == b into _eq(a, b), so a failed check can show got and expected."""

    def rewrite(self, node):
        if isinstance(node, ast.Compare) and len(node.ops) == 1 and isinstance(node.ops[0], ast.Eq):
            call = ast.Call(ast.Name(EQ, ast.Load()), [node.left, node.comparators[0]], [])
            return ast.copy_location(call, node)
        if isinstance(node, ast.BoolOp) and isinstance(node.op, ast.And):
            node.values = [self.rewrite(v) for v in node.values]
        return node

    def visit_Call(self, node):
        self.generic_visit(node)
        if isinstance(node.func, ast.Name) and node.func.id == "T" and len(node.args) > 1 and isinstance(node.args[1], ast.Lambda):
            node.args[1].body = self.rewrite(node.args[1].body)
        return node


class Runner:
    def __init__(self, job):
        self.code = job["code"].replace("\r\n", "\n")
        self.checks = job.get("checks") or ""
        self.results = []
        self.pair = None
        self.runs = 0
        self.space = self.namespace()
        self.console = console.Console(io.StringIO(), io.StringIO())

    def namespace(self):
        return {"__name__": "__main__", "__file__": LEARNER_FILE, "__builtins__": __builtins__}

    def execute(self, code, space):
        linecache.cache[LEARNER_FILE] = (len(code), None, code.splitlines(True), LEARNER_FILE)
        exec(compile(code, LEARNER_FILE, "exec"), space)

    # ----- helpers that the checks call -----

    def eq(self, got, expected):
        same = bool(got == expected)
        if not same:
            self.pair = (short(got), short(expected))
        return same

    def T(self, label, test, hint=None):
        self.pair, error, ok = None, None, False
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                ok = bool(test() if callable(test) else test)
        except (Exception, SystemExit) as exc:
            error = describe(exc, self.code)
        got, expected = self.pair if self.pair and not ok else (None, None)
        self.results.append({"label": label, "ok": ok, "hint": hint, "error": error, "got": got, "expected": expected})

    def raises(self, kind, action):
        try:
            action()
        except BaseException as exc:
            return isinstance(exc, kind)
        return False

    def capture(self, action, *args):
        """Everything action wrote to stdout and stderr, in order, as the console shows it."""
        return self.console.capture(action, *args)

    def near(self, a, b, tolerance=1e-6):
        return abs(float(a) - float(b)) <= float(tolerance)

    def swap(self, action, **names):
        """Call action() while some global names are replaced, then put them back."""
        missing = object()
        before = {name: self.space.get(name, missing) for name in names}
        self.space.update(names)
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                return action()
        finally:
            for name, value in before.items():
                if value is missing:
                    self.space.pop(name, None)
                else:
                    self.space[name] = value

    def rerun(self, overrides, name):
        """Run the learner's program again with other starting values and return one of its variables."""
        starts = [re.compile(rf"^{re.escape(n)}\s*(:[^=]+)?=(?!=)") for n in overrides]
        lines = ["" if any(s.match(line) for s in starts) else line for line in self.code.split("\n")]
        space = self.namespace() | dict(overrides)
        with contextlib.redirect_stdout(io.StringIO()):
            self.execute("\n".join(lines), space)
        return space.get(name)

    def tests(self, **replace):
        """Run the learner's own tests with pytest. Names given here replace the code under test."""
        import pytest

        passed = {}

        class Watch:
            def pytest_collection_modifyitems(self, items):
                for item in items:
                    item.module.__dict__.update(replace)

            def pytest_runtest_logreport(self, report):
                name = report.nodeid.partition("::")[2]
                passed[name] = passed.get(name, True) and not report.failed

        with self.test_file() as path, contextlib.redirect_stdout(io.StringIO()):
            code = pytest.main(["-q", "-p", "no:cacheprovider", path], plugins=[Watch()])
        return types.SimpleNamespace(passed=code == 0, count=len(passed), names=set(passed))

    def mutant(self, path, old, new):
        """Plant a bug in a project file and run the learner's own tests. 1 means the tests caught it.

        The tests run in this process, like tests(), with the project's modules imported afresh,
        so each mutant costs one pytest run and not one new Python. (The first version started a
        new Python per mutant, which took py-17-5 past the lesson's time limit.)
        """
        with open(path, encoding="utf-8") as f:
            original = f.read()
        if old not in original:
            raise ValueError(f"mutant target not found: {old}")
        try:
            with open(path, "w", encoding="utf-8") as f:
                f.write(original.replace(old, new))
            self.forget_project_modules()
            return 0 if self.tests().passed else 1
        finally:
            with open(path, "w", encoding="utf-8") as f:
                f.write(original)
            self.forget_project_modules()

    def forget_project_modules(self):
        """Drop modules loaded from the lesson folder, so the next import reads the files again."""
        folder = os.path.realpath(os.getcwd()) + os.sep
        for name, module in list(sys.modules.items()):
            file = getattr(module, "__file__", None)
            if file and os.path.realpath(file).startswith(folder):
                del sys.modules[name]
        importlib.invalidate_caches()

    @contextlib.contextmanager
    def test_file(self):
        self.runs += 1
        path = f"test_learner_{self.runs}.py"
        with open(path, "w", encoding="utf-8") as f:
            f.write(self.code)
        try:
            yield path
        finally:
            os.remove(path)
            sys.modules.pop(path.removesuffix(".py"), None)

    # ----- the run -----

    def run(self):
        error, ran = None, True
        saved = sys.stdout, sys.stderr
        self.console.install()
        try:
            self.execute(self.code, self.space)
        except SystemExit:
            pass
        except BaseException as exc:
            ran, error = False, describe(exc, self.code)
        finally:
            sys.stdout, sys.stderr = saved
        stdout = self.console.out.targets[0].getvalue()
        stderr = self.console.err.targets[0].getvalue()
        if ran and self.checks:
            self.space.update(
                T=self.T, raises=self.raises, capture=self.capture, near=self.near, swap=self.swap,
                rerun=self.rerun, tests=self.tests, mutant=self.mutant, out=stdout, src=self.code,
                **{EQ: self.eq},
            )
            try:
                tree = ast.fix_missing_locations(RememberBothSides().visit(ast.parse(self.checks)))
                with contextlib.redirect_stdout(io.StringIO()):
                    exec(compile(tree, "checks.py", "exec"), self.space)
            except (Exception, SystemExit) as exc:
                self.results.append({"label": "checks could not run", "ok": False, "hint": None,
                                     "error": describe(exc, self.code), "got": None, "expected": None})
        passed = ran and bool(self.results) and all(r["ok"] for r in self.results)
        return {"ran": ran, "passed": passed, "stdout": cut(stdout), "stderr": cut(stderr),
                "error": error, "checks": self.results}


def main():
    source = open(sys.argv[1], encoding="utf-8") if len(sys.argv) > 1 else sys.stdin
    with source:
        job = json.load(source)
    answer = sys.stdout  # keep the real stdout: learner code only sees the captured one
    with tempfile.TemporaryDirectory(prefix="lesson-") as folder:
        for name, text in (job.get("files") or {}).items():
            target = os.path.join(folder, name)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "w", encoding="utf-8") as f:
                f.write(text)
        os.chdir(folder)
        sys.path.insert(0, folder)
        sys.dont_write_bytecode = True
        signal.signal(signal.SIGALRM, stop)
        signal.setitimer(signal.ITIMER_REAL, float(job.get("timeout", 10)))
        uses_redis(job)
        LessonClock()
        result = Runner(job).run()
        signal.setitimer(signal.ITIMER_REAL, 0)
        os.chdir("/")
    json.dump(result, answer, ensure_ascii=False)


def cut(text, limit=200_000):
    """A flood of output is cut, with a note that says so."""
    if len(text) <= limit:
        return text
    return text[:limit] + f"\n[output cut: the program printed {len(text):,} characters]\n"


def uses_redis(job):
    """Swap redis.Redis for the in-memory one when the lesson talks to Redis."""
    texts = [job.get("code", ""), job.get("checks", "")] + list((job.get("files") or {}).values())
    if any("redis" in text for text in texts):
        try:
            from towers_runtime import redis_fake
        except ImportError:  # redis-py is not installed: the lesson's own import will say so
            return
        redis_fake.install()


def stop(*_):
    raise TimeoutError("stopped: it ran for too long, look for a loop that never ends")


if __name__ == "__main__":
    main()
