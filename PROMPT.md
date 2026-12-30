# Let's Build the Tower

Build a native Mac app in SwiftUI that feels like Xcode in dark mode and teaches two things inside it:

- **Python Tower**: backend development, from the first variable to a live API.
- **SwiftUI Tower**: from the first view to an iPhone app that talks to that API.

It is for one person: Mohammed, an iOS developer in Kuwait who spends his working day in Xcode. He is strong in Swift and UIKit, and new to Python and SwiftUI. The app runs on his Mac only and will never be in the App Store, so it needs no sandbox, notarization, accounts, analytics or updater. Sign it to run locally.

Two sentences decide every question this file leaves open:

1. In the first ten seconds he should believe he opened Xcode.
2. In the first ten minutes he should have learned something by running code, not by reading.

App name: `Let's Build the Tower`, in Arabic `يلا نبني البرج`. Target name: `Towers`. Draw an original icon. Do not put the name Xcode, its icon or the Apple logo in the app. SF Symbols are fine.

## What you have

| Path | What it is |
|---|---|
| `content/python/` | The finished Python Tower in Arabic and English: 26 floors, 137 lessons, 52 test tasks, 26 missions. `index.json` explains the format. `errors.json` puts Python errors in plain words. |
| `content/swiftui/plan.json` | The plan of the SwiftUI Tower: 20 floors and 100 lessons, each with its goal, the mistake it starts from and what its checks prove. Also the API of the practice server. You write the lessons. |
| `content/swiftui/floor-03-lesson-2.json` | One complete SwiftUI lesson. It sets the quality bar. |
| `content/swiftui/errors.json` | Swift and SwiftUI errors in plain words. |
| `content/yazan/` | Drawings of the assistant: a face and a full figure. |
| `tools/check_runner.py` | Runs the checks of one Python lesson on real Python and prints JSON. |
| `tools/verify_lessons.py` | Proves Python lessons: the solution passes and the starter fails. |

The floor files are large. Read `content/python/index.json` and `content/swiftui/plan.json` first, and open a floor only when you work on it.

## How to work

- Read this file to the end before you write code. Then work through the milestones in section 12, in order.
- Sections 1 to 11 describe the result. The way there is yours, except where a line names a technique. If you find a better way, use it and say why in the milestone report.
- Versions at the time of writing, December 2026: Xcode 27.3, Swift 6.4, iOS 27, Python 3.14. Use what is installed, and do not fall back to older habits from memory.
- If this file and the Xcode on his Mac disagree about how something looks, the real Xcode wins. If a command or an API name here turns out to be wrong, trust the machine, carry on and write it in `docs/decisions.md`.
- Each milestone ends with evidence, a commit and a stop. Show him what works and wait for his answer.

Ask him for these three things once, before milestone 0:

1. In Xcode > Settings > Intelligence, allow external agents to use Xcode tools. Then run `claude mcp add --scope project xcode -- xcrun mcpbridge`. This gives you `BuildProject`, `RenderPreview`, `DocumentationSearch` and the device tools. `xcrun agent skills export "$PWD/.claude/skills"` adds Apple's own SwiftUI skills. Without them, use `xcodebuild` and `simctl`.
2. Screen Recording and Accessibility permission for the terminal app, so you can take pictures of Xcode and of your own app and measure both.
3. A yes to installing what is missing: `uv`, a private Python 3.14, PostgreSQL and one iOS simulator.

## 1. Ten minutes in the app

This is the experience to build. Everything else serves it.

> Sunday, 7:30. He opens the app and the window comes back as he left it. The activity area in the toolbar says **Next: One truth, two views · 11 min**. He clicks it.
>
> The Project navigator shows two projects. In `SwiftUI Tower`, floor `03 State` is open with its lesson folders. The lesson page is the first tab: a goal, a hundred words, UIKit on the left and SwiftUI on the right, a small example that is already running in the canvas.
>
> He opens `FilterView.swift`. The iPhone in the canvas shows his screen. He taps 3: the button turns blue, but the line below still says "2 rooms". That is the bug, and he saw it before anyone explained it.
>
> ⌘U. Three red diamonds. The Issue navigator says: *Tapped "3". Expected "3 rooms", the screen says "2 rooms".*
>
> He changes `@State` to `@Binding`. A red issue appears on another line: *Missing argument for parameter 'rooms' in call*. Below it, in Arabic: this view needs `rooms` and you did not pass it. He passes `$rooms`. The canvas refreshes by itself. ⌘U. **Test Succeeded, +50 XP.**
>
> One closing question, one sentence about where this goes in his own app, and the toolbar already shows the next step.

