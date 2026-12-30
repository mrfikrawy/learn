# Content changes

PROMPT.md section 7: import the Python Tower as it is, fix only what fails on the real libraries,
and list each change here.

## Milestone 0: the 94 code tasks that need neither PostgreSQL nor the lab helper

Run on CPython 3.14.6 with the packages in `tools/python-env/requirements.lock`
(FastAPI 0.170, Pydantic 2, SQLAlchemy 2.1, redis-py 8.2, Celery 5.7, PyJWT, pwdlib, httpx,
pytest). 57 of the 94 had been proved on CPython 3.13 before; 37 only in the web course's engine.

**No lesson file was changed.** All 94 pass (solution passes, starter fails). Four failed on the
first run, and in each case the difference was in the runner, not in the lesson:

| Lessons | What failed on real Python | What changed |
|---|---|---|
| py-15-test-1, py-15-test-2, py-25-test-2 | `redis.Redis()` tried to reach a server: `ConnectionError: Error 111 connecting to localhost:6379` | PROMPT.md section 4 says Redis is an in-memory fake with the real client's interface. Added `tools/towers_runtime/redis_fake.py`; the runner swaps it in when a lesson mentions redis. |
| py-22-1 | `logging.StreamHandler()` writes to stderr, and `capture()` read only stdout, so the checks saw no log lines (`list index out of range`) | The web engine showed both streams in one console. The runner now does the same: stdout and stderr are two fixed streams that `capture()` points at one buffer. |

One more runner change came from the second CI run: **py-17-5** passed on this machine and then
stopped at the 20-second limit on GitHub's busier Linux runner. Its checks plant 6 bugs (mutants)
and run his tests against each; the runner started a new Python for every mutant, about 10 seconds
in all, which is also over the app's default 10-second limit. `mutant()` now runs the tests in the
same process, like `tests()`, after dropping the lesson's own modules from the import cache. Same
checks, same answers (the starter still fails 7 of 8), 2.5 seconds instead of about 10.

Other runner changes that touch no result: `datetime.now()` follows the lesson clock, a flood of
output ends with a note, and the result has a `stderr` field. `tools/verify_lessons.py` is
unchanged.

The per-lesson table, with times, is `docs/python-proof-linux.md` (this machine) and the
`python-proof-mac.md` file in the `mac` artifact of each CI run.

## Not yet run

49 code tasks need PostgreSQL (39) or the lab helper (26, some need both). They come with
milestone 4, where `verify_lessons.py` is extended to SQL and file lessons.
