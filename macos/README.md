# Prev Tabs for macOS

Install **Prev Tabs.app** in Applications. The universal app runs on Apple Silicon and Intel Macs running macOS 13 or later. It has a separate identity from Apple's Preview. This prerelease uses an ad hoc signature and has no Apple notarization. Finder may ask for confirmation before it opens the app.

## Read

Open several PDFs from Finder, drop them on the window, or press Command-O or Command-T. Select a tab with the mouse, Control-Tab or Control-Shift-Tab. Drag to reorder. Command-W closes one tab. Command-Shift-W closes the window.

With one PDF open, the top strip stays out of the way. View → Always Show Tab Bar keeps it visible. Change its location in View → Tab Position or by right-clicking a tab. In Left mode, hover over a page miniature to reveal document names and reading positions. The rail floats over the page without changing the zoom.

The sidebar button and the small page-edge handle toggle the current document's sidebar. Use its menu for thumbnails, the outline, annotations and bookmarks. Command-Option-1 hides the sidebar. Command-Option-2 shows page thumbnails. Command-D bookmarks the current page. The last page and bookmarks are stored locally by path. Documents do not reopen automatically.

Each tab has its own page, zoom, selection, search, sidebar and edit history. Use Command-F to search, Command-G to advance, and Results for the list. Use Command-Option-G to jump to a page. Choose single page, continuous scroll or two-page reading from View. You can customize the toolbar.

## Mark up

Select text before highlighting, or enable the highlighter and drag through a line. Shift-Command-A toggles the markup bar. It includes drawing, shapes, text, notes, cropping and an eraser. Undo and redo are separate for each tab. Command-S saves to the original. Export as PDF writes a separate file. If the original has changed on disk, export your edits to a new name. Use copies for protected and digitally signed PDFs.

The Mac reader uses AppKit and PDFKit. File → Open in Prev Tools opens the document in the fork's original Rust and MuPDF editor for additional actions. Finish those edits before switching back to the native reader. Images and Markdown open in Prev Tools. The original Windows app remains separate.

## Build

Run the following from the repository root on a Mac with Xcode 26.

```sh
bash macos/prepare-engine.sh
bash macos/build.sh
bash macos/test.sh
RUNNER_TEMP="$(mktemp -d)" bash macos/disk.sh
```

The first command verifies our [universal Beta 1 bundle](https://github.com/yszhengys/prev/releases/tag/tabs-v2.5.0-beta.1) by SHA-256. It supplies the nested Prev Tools app, the existing file types and the app icon. The editor's [exact source](https://github.com/yszhengys/prev/tree/0f6f8386013ec9753e70491479450b93fe86bbc6) and [build recipe](../.github/workflows/mac-universal.yml) are available here. To build offline, set PREV_ENGINE to a universal Prev Tabs app built from that revision. Keep the editor's notices and the [AGPL license](../LICENSE) with the application.
