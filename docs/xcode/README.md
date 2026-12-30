# Pictures of the real Xcode

Milestone 0 asks for eight pictures of the installed Xcode in dark mode, with the frames of its
regions read through the Accessibility API. They have to be taken on his Mac: this repository was
written on a machine with no Mac and no Xcode, and GitHub's runners have no screen to record.

The eight states, one file each:

1. `01-editing-canvas.png`: a SwiftUI file open, canvas open
2. `02-running.png`: an app running in the simulator
3. `03-compile-error.png`: a compile error shown inline and in the Issue navigator
4. `04-build-succeeded.png`: the "Build Succeeded" overlay
5. `05-debugger-paused.png`: paused at a breakpoint, debug bar and variables view
6. `06-test-navigator.png`: the Test navigator after ⌘U
7. `07-report-navigator.png`: the Report navigator
8. `08-settings-themes.png`: Settings > Themes

Next to each picture, a `.json` file with the frame of each region (toolbar, navigator, editor,
canvas, inspector, debug area, bottom bar), as the Accessibility API reports it.

These need Screen Recording and Accessibility permission for the terminal app on his Mac.