The Python Tower works the same way. The console and a small API, table or phone screen take the place of the simulator, and he can step through his code **backward** as well as forward.

## 2. Every part of the course has its place in Xcode

Invent no course interface where Xcode already has a place for the thing.

| In the course | In the window |
|---|---|
| Two towers | Two projects in the Project navigator. The scheme menu switches between them. The destination menu shows `My Mac (Python 3.14)` or an iPhone simulator. |
| Floor | A group such as `03 State`. Progress sits at the right edge of the row, where Xcode shows source-control letters. Locked floors are dimmed. |
| Lesson | A folder of real files: `Lesson`, the file he edits, read-only project files, `Checks`. |
| Lesson page | An editor tab, set like Apple's documentation pages. |
| Task, hints, second explanation | The right sidebar, in the place and style of Quick Help. |
| Run | ⌘R. Output in the console, the result in the canvas. |
| Checks | ⌘U, the Test navigator, and green or red diamonds in the gutter of `Checks`. |
| Failed check or error | The Issue navigator and an inline issue on the line: what he got, what was expected, and the plain words from `errors.json`. The original message always stays visible. |
| Hints | A fix-it bubble: hint 1, 2, 3, then Show solution. |
| Stepping | Breakpoints in the gutter, the debug bar and the variables view. |
| Earlier attempts | The Report navigator. Every run is kept with its code and result. |
| Lessons due for review | The Bookmark navigator. |
| Progress, levels, weekly report | A separate window built like the Organizer, with the drawing of the two towers. |
| What now? | The activity area always shows exactly one next step. A click starts it. |
| Level up, floor finished | The same overlay as "Build Succeeded", with one extra line. No confetti, no pop-ups. |
| Assistant | The coding-assistant sidebar. |

Menus, shortcuts and interface labels stay as they are in Xcode, in English, in both languages: he is learning words he will meet at work.

## 3. Looking like Xcode

**Start from the real thing.** In milestone 0, open a SwiftUI file in the installed Xcode, in dark mode, and capture eight states: editing with the canvas open, running, a compile error, "Build Succeeded", a paused debugger, the Test navigator, the Report navigator, and Settings > Themes. Read the frames of its regions through the Accessibility API. Save the pictures in `docs/xcode/` and keep a table in `docs/look.md`: region, Xcode, ours, difference. Update it whenever the window changes.

Aim for a difference of at most 2 points in position and 3 levels per colour channel in still regions.

