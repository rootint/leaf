# Leaf Metal

[Leaf Metal.app](../Leaf%20Metal.app) is a separate build with its own preferences and default folder, [Metal Notes](../Metal%20Notes). Open any Markdown folder with ⇧⌘O. Avoid editing the same file in both versions at once. The original Leaf.app still uses TextKit 2.

## Try it

- Start in the source editor with Comic Code Ligatures. ⌘, changes the font, weight, size, line height, ligatures, line numbers, theme and focus width. Weight lists the upright faces installed for the chosen family. Line height is a multiple of the font's natural line height, from 1.0 to 2.5.
- Theme → RandoM uses the colours of the RandoM Sublime Text colour scheme: a colour per heading level, emphasis colours with dim markers, bold and italic faces, a current-line highlight and a neutral selection. Graphite and Paper keep their original colours. [Markdown test.md](../Metal%20Notes/Markdown%20test.md) exercises each Markdown feature in the source and the preview.
- ⌥⌘L or View → Line Numbers shows or hides the gutter. Wrapped rows have no number, and the current line is brighter. Focus mode hides the numbers.
- Enable **Settings (⌘,) → Writing → Typewriter mode** to keep the current row vertically centered, including wrapped lines. You can scroll or select with the mouse. Typing or moving the caret with the keyboard resumes centering.
- Use ⇧⌘F for a centered writing column and Escape to return. ⌃⌘F toggles native full screen.
- In Leaf Metal Design, a status pill at the bottom right of the note shows the caret's line and column, selected characters, word count and reading time. Click it to choose what it shows, or use **Settings (⌘,) → Status pill**. Total lines and characters are also available. View → Status Pill hides or shows it, and Focus mode always hides it.
- ⇧⌘V shows reading view. ⌥⌘V splits the window. Preview is a separate AppKit text view and supports Markdown tables and local images.
- Autosave waits for a 1.5-second typing pause, with a 10-second limit during continuous typing. **Settings (⌘,) → Saving** turns autosave off, changes the delay and controls saving when Leaf loses focus. Switching notes, closing and quitting always save. ⌘S saves immediately. Saving keeps the file's Finder tags, creation date and permissions. If a save fails, Leaf asks once what to do, turns the tab's dot orange and keeps trying. Point at the tab to see why. A tab shows a dot in place of its close button while the note has unsaved changes, and an untitled note keeps the dot until it is saved to a file.
- For a timing comparison, try View → Sync Metal to Display on and off. This setting changes the Metal layer's displaySyncEnabled flag. Sync begins enabled. Disabling sync can allow tearing, and macOS may still synchronize the composited window.
## Writing tools

- **⇧⌘P** opens the command palette. Search by command or menu name, move with the arrows and press Return. Escape cancels. It reads the current menu and shortcuts only when opened.
- **⇧⌘N** creates a blank window with an untitled draft. It has no workspace or folder tree. Use ⌘S to choose where to save, or ⇧⌘O to attach a folder. The original workspace keeps its own session. Secondary windows ask about unsaved drafts on close and do not reopen automatically.
- **Wiki links** use `[[Another note]]`. Type `[[`, filter the suggestions and accept with Tab or Return. Escape dismisses suggestions. Click in preview or ⌘Click in source to open the note. Use `[[Another note|label]]` for custom display text. A folderless window suggests its open tabs.
- **Math** renders in both preview modes. Use `$x^2$` or `\(x^2\)` inline, and `$$\frac{a}{b}$$` or `\[\frac{a}{b}\]` for display equations on their own lines. Leaf sends a restricted set of math commands to `/Library/TeX/texbin/pdflatex` from BasicTeX or MacTeX with AMS packages. This runs locally on the preview queue with shell access disabled. Unsupported commands and missing TeX installations leave the source visible.
- **Table editing** works in reading and split view. Double-click a cell in a top-level Markdown table to edit its source. Return or Tab applies the edit, Escape cancels, and ⌘Z undoes it. The editor preserves the surrounding Markdown and escapes pipes.

## Session and navigation

Leaf saves your tab order, active note, selections, scroll positions, split width, view mode and focus mode when the window loses focus or you quit. It skips missing files and loads the other tabs as you select them. A session stores paths, pinned tabs and view state. Undo history does not survive a restart. Wrapped lines can shift slightly when the window size or font changes.

By default, Control-Tab follows the visible tab order. Turn on **Settings (⌘,) → Navigation → Control-Tab in recent order** to switch back to the last tab you used. Hold Control and press Tab repeatedly to go further back, or add Shift to reverse direction. Release Control to choose the tab. ⇧⌘[ and ⇧⌘] still follow the visible order.

Right-click in the editor for clipboard and Markdown commands. Right-click a tab or a sidebar item to rename, duplicate, move or trash it, reveal it in Finder or copy its path. The sidebar menu also creates notes and folders. Open tabs follow a renamed or moved file, including files inside a renamed folder. Leaf saves the active note before any of these operations. **Move to** also copies the pasted images a note links to. Moving an untitled note to the Trash asks first.

