# Progress

## Where things stand

**Milestone 0 is written and waiting for Mohammed's answer** (PROMPT.md: each milestone ends with
evidence, a commit and a stop). Milestone 1 has not started.

`docs/m0.md` is the report: what was chosen, what was proved where, and what can only be
checked on his Mac.

## Done in milestone 0

- Repository layout: `Towers` (Mac app), `PreviewHost` (iOS app), `Packages/CourseKit`,
  `Packages/Runtimes`, `Packages/IDEKit`, `Towers.xcodeproj` with shared schemes.
- CourseKit: content loading for both towers, progress file (atomic, 30 daily backups, export and
  import), points, reviews (1, 3, 7, 21 days), next step, web-course import, with tests.
- Runtimes: process groups with time limit, ⌘. and output cut; the private Python via uv; the
  Python check runner; the Swift lesson builder; simulator control; the PreviewHost link;
  the hot-swap canvas; the Swift lesson proof; `towers-cli` for every proof.
- LessonSupport: `Probe` and `check`/`expect`, compiled for the simulator at run time.
- PreviewHost: loads lesson libraries, runs their checks, answers taps and element queries.
- Python runtime: Redis in memory behind the real client, one console for stdout and stderr,
  `datetime.now()` on the lesson clock, a note when output is cut, a universal hashed lock.
- IDEKit: the source theme (fallback colours, reads `.xccolortheme`).
- CI on GitHub: Linux Python proof (green, 94 of 94); macOS packages, Python through the app's
  runner, both Xcode targets, the sample lesson proof, ten timed edits, a canvas tap, crash and
  loop faults. One macOS run got a machine: CourseKit and IDEKit tests passed and Runtimes
  compiled, then the process runner hung (fixed since). PreviewHost, the app and Probe have not
  been compiled yet; see `docs/m0.md`.

## Next

1. His answer to milestone 0, and on his Mac: the three setup questions, the eight Xcode pictures,
   the ten edits timed on his own machine (steps at the end of `docs/m0.md`).
2. Then milestone 1: the window.
