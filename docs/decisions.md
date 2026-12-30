# Decisions

Each entry says what was chosen and why. Newest last.

## Milestone 0 (December 30, 2026)

**Where milestone 0 was written.** On a Linux cloud machine with no Mac, no Xcode and no
simulator. Python ran there for real. Swift could not even be installed there (the Swift
download host was not reachable), so every line of Swift was proved on GitHub's macOS runner
through `.github/workflows/milestone-0.yml`, and the rest waits for his Mac. `docs/m0.md` keeps
the three apart.

**The three questions before milestone 0 were not asked yet.** The Xcode MCP bridge, Screen
Recording and Accessibility permission, and the yes to installing uv, Python 3.14, PostgreSQL and a
simulator all belong to his Mac. They are the first thing in `docs/m0.md`, under "On your Mac".

**Hot swap (option 1), without private simulator frameworks.** PreviewHost listens on
127.0.0.1:47811 (the simulator shares the Mac's network). Each build compiles the lesson with
`swiftc` into `libLesson_<n>_<random>.dylib`; PreviewHost `dlopen`s it and calls one C entry,
`towers_make_view_controller`, which returns a `UIHostingController` of the lesson's `entry`.
The C entry keeps the host free of any Swift ABI shared with the lesson. Libraries are never
closed, because Swift code cannot be unloaded safely; a new module name per build avoids clashes.
Option 2 (rebuild and relaunch the host) stays possible with the same `Canvas` type, and option 3
needs the Xcode MCP bridge on his Mac.

**Probe and the checks are a prebuilt library.** `Packages/Runtimes/Sources/Runtimes/LessonSupport`
is compiled once per toolchain into `libLessonSupport.dylib` for the simulator. A lesson build
then compiles only his file, the checks (for ⌘U) and a small generated glue file, which keeps each
edit fast. The checks are wrapped in one function, `towersRegisterChecks()`, because top-level
statements are not allowed in a library; diagnostics are shifted back to the line in `Checks`.

**Touches from the canvas go through accessibility, not private HID.** A tap at a point
activates the accessibility element under it, the way VoiceOver does; a drag moves the scroll view
under it. This needs no private framework and survives Xcode updates. Live streaming of the
simulator's screen (instead of `simctl io screenshot`) is the one part that may need
SimulatorKit; it belongs to milestone 1 and goes behind one protocol, as PROMPT.md asks.

**`#Preview` blocks are blanked out of the compiled copy.** Line for line, so every line number
stays true. The canvas shows the lesson's `entry` instead, and the build needs no macro plugin.
His file is never changed.

**Build settings of a new Xcode project.** With Swift 6.2 or later the lesson build adds what a new
Xcode project sets: `-default-isolation MainActor` and Approachable Concurrency
(`NonisolatedNonsendingByDefault`, `InferIsolatedConformances`). With an older compiler they are
left out. The app targets themselves keep explicit annotations, so they compile either way.

**Deployment targets.** PreviewHost and the packages target iOS 18 and macOS 15, so they build on
whatever Xcode the CI runner has. Lessons are built for the iOS version of the simulator that runs
them, capped at the SDK version.

**Redis is an in-memory fake behind the real client.** `tools/towers_runtime/redis_fake.py`
subclasses `redis.Redis` and answers `execute_command` from memory, so every command method,
argument check and reply parser is still redis-py's own. Expiry follows the lesson clock. No new
package: fakeredis would have been a third-party package, which needs his yes.

**stdout and stderr share one console in the runner.** `logging.StreamHandler()` keeps the stderr
object it was given. With two fixed stream objects that only change their target, `capture()` sees
log lines too, as the Xcode console would. This made py-22-1 pass on real Python without changing
the lesson.

**The lesson clock moves `datetime.now()` too.** `tools/towers_runtime/clock.py` replaces
`datetime.datetime` and `datetime.date` with subclasses that read `time.time`, which the lesson
clock already moves. It is needed by `lab.advance` in milestone 4 and changes none of the 94 results.

**A flood of output is cut with a note.** The runner already cut at 200,000 characters; it now
adds `[output cut: the program printed N characters]`.

**Mutants run in the runner's own process.** `mutant()` used to start `python -m pytest` per
planted bug. It now writes the bug, drops the lesson folder's modules from `sys.modules`, runs
pytest in process and puts the file back, which keeps py-17-5 under the 10-second limit.

**One lock for every platform.** `tools/python-env/requirements.lock` is a universal, hashed uv
lock made from `requirements.in` (the packages the lessons list). The app installs it with
`uv pip sync --require-hashes` and records its digest in `ready.json`, so a changed lock rebuilds
the environment.

**No third-party Swift packages.** No ArgumentParser for `towers-cli`, no SemanticsTesting as a
dependency. Probe follows SemanticsTesting's technique (MIT), written again, smaller.

**Branch.** The repository was empty, and the session's rules allow pushing only to
`claude/project-thread-7za1ap`, so that branch became the default. Moving it to `main` is a
one-line change he can ask for.
