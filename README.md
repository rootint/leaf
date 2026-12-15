# Leaf

Open [Leaf.app](Leaf.app) on this Mac. The first launch uses the Notes folder next to the app. Choose a different folder with ⇧⌘O. Notes are UTF-8 files. Leaf remembers the last folder, last note and writing preferences.

| Keys | Action |
| --- | --- |
| ⌘N | Choose a name and create a Markdown note |
| ⌘O / ⇧⌘O | Open file / folder |
| ⌘P | Filter files in the folder, use arrows and Return |
| ⌘W | Close current tab |
| ⌘S / ⇧⌘S | Save / Save As |
| ⌘F | Find in the current document |
| ⌘B | Toggle sidebar |
| ⇧⌘V | Toggle reading view |
| ⌥⌘V or ⌘K then V | Toggle split preview. Drag the divider to resize. |
| ⇧⌘F or ⌘K then Z | Focus mode. Escape restores the workspace. |
| ⌃⌘F | macOS full screen |
| ⌘, | Font, weight, size, line height, ligatures, focus width, theme and preview scroll |
| ⌘= / ⌘− | Increase / decrease font size |

## Editing

The editor uses AppKit and TextKit 2, with display-only Markdown syntax colors. Comic Code Ligatures is the default when installed. Autosave runs after a short pause and periodically during continuous typing. Before writing, Leaf checks for changes on disk. Save As keeps both versions in a conflict. Avoid editing the same file concurrently in multiple apps. The six most recently used tabs keep their editor and undo history in memory. Other tabs reopen from disk.

## Preview

Preview uses macOS's cmark-gfm library with a small local declarations header. Rendering uses a separate read-only AppKit text view with native tables. The system library interface may change in a future macOS release. No network downloads are required. Preview parses a snapshot on a serial queue, and updates the displayed attributed string on the main thread. Large previews can take longer. Scrolling follows the editor proportionally.

Drag a local PNG, JPEG, GIF, TIFF, BMP, HEIC or WebP file into the source editor. Leaf inserts a link and leaves the original image in place. Local images are downsampled and limited to a 24 MiB decoded budget per preview. Remote, missing or over-budget images show a placeholder. HTML is shown as text. Use trusted documents when previewing local file references.

## Build and checks

Run `./build.sh` in this directory with Xcode selected. It creates a locally signed, optimized app for this Mac. Quit and reopen Leaf to use a new build. No package manager is required.

For the opt-in test app run `./check.sh` and open LeafChecks.app. It opens a temporary test note, performs checks and exits. [Check.log](Check.log) contains the latest results. A successful run ends with PASS for autosave and the remaining integration checks. Timings cover programmatic inserts and AppKit redraw work. They exclude hardware input, compositor scheduling and physical display latency. Footprint samples are from macOS task_vm_info. They include allocations made by the test itself.