Drag a tab to reorder it. Middle-click a tab to close it. **Pin Tab** in the tab menu moves a tab to the start of the strip and replaces its close button with a pin. Click the pin to unpin. Close Other Tabs keeps pinned tabs.

### Changes made outside Leaf

Leaf watches the workspace folder and every open file. The sidebar updates when files appear or disappear. A note without unsaved edits reloads when another app changes its file. A note with unsaved edits keeps its text. A file renamed or moved in Finder keeps its tab. If a file is deleted, Leaf asks whether to keep the note and save it again, or close the tab.

### Crash recovery

While a note has unsaved edits, Leaf writes a snapshot to `~/Library/Application Support/<bundle id>/Recovery` half a second after you stop typing, and at least every three seconds while you type. A successful save deletes the snapshot. After a crash or a forced quit, Leaf offers to recover each snapshot on the next launch. Recovery replaces the note's text as one edit that you can undo.

## Default shortcuts

Use ⌘, for **Settings** or ⌥⌘, for **Keyboard Shortcuts**. Both open as searchable tabs alongside your notes. Use ⌘F to focus the search field, Control-Tab to cycle tabs, and ⌘W to close the selected tab. Leaf remembers open settings tabs across restarts. Switches and menus save immediately. For numeric settings press Return or leave the field to save.

Click a shortcut and press a combination containing Command or Control. Escape cancels recording. If a shortcut conflicts with another command, Leaf shows its name. The × button clears a binding and the curved arrow restores its default. Search for “modified” to find custom bindings. Reset All asks for confirmation before restoring every default. The Markdown menu lists formatting commands.

