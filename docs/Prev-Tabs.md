# Prev Tabs

Prev Tabs puts multiple PDFs in a single native window. Each document keeps its own reading position, zoom, search, thumbnail pane, annotations and undo history. Other file types use the original prev windows.

## Install

Get both packages from [the fork's releases](https://github.com/yszhengys/prev/releases).

- **Apple Silicon Mac** — Open `Prev-Tabs-macOS-arm64.dmg` and drag **Prev Tabs** into Applications. This build uses an ad hoc signature and has no Apple notarization.
- **Windows x64** — Extract every file from `Prev-Tabs-Windows-x64.zip` into one folder. Launch `prev.exe` there. Keep its DLLs beside the executable. This portable build has no publisher certificate.

Both builds keep development preferences separate from the installed production release of prev. They use the development profile if you have already run a development build. The tab position is saved across launches. Documents do not reopen automatically.

## Reading

Select multiple PDFs in the Open dialog, click **+** or drop files on the tab strip. Opening an existing path again selects its tab. Drag a title over another tab to reorder it. Click its close button or middle-click the tab to close it.

Click the small down arrow beside the sidebar icon and choose **Top** or **Left** under **Tab Position**. The same options are available by right-clicking the strip. On macOS use **View → Tab Position**. Hover over the narrow left rail for names, page numbers, zoom and close buttons. Move back over the page to retract it. The rail covers the document temporarily and leaves the page size unchanged.

The sidebar icon shows or hides the current PDF's thumbnails. The small handle halfway down the page edge also closes or reopens them. On narrow windows the pane covers part of the page. Click a thumbnail, click outside or press Escape to dismiss it.

| Task | macOS | Windows |
| --- | --- | --- |
| Open one or more PDFs | Command+O or Command+T | Ctrl+O or Ctrl+T |
| Cycle forward or backward | Control+Tab or Control+Shift+Tab | Ctrl+Tab or Ctrl+Shift+Tab |
| Toggle thumbnails | Command+Option+2 | Ctrl+Alt+2 |
| Hide sidebar | Command+Option+1 | Ctrl+Alt+1 |
| Close the current tab | Command+W | Ctrl+W |
| Close the PDF window | Command+Shift+W | Ctrl+Shift+W |

Annotations use prev's in-place autosave. When closing, the app waits for pending edits and saves. If a write fails, the tab stays open. Resolve the file access problem, then close the tab again to retry. Test on copies before using the prerelease with important documents.

## Build and test

The [desktop workflow](../.github/workflows/desktop-tabs.yml) contains the full dependency list and build commands. Development builds leave `PREV_PRODUCTION` unset. Use `cargo run -p prev -- first.pdf second.pdf` for a local run. Run `cargo test -p prev --test tabbed_pdf` for MuPDF round-trip tests and `cargo test --workspace` for the full suite.

The fork keeps the [upstream license](../LICENSE). [Upstream source and contributors](https://github.com/scrambletools/prev) · [Design study](PDF-TABS.md)
