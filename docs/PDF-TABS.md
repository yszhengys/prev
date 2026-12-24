# PDF tabs

Design study for [this fork](https://github.com/yszhengys/prev/tree/feature/pdf-tabs) · macOS on Apple Silicon and Windows x64

Open a book, an exercise sheet and a solution set in one window. Move between them without losing the paragraph, search match or annotation in any of them. Keep the PDF page central, with the compact controls of Preview and the familiar tab behavior of a browser.

[Interactive layout study](prev-tabs-study.html) · Download the HTML file and open it in a desktop browser. The study uses sample pages and starts with the tabs on the left to demonstrate hover. It remembers the last layout you chose. For the native app, see the [desktop guide](Prev-Tabs.md) and [prerelease builds](https://github.com/yszhengys/prev/releases).

## Reading and navigation

| Action | Expected behavior |
| --- | --- |
| Open several PDFs | Keep the selection order. Open one tab per file in the originating window. Finder, Explorer and command-line opens target the last focused PDF window, creating one when needed. |
| Open a file again | Focus its existing tab, even in another window. Compare canonical paths. Distinguish identically named files using their parent folders. |
| View → Tab Position | Choose Top or Left. The same tabs move immediately. Keep the active file, order, reading position and zoom. Remember the layout across launches. Keep Top as the first-run default for the desktop app. |
| Open from the tab bar | The plus button opens a multi-file picker. Dropping files on the bar opens tabs. Canceling the picker leaves the window alone. |
| Drag within the bar | Reorder tabs without changing the active document. Keep the active tab visible when the list overflows. |
| Close a tab | Close only the chosen document. Prefer the tab to its right, then the one to its left. Closing a background tab leaves the selection alone. Closing the last tab returns to the start view. |

## Window layout

Use a single compact toolbar in the style of macOS Preview. Place a sidebar icon with a small chevron beside the window controls, followed by the document title and a quiet page count. Group navigation, zoom, bookmark and search controls on the trailing side. Use monochrome icons, system colors, restrained selection highlights and a neutral background around the white page.

Split the control next to the window buttons into two targets. The sidebar icon toggles page thumbnails in a single click. The small down chevron opens **View**, which retains the **Thumbnails** and **Tab Position** options. Mirror the checked position choices in the native View menu and on right-clicking the tab bar. Keep position controls out of the permanent toolbar.

### Page thumbnails

- Put a small inward chevron halfway down the thumbnail divider. When the pane closes, leave the reverse chevron at the left edge of the reading area so it can be reopened without visiting the toolbar.
- Keep thumbnail visibility separate from the document rail. Each open PDF remembers its own preference. Keep the page mounted when toggling and preserve its reading anchor, page number and zoom. Bring the current thumbnail into view on reopening.
- Keep both controls, their accessible names and the View checkmark synchronized. Disable the toolbar toggle and hide the edge control when no PDF is open.
- On a narrow screen, show thumbnails over the document. Selecting a page, tapping the document or pressing Escape closes the overlay. Keyboard commands must leave text entry and modal dialogs alone.

### Left tabs

- Reserve a narrow rail along the left edge, about 54 logical pixels wide. Show a distinct document icon for every file, a visible active indicator and an add button. Keep rows aligned in both states.
- After a 90 ms hover, expand the rail over the adjacent content to about 264 logical pixels, capped by the available window width. Show the filename, current page, zoom and close button. Leave a path to the reading area on small screens.
- Start a 220 ms grace period when the pointer leaves. Re-entry cancels the pending collapse. Ignore brief pointer crossings. Keep the rail open during tab drags, keyboard navigation and an open file picker. Escape dismisses the expanded rail. Touch users can tap the rail and tap outside to collapse it.
- Keep the PDF viewport and thumbnail pane fixed throughout. Never trigger a fit-width recalculation just because the rail expands. The overlay owns pointer events within its visible bounds. Do not pass a file drop through it to the page underneath.
- Animate the overlay width in about 165 ms and honor reduced motion. Support keyboard focus, arrow navigation, accessible labels and vertical scrolling when tabs overflow. A click alone must not pin the panel open.

### Top tabs

Place the horizontal strip below the unified toolbar. Keep the active tab visible, let overflowing tabs scroll and keep the add button accessible. Preserve document state when switching between layouts.

## Keyboard defaults

| Action | macOS | Windows |
| --- | --- | --- |
| Open PDFs | Command+O or Command+T | Ctrl+O or Ctrl+T |
| Toggle page thumbnails | Command+Option+2 | Ctrl+Alt+2 |
| Hide the document sidebar | Command+Option+1 | Ctrl+Alt+1 |
| Next or previous tab | Control+Tab or Control+Shift+Tab | Ctrl+Tab or Ctrl+Shift+Tab |
| Close active tab | Command+W | Ctrl+W |
| Close the window | Command+Shift+W | Ctrl+Shift+W |

Keep plain Tab and Shift+Tab for focus traversal. Preserve the existing fit shortcut on Command/Ctrl+9. Respect custom key bindings, use the same actions in the native macOS menus and avoid stealing input from dialogs and text fields.

## Implementation order

1. **Isolate document state.** Start in [app.rs](../crates/prev/src/app.rs). Introduce a PDF tab collection with stable, non-reused IDs, an ordered list and a selected ID. Retain one [PdfWindow](../crates/prev/src/pdf/window.rs) per tab. Keep window geometry and OS handles on the host window. Leave the image, SVG, text and Markdown paths intact.
2. **Route work to its owner.** Carry the window and tab IDs on asynchronous messages, drag sources and delayed effects. Dispatch user commands to the selected tab. Deliver loads, searches, renders, saves and assistant responses to their originating document, even after a switch or reorder. Discard late results for closed IDs. Never retarget a pending edit or tool call to another file.
3. **Protect edits.** Track pending writes per document. On tab close, window close or quit, flush pending edits and wait for the final result. Keep failed saves visible and recoverable. Do not allow a stale save to clear a newer edit. Avoid a second writable copy during close and reopen.
4. **Connect the views.** Render only the selected viewer. Restore its scroll anchor, zoom mode, search selection, undo history and sidebar. Recompute the available page area when the layout changes. Reserve only the collapsed rail width, and handle hover as an overlay. Translate drop coordinates before forwarding them. Bound inactive render caches without evicting unsaved changes.
5. **Integrate and package.** Add a backward-compatible layout preference in [settings.rs](../crates/prev-store/src/settings.rs). Wire [shortcuts](../crates/prev/src/shortcuts.rs) and the [Mac menus](../crates/prev/src/menu_macos.rs). Keep new source, documentation and default UI strings in English. Retain the existing localization infrastructure.

## Manual acceptance checklist

These scenarios describe the full design target. The beta uses one shared PDF window. The [desktop workflow](../.github/workflows/desktop-tabs.yml) exercises the cases encoded in [the viewer tests](../crates/prev/tests/tabbed_pdf.rs), [the interaction script](../scripts/test-desktop-x11.py) and [the package smoke tests](../scripts/test-desktop.py). Keep the remaining exploratory checks separate from the automated results.

- [ ] Hide thumbnails with the toolbar icon and reopen them using the divider. Repeat in both tab layouts and on a narrow screen. Confirm the document, page, scroll anchor and zoom stay unchanged. Verify independent state across files and confirm that the small down chevron opens View without toggling thumbnails.

- [ ] Hover over the collapsed rail and move across the expanded rows, then return to the page. Verify that the filename and close button appear, the panel retracts and page bounds, scroll, zoom and selection stay fixed.
- [ ] Verify that brief crossings do not open the panel and brief exits do not close it. Check keyboard focus, drag outside the panel, touch dismissal, reduced motion and Escape.
- [ ] Verify that no permanent Top or Left switch is visible. Choose both layouts from View and from the tab context menu. Reopen the app and check the saved choice.

- [ ] Open three PDFs at once. At 150% on page 12 of A, switch to page 3 of B at fit width, move the tabs to the left, reorder them and return to A. The same paragraph and zoom are visible.
- [ ] Reopen A from the OS, then open a different file with the same name. Only the second operation adds a tab.
- [ ] Start a slow search or unlock a password-protected file. Switch tabs before completion. Results and prompts belong only to the source file.
- [ ] Annotate two files, close one during autosave, then quit. Reopen both and verify the edits. Simulate a failed write and verify that retry is possible without losing the edit.
- [ ] Exercise keyboard focus, replacement of a closed foreground tab, closing a background tab, the last tab, and rapid close/reopen with a delayed render pending.
- [ ] Test both layouts with 20 tabs, long Unicode names, dark mode, high DPI, full screen and narrow windows. Measure memory after repeated switches and closes.
- [ ] Confirm that drops on the strip open files while drops on thumbnails still support page insertion. Check search, print, export and non-PDF windows for regressions.
- [ ] Run formatting, Clippy and workspace tests. Build the ARM64 Mac app and disk image plus the Windows x64 portable package. Smoke-test opening, switching and closing in each app.

## Build and scope

Develop on `feature/pdf-tabs`. Keep `main` aligned with [upstream](https://github.com/scrambletools/prev). The reference revision is [5538135](https://github.com/scrambletools/prev/commit/5538135ab6a5af4cc2e42b7c8d24544f1a4bdea3). Use the [desktop workflow](../.github/workflows/desktop-tabs.yml) and compare against the [unmodified baseline](https://github.com/yszhengys/prev/actions/runs/51636159807). A baseline build does not validate tab behavior.

Use development builds alongside stock prev. Keep the [upstream license](../LICENSE) and attribution. The public beta uses an ad hoc signature on macOS and an unsigned portable executable on Windows. Session restore after quitting, tab groups and cross-window tab dragging are outside the beta scope.