| Keys | Action |
| --- | --- |
| ⌘P | Quick Open by name |
| ⇧⌘P | Search commands |
| ⇧⌘N | New window |
| ⇧⌘W | Close window |
| ⌥⇧⌘N | New folder |
| ⌘F / ⌥⌘F | Find in the source / find and replace |
| ⌘G / ⇧⌘G | Next / previous match |
| ⇧⌥⌘F | Find in Folder |
| ⌃Tab / ⌃⇧Tab | Next / previous tab |
| ⇧⌘] / ⇧⌘[ | Next / previous tab |
| ⌘1 through ⌘8 / ⌘9 | First eight tabs / last tab |
| ⇧⌘T | Reopen a closed tab in this session |
| ⌘D | Select the word at the cursor, then add the next occurrence as another selection |
| ⌃G | Go to a line, or to line:column |
| ⌃⌘↑ / ⌃⌘↓ | Move the current or selected lines up / down |
| ⇧⌘D | Duplicate the line, or the selection if there is one |
| ⇧⌘K / ⌘L | Delete the line / select the line. Repeat ⌘L to extend by a line. |
| ⌥⌘B / ⌘I / ⇧⌘X | Bold / italic / strikethrough |
| ⌥⌘E / ⌥⌘C | Inline code / code block |
| ⌥⌘K | Insert a link around the selected text. Uses a web URL from the clipboard when available. |
| ⇧⌘H / ⌥⌘U | Cycle heading level / toggle block quote |
| ⇧⌘8 / ⇧⌘7 / ⇧⌘9 | Bullet list / numbered list / task list |
| ⌘Return | Toggle a checkbox, or create a task on a plain line |
| ⌘] / ⌘[ | Indent / outdent |
| ⌥⌘T | Insert a two-column Markdown table |
| ⌃⌘V | Paste a clipboard image as a local PNG |

Find highlights all matches. Use **Aa** to match case and **W** for whole words. Return and Shift-Return navigate from the search field. Tab moves between the query and replacement fields. Escape closes the bar. Replace All changes only the current note and can be undone in one step. Search and replacement text are literal.

Find in Folder searches supported text files on demand, including the current draft. It shows the first 1,000 matches with line numbers. Hidden files and package contents are skipped. Use the arrow keys and Return, or double-click a result.

## Multiple cursors

⌘D selects the word at the cursor. Each further ⌘D adds the next exact match of the selection and wraps at the end of the note. Option-click adds a cursor, and Option-click on an existing cursor removes it. Typing, deletion, cursor movement, Return, Tab, cut, copy, paste and the Markdown commands apply to every cursor. An edit at several cursors is one undo step. Pasting text with one line per cursor gives each cursor its own line. Escape or a plain click returns to one cursor. Text composition with an input method uses one cursor.

Continuous typing forms one undo step per word, and a run of deletions forms one step. A run ends after a pause of 2.5 seconds, a cursor move, a line break, a paste or any command.

## Writing

- Return continues list markers, numbered items, unchecked tasks, quotes and indentation. Return on an empty marker exits that level. Code fences suppress list continuation.
- Tab and Shift-Tab indent and outdent lists or selected lines. In tables with leading and trailing pipes they move between cells, skipping the alignment row. Tab on the final cell adds a row.
- Typing a bracket, double quote or backtick can surround the selection or start a pair. Backspace between matching delimiters removes the pair.
- Pasting a clipboard image saves a PNG in an `assets` folder next to the note and inserts a relative Markdown link. Ordinary ⌘V prefers text when both are available. Use ⌃⌘V to prefer the image. First save copies referenced images from the draft to the destination. Undoing the link keeps the image on disk.

## Architecture

AppKit handles the window, menus, keyboard input methods, tabs, file tree and preview. The writing surface is a custom NSView conforming to NSTextInputClient. Two Fenwick trees index paragraph UTF-16 lengths and wrapped row counts. Edits inside a paragraph update the corresponding entries. Line insertion and removal rebuild the indexes. Code fence state propagates until unchanged. The cache keeps recently shaped paragraphs, with estimated heights for unvisited wraps.

Core Text shapes each visible paragraph. The renderer rasterizes glyphs on demand, reuses their atlas entries across tabs, and submits batched Metal quads for selections, text and cursor. Drawing runs on demand. A new frame supersedes pending updates while the previous command is executing. The shader is bundled and compiled by macOS at runtime.

Preview parses the whole Markdown snapshot on a background queue to resolve references and code fences. It compares top-level blocks with the last displayed snapshot and replaces the changed span, keeping the surrounding text, tables and images in place. A table is updated as one block. The preview lays out table rows before synchronizing scroll positions. The first render, width changes and edits affecting many blocks can take longer than a local text edit.

This is an experimental editor. Mixed-direction text selection, unusual input methods and very long unbroken paragraphs need broader testing. Wrapping estimates may shift the scroll thumb while exploring new areas. Preview scroll follows the editor approximately. Undo history is bounded. The memory footprint includes Metal textures and can spike during use.

## Local builds and tests

For functional checks of session restoration, Markdown editing, search and undo, run `./build-metal.sh --check-features` and open Leaf Feature Checks.app. For the Design layout, run `./build-metal.sh --check-features --design` and open Leaf Design Feature Checks.app. Each build uses disposable notes and writes [FeatureCheck.log](../FeatureCheck.log).

Run from the textapp directory with Xcode selected.

```sh
./build-metal.sh
./build-metal.sh --check
open 'Leaf Metal Checks.app'
```

The test app starts with a disposable note, exercises input, undo, autosave, focus, split view and a 10,000-line file, then exits. [MetalCheck.log](../MetalCheck.log) records the sample counts, timings and process footprint. The original Leaf uses a different redraw benchmark, so the numbers cannot be compared directly.

Timestamps start immediately before programmatic insertion. The submission metric measures the synchronous call. The display metric uses Metal's drawable presentation callback where a timestamp is available. Neither metric measures a physical keystroke. Fewer presented samples than insertions mean some timestamps were unavailable.

For a separate random edit test, run `swiftc -O Metal/Buffer.swift Tests/main.swift -o /tmp/LeafBufferTest && /tmp/LeafBufferTest`.


To check incremental preview, scrolling through wrapped tables at different widths, and local images without opening a window, run from the project directory.

```sh
swiftc -D METAL_EDITOR -O -import-objc-header Sources/Markdown.h Sources/Syntax.swift Sources/Editor.swift Sources/Preview.swift Metal/Formula.swift Tests/PreviewTests.swift -lcmark-gfm -o /tmp/LeafPreviewTests
/tmp/LeafPreviewTests
```

## Leaf Metal Design

`./build-design.sh` builds **Leaf Metal Design.app** from the same sources with the `DESIGN` flag. The app has its own settings domain, `local.textapp.LeafMetalDesign`. The layout code is in `Metal/Design.swift`.

By default, tabs appear above the folder tree. Turn on **Settings (⌘,) → Appearance → Horizontal tabs** to move tabs, New Note and Quick Open to the header. The sidebar then shows just the folder. ⌘B hides the folder while keeping the top tabs visible. Scroll across the tabs or use the down arrow to see all open tabs when they overflow. Focus mode hides both layouts.

The window around the note is slightly darker than the note. Focus mode uses the editor's own colour for the whole window. **Settings (⌘,) → Writing → Limit line width** keeps lines within the Focus width and centres the text outside focus mode. It starts on.

### Untitled notes are never lost

An untitled note is a real file in `~/Library/Application Support/<bundle id>/Drafts`, written 1.5 seconds after typing pauses, with a recovery snapshot after half a second. Leaf reopens it at every launch until you save it to a file or delete it. Quitting never asks about untitled notes, including those in extra windows, which come back as tabs in the main window. After a crash, Leaf restores the text typed just before it and reopens every untitled note that has text, even when the saved tab list is older than the note. Only closing the tab and choosing Delete, or closing an empty untitled note, removes one.

## Leaf Metal Experimental

`./build-experimental.sh` builds **Leaf Metal Experimental.app** with the `DESIGN` and `EXPERIMENT` flags. It is Leaf Metal Design with design ideas on trial, and has its own settings domain, `local.textapp.LeafMetalExperimental`. The code is in `Metal/Experiment.swift`. Features and shortcuts are the same.

- A footer shows the note's place in the folder, its word count and reading time. Focus mode hides it.
- The note has a soft shadow instead of an outline, and more room above the first line.
- The sidebar hides the `.md` extension and uses small capitals for section labels.