**Build the current window, not an old one.** Most sample projects imitate older versions. In Xcode 27 ([Apple's session](https://developer.apple.com/videos/play/wwdc2026/258/)):

- History arrows and editor controls are in the toolbar, not in the jump bar.
- The centre of the toolbar holds the agent button and the scheme and destination picker.
- The right end holds add tab or pane, editor settings, and one control with three modes: canvas, assistant editor, source-control review.
- Build progress is shown under the window title. The branch picker is in the bottom bar.
- Issues are quiet while typing and become strong after a build.

**Code colours** come from the dark theme he really uses. Read it from `~/Library/Developer/Xcode/UserData/FontAndColorThemes/` or from `Default (Dark).xccolortheme` inside Xcode.app. If neither can be read, start from: background `#1F1F24`, text `#DDDDDE`, current line `#23252B`, selection `#515B70`, keywords `#FC5FA3`, strings `#FC6A5D`, numbers `#D0BF69`, comments `#6C7986`, own types `#9EF1DD`, system types `#D0A8FF`, own functions and variables `#67B7A4`, system functions `#A167E6`, attributes `#BF8555`. Python uses the same roles.

**The hands matter more than the eyes.** An Xcode user notices a missing shortcut before a wrong grey. These have to work and feel right:

- Editing: automatic indentation and ⌃I, closing brackets, the bracket flash, ⌘/, ⌘[ and ⌘], ⌥⌘[ and ⌥⌘], ⌃⌘E to edit all in scope, multiple cursors, code folding, the minimap, undo that survives a run.
- Finding: ⇧⌘O, ⌘F, ⇧⌘F, ⌃⌘J and ⌘-click to a definition, ⌥-click for Quick Help.
- The window: ⌘1 to ⌘9, ⌘0, ⌥⌘0, ⇧⌘Y, ⌥⌘↩ for the canvas, ⌥⌘P to refresh it, tabs, split editors, and complete state restoration.
- Completion with type icons, documentation and placeholders that Tab moves through. Use language servers: `sourcekit-lsp` from Xcode for Swift, and one that runs in the private environment for Python.

Design for a 14-inch laptop screen: navigator, editor, canvas and right sidebar have to be usable side by side.

Build the interface in SwiftUI. Use AppKit only where SwiftUI cannot match Xcode: the text editor (`NSTextView`), outline views and details of the toolbar.

## 4. Running Python

- A private CPython 3.14 with a locked environment, made by `uv` in Application Support at the first launch, with visible progress. The packages are the ones listed in the lessons. Never use the system Python or any environment of his.
- A small lesson answers in under half a second. His code runs in its own process group. ⌘. stops the group at once. Default limit 10 seconds. The console streams while the code runs, and `input()` works. A flood of output is cut with a note.
- `check_runner.py` defines how checks behave, including the lesson clock that makes `sleep(300)` instant. Extend it for the SQL helpers, for `datetime.now()` and for the `lab` helper module. All three are described in `index.json`.
- Redis is an in-memory fake with the real client's interface. Celery uses its in-memory broker.
- Floors 9 and up need real PostgreSQL. Run a private instance from Postgres.app or Homebrew with its own data folder and a Unix socket. The lessons connect to `postgresql:///lab`, so `PGHOST` can point them at it. Every run starts from a clean database.
- **Stepping:** run the program once with a tracer, record the line, variables and output of each step, then play the recording in the debug area. That makes Step Back as simple as Step Over. Mark the values that changed. Stop recording after 2,000 steps and say so.
- The canvas shows what the lesson's `preview` asks for: an API client, tables, a bar chart, or a phone screen drawn from the JSON answer.
- Terminal lessons are guided simulations, as the content describes. Nothing typed there runs on the Mac.

## 5. Running SwiftUI

Compile with the installed toolchain and run on a real iOS simulator. Do not interpret or imitate SwiftUI. Use the build settings of a new Xcode project, so that a lesson behaves the same when he opens it in Xcode.

This is the riskiest part, so prove it first, in milestone 0. Try the options in this order and choose by measurement:

1. **Hot swap.** A small iOS app, `PreviewHost`, stays open in the simulator. Each build compiles the lesson with `swiftc` into a dynamic library with a new module name. The host loads it and replaces its root view. The canvas shows the simulator's screen and sends touches back. Other open-source tools work this way and report a few seconds per change ([example](https://github.com/newkayak12/Phantom-plugins/pull/420), [example](https://github.com/droidex-anas/DROIDEX/pull/794)).
2. **Normal build.** The same host, rebuilt and relaunched. Slower and simpler.
3. **Xcode's own previews** through `RenderPreview`: an exact picture, but not a live screen.

Private simulator frameworks are acceptable, because the app is local. Keep them behind one protocol, since an Xcode update can break them, and keep option 2 working as the fallback.

Whichever you choose:

- The canvas refreshes when he stops typing. Aim for under 3 seconds from the last key to the new picture, measured over ten edits. Until then the old picture stays, dimmed, as in Xcode.
- Taps, drags, scrolling and typing reach the simulator. The device, dark mode, text size and right-to-left can be changed from the canvas.
- A crash or an endless loop in his code restarts the host only. It appears as an issue on the right line. The Mac app does not notice.
- A **View Updates** tab in the debug area lists which views updated and why, from `Self._printChanges()`. Add that call to a compiled copy, never to his file.
- Lessons marked `logic` compile as a small macOS binary and answer in about a second.

## 6. Checks

The SwiftUI checks behave like a person who taps and reads. They never search the source for text. When a lesson is about the source itself ("no AnyView here"), use a parser, SwiftSyntax. A few of the finished Python checks do look at the source text. Leave them as they are.

`Probe` drives a SwiftUI view inside the host, in the same process, through the accessibility tree. [SemanticsTesting](https://github.com/appswithlove/SemanticsTesting) shows the technique. Shape of the interface:

```swift
let screen = try await Probe(FilterView(rooms: 4), width: 402, locale: "ar", textSize: .large)

try await screen.tap("Save")                   // visible text, label or identifier
try await screen.type("350", into: "Price")
try await screen.swipe("Row 2", .left)
try await screen.wait(until: { $0.exists("Saved") })

screen.text("summary")                         // String, throws if there is no such element
screen.exists("Delete")                        // Bool
screen.isSelected("4")                         // Bool
screen.frame("Save")                           // CGRect
screen.requests("GET /v1/listings")            // calls that reached the practice server
```

`check("id") { … }` groups steps, and `expect(value, is: expected)` records both sides, so that a failure can say what happened.

**A lesson counts as finished only when a script has proved it:** the solution compiles without warnings and passes every check, and the starter compiles and fails at least one. `verify_lessons.py` does this for Python code. Write the same for Swift and run both before every content commit.

Pictures never decide a check. They may add a hint.

## 7. Content

**Python Tower.** It is finished and he knows it, so import it as it is. Keep the ids. Of the 143 code tasks, 57 were proved on real CPython. The other 86 were proved only in the web course's engine, which imitates FastAPI, SQLAlchemy and the other libraries. Expect small differences: fix only what fails and list each change in `docs/content-changes.md`.

**SwiftUI Tower.** Write it floor by floor from `plan.json`, in the format of the sample lesson. Before the first one, read two Python floors to hear the voice.

- One idea per lesson, about 10 minutes. Start from the UIKit way he knows. Never explain Swift itself.
- The explanation stays under 130 words. The example is not the exercise.
- The starter compiles, looks reasonable and contains exactly the mistake named in `trap`. The solution changes as few lines as possible.
- 3 to 6 checks. Three hints that go from a question to almost the answer.
- A second explanation taken from daily life or from the real estate business, one closing question, and one sentence about where this goes in his app.
- Arabic is spoken Egyptian, short and warm, like the Python floors. Technical names stay in English. Code, identifiers and strings in code are always English.
- Confirm every API and its iOS version in Apple's documentation before teaching it, above all the ones that are new in iOS 27.

**The two towers meet.** Both build the same product: a real estate platform called Dar. The Python Tower builds its server and the SwiftUI Tower builds its iPhone app. Until floor 20 the iPhone app talks to a practice server that follows the API in `plan.json`. Write that server as a Swift package, so that it runs inside the Mac app and also inside Dar on his real iPhone. On floor 20 he connects it to the FastAPI server he wrote himself.

Exercises are throwaway files. Missions work on lasting projects in `~/Towers/Python/` and `~/Towers/SwiftUI/Dar/`. `Dar.xcodeproj` opens in the real Xcode and runs on his iPhone.

## 8. How learning works

- **One next step, always.** In this order: reviews that are due (three at most), the current lesson, the floor test, the mission.
- **One tower at a time** by default. Alternating days is a setting.
- A lesson passes when all its checks pass. The next floor opens after both test tasks and the mission. A look-ahead pass opens lessons early, without the test.
- The solution is available after the third hint. After he reads it, the file returns to the starter and he writes it himself.
- Points: a lesson gives 50, less 8 for each hint and 20 for reading the solution, but at least 20. The closing question gives 5, a floor test 150, a mission 200. Each tower has its own total and levels, listed in `index.json` and `plan.json`.
- Reviews come back after 1, 3, 7 and 21 days with changed values. A miss starts again at day 1.
- "Explain it another way" and "Give me a change" are always one click away: the second explanation, a quiz, an ordering game or a smaller bug on the same idea.
- Default study time: Sunday to Thursday 7:30 to 8:30, Saturday 8:00 to 10:00, editable, with one notification at the start. After missed days, offer a shorter session. No guilt, no lost streaks.
- Once a week, a report: what he built, what he had to repeat, the plan for the next week.

## 9. Two languages

A switch between Arabic and English changes all learning text at once, without a restart.

- The window stays left to right in both languages, like Xcode. The lesson page, task, hints and messages are right to left in Arabic.
- Isolate English words, inline code and numbers inside Arabic text so that they never jump. Test with: `اضغط على Run (⌘R) وشوف قيمة rooms = 3 في الـ console.`
- Code is always left to right. If an Arabic digit or an Arabic comma gets into the code, offer to fix it.

## 10. Yazan, the assistant

Yazan lives in the coding-assistant sidebar and knows the lesson, the code, the last failure and the hints already used. He asks a question or points at a line before he gives an answer, and he does not write the solution before the third hint.

He is optional and off at first. He runs through the `claude` command on this Mac, signed in with Mohammed's own account, in print mode with streaming output, in an empty folder and with all tools off. An API key in the Keychain is the second option. The course is complete without him: when he is off, the sidebar shows the ready hints and the second explanation. Say clearly that he is an AI and can be wrong.

## 11. Structure and data

- `Towers` is the Mac app and `PreviewHost` the iOS app. Three local packages hold the rest. `CourseKit` has lessons, progress, points and review dates, with no interface and full tests. `Runtimes` has Python, Swift, processes and checks. `IDEKit` has the editor, navigators, canvas and debug area, and knows nothing about courses.
- His files are ordinary files in `~/Towers/`. "Start again" restores the starter and keeps his version in the Report navigator. Never delete his code.
- Progress is one JSON file in Application Support, written atomically, with daily backups for 30 days, export and import. It can also import progress from the web course. The format is in `content/python/index.json`.
- Nothing leaves the Mac, apart from downloading the runtimes and, when he turns it on, the assistant.

## 12. Milestones

| | Build | Done when |
|---|---|---|
| **0. Prove the hard parts** | No interface. The simulator canvas, `Probe`, the Python runtime, the pictures of Xcode. | The sample SwiftUI lesson passes and fails as it should. Ten edits are timed. The 94 Python code tasks that need neither PostgreSQL nor the `lab` helper have run on the real libraries, with a list of what differs. One page, `docs/m0.md`, says what you chose and why. |
| **1. The window** | The full Xcode window with sample data: toolbar, navigators, editor, sidebar, canvas, debug area, bottom bar. | `docs/look.md` is within tolerance, 25 shortcuts work, and he has compared the two windows himself. |
| **2. One Python floor** | Floor 1 from opening the app to finishing the mission, in both languages. | He finishes it without asking a question. An endless loop, a crash and 100,000 printed lines do no harm. |
| **3. One SwiftUI floor** | Floor 1 written, proved and playable in the live canvas. | Same test, plus a crash inside `body` and a simulator that is shut down in the middle. |
| **4. All of Python** | SQL, terminal, file, order and quiz lessons, stepping, API client, tables, phone. | `verify_lessons.py`, extended to SQL and file lessons, shows no failure and nothing skipped. |
| **5. Every day** | Next step, reviews, levels, progress window, weekly report, notification, backup, import. | A simulated month of use gives the right next step every day. A forced quit in the middle of saving loses nothing. |
| **6. The SwiftUI Tower** | Floors 2 to 20, four at a time. | Each batch is proved by the script, and he has done one lesson of it before the next batch starts. |
| **7. Yazan and polish** | The assistant, state restoration, speed, empty and error states. | Every item in section 14 is checked, with evidence. |

## 13. Standing rules

Copy this section into `CLAUDE.md` in milestone 0, with the build and test commands. Another agent than Claude Code may need `AGENTS.md` instead.

- **Start of each session:** read `PROGRESS.md`, `features.json` and the last commits, build, and run a short smoke test that opens the app, runs one lesson in each tower and quits. Then take the first unfinished item. At the end, update both files and commit.
- `features.json` lists every feature with a way to check it and `"passes": false`. Change only that value, and only after you have seen the feature work in the running app.
- After a visible change, take a picture of the running app and compare it with the reference before calling it done.
- Do not delete or loosen a check, a test or a lesson to make something pass. If the check itself is wrong, say why, fix it and note it.
- Build what this file asks for and nothing more. No placeholder screens in a finished milestone. Ask before adding a third-party package.
- Ask before installing software, changing settings of macOS or Xcode, or deleting anything outside this repository and the app's own folders. Leave his other projects, databases and cloud accounts alone.
- Report with evidence: the command, the number, the picture. If something was not tested, say so.
- Swift 6 language mode, no warnings, no force unwraps. An error he can see is written in plain words and says what to do next.

## 14. How the result is judged

| Weight | What | How it is checked |
|---|---|---|
| 40 | **It feels like Xcode** | Ten pairs of pictures, side by side. The shortcuts in section 3, by hand. Typing never stutters in a file of 1,000 lines. |
| 25 | **It teaches** | Under 30 seconds from launch to the first run. Every failed check says what he got and what was expected. There is always exactly one next step. Both languages read naturally. |
| 20 | **It does not break** | Endless loops, crashes, floods of output, sleep and wake, a forced quit, a closed simulator, no internet. |
| 15 | **The content is right** | Every lesson is proved by the scripts. Every API name is confirmed. |

## 15. Leave out

Accounts, cloud sync, sharing, leaderboards, other themes, an iPad version, a lesson editor, real Docker or remote servers, automatic updates.
