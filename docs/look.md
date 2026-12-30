# Look: Xcode against the Towers window

PROMPT.md section 3: at most 2 points apart in position and 3 levels per colour channel in still
regions. Fill one row per region and state from the pictures in `docs/xcode/`.

**Not measured yet.** The pictures of Xcode can only be taken on his Mac (see `docs/xcode/README.md`),
and the Towers window itself is milestone 1.

| State | Region | Xcode | Ours | Difference |
|---|---|---|---|---|
| | | | | |

Starting colours (PROMPT.md, used until his `Default (Dark).xccolortheme` is read):
background `#1F1F24`, text `#DDDDDE`, current line `#23252B`, selection `#515B70`, keywords
`#FC5FA3`, strings `#FC6A5D`, numbers `#D0BF69`, comments `#6C7986`, own types `#9EF1DD`, system
types `#D0A8FF`, own functions and variables `#67B7A4`, system functions `#A167E6`, attributes
`#BF8555`. `Packages/IDEKit/Sources/IDEKit/SourceTheme.swift` holds them and reads his theme file.
