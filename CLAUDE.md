# Let's Build the Tower: notes for coding agents

Read `PROMPT.md` to the end before changing anything. This file holds its standing rules and
the commands that build and test the repository.

## Standing rules (PROMPT.md section 13)

- **Start of each session:** read `PROGRESS.md`, `features.json` and the last commits, build, and run a short smoke test that opens the app, runs one lesson in each tower and quits. Then take the first unfinished item. At the end, update both files and commit.
- `features.json` lists every feature with a way to check it and `"passes": false`. Change only that value, and only after you have seen the feature work in the running app.
- After a visible change, take a picture of the running app and compare it with the reference before calling it done.
- Do not delete or loosen a check, a test or a lesson to make something pass. If the check itself is wrong, say why, fix it and note it.
- Build what this file asks for and nothing more. No placeholder screens in a finished milestone. Ask before adding a third-party package.
- Ask before installing software, changing settings of macOS or Xcode, or deleting anything outside this repository and the app's own folders. Leave his other projects, databases and cloud accounts alone.
- Report with evidence: the command, the number, the picture. If something was not tested, say so.
- Swift 6 language mode, no warnings, no force unwraps. An error he can see is written in plain words and says what to do next.

## Commands

Everything below runs from the repository root on a Mac with Xcode. The CI workflow
`.github/workflows/milestone-0.yml` runs the same commands on GitHub's macOS runner.

```sh
# Packages (no Xcode project needed)
swift test --package-path Packages/CourseKit
swift test --package-path Packages/IDEKit
swift build --package-path Packages/Runtimes --product towers-cli
CLI=Packages/Runtimes/.build/debug/towers-cli

# The private Python (needs uv; asks nothing else of the Mac)
$CLI python-setup --lock tools/python-env/requirements.lock
PY="$HOME/Library/Application Support/Towers/Python/venv/bin/python"
TOWERS_PYTHON="$PY" swift test --package-path Packages/Runtimes
$CLI python-verify --python "$PY" --tools tools --content content/python
$CLI python-faults --python "$PY" --tools tools
"$PY" -I tools/verify_lessons.py content/python          # the original proof script

# The apps
xcodebuild -project Towers.xcodeproj -scheme Towers -derivedDataPath build/mac build
xcodebuild -project Towers.xcodeproj -scheme PreviewHost -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/host CODE_SIGNING_ALLOWED=NO build
HOST=build/host/Build/Products/Debug-iphonesimulator/PreviewHost.app

# The SwiftUI canvas proofs (boot a simulator, install PreviewHost, hot-swap lessons)
$CLI swift-verify  --host-app $HOST --lesson content/swiftui/floor-03-lesson-2.json
$CLI canvas-timing --host-app $HOST --lesson content/swiftui/floor-03-lesson-2.json --edits 10 --out out/canvas
$CLI canvas-faults --host-app $HOST --lesson content/swiftui/floor-03-lesson-2.json
```

`--device "iPhone 17 Pro"` picks a simulator by name; without it the CLI takes a booted iPhone,
or the newest iPhone Pro.

## Smoke test at the start of a session

Until milestone 1 has a window, the smoke test is: `swift test` for CourseKit, then
`towers-cli python-verify` limited to floor 1 by running the original script
(`"$PY" -I tools/verify_lessons.py content/python py-01`), then `towers-cli swift-verify` on the
sample lesson. From milestone 1 on, replace it with: open the app, run one lesson in each tower, quit.
