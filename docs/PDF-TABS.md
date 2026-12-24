# PDF tabs

Design proposal for [this fork](https://github.com/yszhengys/prev/tree/feature/pdf-tabs) · macOS on Apple Silicon and Windows x64

Open a book, an exercise sheet and a solution set in one window. Move between them without losing the paragraph, search match or annotation in any of them. Keep the PDF page central, with the compact controls of Preview and the familiar tab behavior of a browser.

## Reading and navigation

| Action | Expected behavior |
| --- | --- |
| Open several PDFs | Keep the selection order. Open one tab per file in the originating window. Finder, Explorer and command-line opens target the last focused PDF window, creating one when needed. |
| Open a file again | Focus its existing tab, even in another window. Compare canonical paths. Distinguish identically named files using their parent folders. |
| Select Top or Left in View | Move the same tabs immediately. Keep the active file, order and reading position. Remember the layout across launches. Top is the initial default. |
| Open from the tab bar | The plus button opens a multi-file picker. Dropping files on the bar opens tabs. Canceling the picker leaves the window alone. |
| Drag within the bar | Reorder tabs without changing the active document. Keep the active tab visible when the list overflows. |
| Close a tab | Close only the chosen document. Prefer the tab to its right, then the one to its left. Closing a background tab leaves the selection alone. Closing the last tab returns to the start view. |

The top strip sits above the document toolbar and scrolls horizontally. The left list can collapse and scroll vertically. File tabs stay distinct from page thumbnails, the outline, notes and bookmarks. In narrow windows, collapse the file list before obscuring the page. Keep the existing drop behavior inside the PDF canvas and thumbnail pane. Use system colors, a visible keyboard focus ring and an accessible name for each close button.

## Keyboard defaults

| Action | macOS | Windows |
| --- | --- | --- |
| Open PDFs | Command+O or Command+T | Ctrl+O or Ctrl+T |
| Next or previous tab | Control+Tab or Control+Shift+Tab | Ctrl+Tab or Ctrl+Shift+Tab |
| Close active tab | Command+W | Ctrl+W |
| Close the window | Command+Shift+W | Ctrl+Shift+W |

Keep plain Tab and Shift+Tab for focus traversal. Preserve the existing fit shortcut on Command/Ctrl+9. Respect custom key bindings, use the same actions in the native macOS menus and avoid stealing input from dialogs and text fields.

## Implementation order

1. **Isolate document state.** Start in [app.rs](../crates/prev/src/app.rs). Introduce a PDF tab collection with stable, non-reused IDs, an ordered list and a selected ID. Retain one [PdfWindow](../crates/prev/src/pdf/window.rs) per tab. Keep window geometry and OS handles on the host window. Leave the image, SVG, text and Markdown paths intact.
2. **Route work to its owner.** Carry the window and tab IDs on asynchronous messages, drag sources and delayed effects. Dispatch user commands to the selected tab. Deliver loads, searches, renders, saves and assistant responses to their originating document, even after a switch or reorder. Discard late results for closed IDs. Never retarget a pending edit or tool call to another file.
3. **Protect edits.** Track pending writes per document. On tab close, window close or quit, flush pending edits and wait for the final result. Keep failed saves visible and recoverable. Do not allow a stale save to clear a newer edit. Avoid a second writable copy during close and reopen.
4. **Connect the views.** Render only the selected viewer. Restore its scroll anchor, zoom mode, search selection, undo history and sidebar. Recompute the available page area and translate drop coordinates when the strip moves. Bound inactive render caches without evicting unsaved changes.
5. **Integrate and package.** Add a backward-compatible layout preference in [settings.rs](../crates/prev-store/src/settings.rs). Wire [shortcuts](../crates/prev/src/shortcuts.rs) and the [Mac menus](../crates/prev/src/menu_macos.rs). Keep new source, documentation and default UI strings in English. Retain the existing localization infrastructure.

## Acceptance checks

- [ ] Open three PDFs at once. At 150% on page 12 of A, switch to page 3 of B at fit width, move the tabs to the left, reorder them and return to A. The same paragraph and zoom are visible.
- [ ] Reopen A from the OS, then open a different file with the same name. Only the second operation adds a tab.
- [ ] Start a slow search or unlock a password-protected file. Switch tabs before completion. Results and prompts belong only to the source file.
- [ ] Annotate two files, close one during autosave, then quit. Reopen both and verify the edits. Simulate a failed write and verify that retry is possible without losing the edit.
- [ ] Exercise keyboard focus, replacement of a closed foreground tab, closing a background tab, the last tab, and rapid close/reopen with a delayed render pending.
- [ ] Test both layouts with 20 tabs, long Unicode names, dark mode, high DPI, full screen and narrow windows. Measure memory after repeated switches and closes.
- [ ] Confirm that drops on the strip open files while drops on thumbnails still support page insertion. Check search, print, export and non-PDF windows for regressions.
- [ ] Run formatting, Clippy and workspace tests. Build the ARM64 Mac app and disk image plus the Windows x64 portable package. Smoke-test opening, switching and closing in each app.

## Build and scope

Develop on `feature/pdf-tabs`. Keep `main` aligned with [upstream](https://github.com/scrambletools/prev). The reference revision is [5538135](https://github.com/scrambletools/prev/commit/5538135ab6a5af4cc2e42b7c8d24544f1a4bdea3). Use the existing [CI workflow](../.github/workflows/ci.yml) and compare against the [unmodified baseline](https://github.com/yszhengys/prev/actions/runs/51636159807). A baseline build does not validate tab behavior.

Use development builds alongside stock prev. Keep the [upstream license](../LICENSE) and attribution. Session restore after quitting, tab groups, cross-window tab dragging, signing and public releases are separate decisions.
