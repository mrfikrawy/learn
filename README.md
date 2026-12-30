# Let's Build the Tower · يلا نبني البرج

A native Mac app, built to feel like Xcode, that teaches the Python Tower (backend) and the
SwiftUI Tower (iPhone) by running code. `PROMPT.md` is the full brief.

Status: **milestone 0** (prove the hard parts). What is proved, where, and what still has to be
checked on a Mac is in [`docs/m0.md`](docs/m0.md).

| Folder | What it holds |
|---|---|
| `Towers/` | The Mac app target |
| `PreviewHost/` | The iOS app that stays open in the simulator and loads each lesson build |
| `Packages/CourseKit` | Lessons, progress, points, reviews, next step. No interface, full tests |
| `Packages/Runtimes` | Processes, the private Python, the Swift lesson builder, the simulator canvas, `Probe`, `towers-cli` |
| `Packages/IDEKit` | The editor side. In milestone 0 only the source theme |
| `content/` | The course: Python Tower, SwiftUI plan and sample lesson, Yazan's drawings |
| `tools/` | `check_runner.py` and the proof scripts for the Python lessons |
| `docs/` | Milestone reports and decisions |

Build and test commands are in [`CLAUDE.md`](CLAUDE.md).
