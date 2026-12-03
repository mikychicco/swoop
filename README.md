# Swoop

**Files find their way home.** A macOS menu bar app that watches your Desktop and Downloads and
suggests, file by file, which of *your own* project folders each new file belongs in. One key
press moves it. Every move can be undone. Nothing leaves your Mac.

<img src="docs/panel.png" width="400" alt="The Swoop panel: each new file with its three most likely project folders, a confidence bar and the reason for each suggestion">

## Why

Keeping files on the Desktop is practical: people use it as a to-do pile. Filing them later is the
chore. As of late 2026 no tool does the whole job:

| | Watches Desktop/Downloads | Files into *your* folders | Learns from what's inside folders | Asks per file, with undo |
|---|---|---|---|---|
| Hazel, Forel (rules) | ✓ | only via hand-written rules | – | – (acts silently) |
| Sparkle, Zush, Sortio… (AI) | ✓ / scheduled | mostly invent their own categories | – | batch previews |
| Claude Cowork | on a timer only | if the prompt describes them | re-reads each run | plan approval |
| Google Drive "Organize" | cloud files, on click | ✓ | undisclosed | ✓ |
| **Swoop** | **✓ (FSEvents)** | **✓** | **✓** | **✓** |

The research behind this table, with sources: [docs/research-landscape.md](docs/research-landscape.md)
(raw notes in [docs/research-notes/](docs/research-notes/)).

## How it works

```
Desktop / Downloads ──FSEvents──▶ stable? (size unchanged 2 s, not .crdownload/.part)
                                      │
                                      ▼
                     Desktop file still in use? ──yes──▶ wait until untouched for 6 h
                                      │ no
                                      ▼
   FileInspector: name words · text (PDF, Word, txt) · "Where from" download domain · dates
                                      │
                                      ▼
   Scorer ranks every folder under your project roots:
     BM25F word match over folder name, path, file names inside, text inside, learned words
     + nearest file inside the folder ("Like “Fattura_Bluefin_07.pdf”")
     + on-device sentence embeddings (Apple NaturalLanguage), only when a folder stands out
     + habits: which download domains you filed where, file-type mix, recent activity
     → confidence via softmax with a "none of these" option
                                      │
                                      ▼
   Menu bar panel + notification:  1 / 2 / 3 move · K keep here · C choose · ⌘Z undo
                                      │
                                      ▼
   Mover: journal row first, then a same-disk rename; the decision feeds learning at once
```

Design choices worth noting:

- **Your folders, not invented categories.** Destinations are the existing subfolders of the
  project roots you choose. Code projects (`package.json`, `Package.swift`, mostly source files)
  are destinations but Swoop never files into their insides. A git repo of *documents* is
  indexed like any folder tree.
- **Folders are known by their contents.** A folder called `2025` that holds the Northwind
  project gets Northwind files. Folder-name matching, which most tools rely on, can't do that.
- **The Desktop is a reminder, so Swoop waits.** Research on how people manage files (Malone
  1983; Barreau & Nardi 1995) shows desktop files are often deliberate reminders. Swoop only
  suggests a Desktop file once it has been untouched for a while (default 6 hours). Downloads are
  suggested as soon as they finish.
- **Every suggestion explains itself:** shared words, the most similar file already there,
  "3 earlier downloads from acme.com filed here".

## Accuracy on real folders

`swoop eval` hides files you already filed, asks Swoop where each belongs, and checks the
answer against where it really is. Ground truth is free, so accuracy is measured on your own
data. Below: one real Mac, 904 destination folders, read-only.

**Documents, images, archives, media** (what lands on a Desktop), 673 files, 5-fold:

| Method | Right folder, 1st pick | In top 3 | Right project |
|---|---|---|---|
| Folder names only (what most tools match on) | 7% | 15% | 23% |
| + files inside folders | 44% | 58% | 72% |
| **+ embeddings & habits (Swoop)** | **46%** | **60%** | **75%** |

By type (Swoop): Word/Pages 68% · PDF 57% · Spreadsheets 50% · Slides 50% · Images 34%
(no text recognition yet).

**Is the confidence honest?** When Swoop says it is at least 50% sure, it is right 77% of the
time; at least 70%: 86%; at least 90%: 91%. Notifications are sent from 60%. Auto-move
(off by default) needs 95% *and* three earlier confirmations of that folder.

**Harder tests, reported as they are:**

| Test | Folder names only | Swoop 1st pick | Swoop top 3 |
|---|---|---|---|
| Newest 20 % of documents, trained only on older ones (135 files) | 1% | 13% | 24% |
| All file types incl. notes and code in repos (4,346 files, names only) | 3% | 19% | 28% |

The newest-files test is the weak spot: recent files often land in folders that are new and
nearly empty, so there is little to learn from. That is the first thing to improve.

On the bundled demo folders (`swoop demo`) the scores are near 100%. They are generated, so
treat them as a smoke test, not a claim.

## Safety model

- **Never deletes, never overwrites.** Moves are same-disk renames. A name clash becomes
  `name (2).pdf`. A destination on another disk is refused with an explanation.
- **Journal first.** Each move is written to SQLite as `pending` before the file system is
  touched, then marked `done`. After a crash, `reconcile()` checks every pending move against the
  disk and repairs its status. It never moves anything by itself.
- **Undo** puts the last move back and lists the file again. If a new file took the old name,
  the restored file gets `(2)` instead of replacing it. If you moved a filed file on by hand,
  that move is marked "can't be undone" and Undo continues with older moves.
- **Finished files only.** A file is considered only after its size stays the same for two
  checks in a row; partial downloads (`.crdownload`, `.part`, `.download`) and installers are skipped.
- **Human in the loop by default.** Auto-move is off. "Keep here" hides a file for 7 days.
- **Local only.** No network code. Text extraction (PDFKit), embeddings (NaturalLanguage) and
  storage (SQLite) are all on-device.

## Build and run

Needs macOS 14+ and the Swift 6 toolchain (Command Line Tools are enough, Xcode is not required).

```bash
scripts/build-app.sh
```

```bash
open build/Swoop.app
```

On first launch, pick your project folders. macOS asks once for access to Desktop and Downloads;
if access is denied, the panel says so and links to the right System Settings page.

Tests:

```bash
swift test
```

## Command line

```bash
build/swoop demo /tmp/swoop-demo
```

| Command | What it does |
|---|---|
| `swoop demo <dir>` | Create fictional Projects/Desktop/Downloads to play with |
| `swoop scan --roots ~/Projects` | Dry run: where would each Desktop/Downloads file go? Moves nothing |
| `swoop suggest <file> --roots ~/Projects` | Ranked folders for one file, with reasons |
| `swoop eval --roots ~/Projects [--split chrono] [--types all]` | Accuracy on your own folders |
| `swoop watch --roots ~/Projects` | Live dry run |
| `swoop history` / `swoop undo` | The app's move log and undo |

## Code map

| Path | Role |
|---|---|
| `Sources/SwoopCore/` | All logic, no UI, strict Swift 6 concurrency, zero dependencies |
| · `Tokenizer`, `FileInspector` | Words from names and text, download source, dates |
| · `FolderIndexer` | Destination folders and what each contains |
| · `Scorer` | Hybrid ranking, confidence, explanations |
| · `Engine` | Actor tying watcher, index, ranking, moves and learning together |
| · `Mover`, `Journal` | Safe moves, undo, crash recovery, decision log (SQLite) |
| · `FolderWatcher`, `Policy` | FSEvents on a serial queue; when a file may be suggested |
| · `Evaluator`, `DemoCorpus` | Replay accuracy harness; fictional demo folders |
| `Sources/SwoopApp/` | SwiftUI menu bar app, notifications, settings |
| `Sources/SwoopCLI/` | The `swoop` command |
| `Tests/SwoopCoreTests/` | 31 tests, including the full pipeline on demo folders and crash recovery |

## Roadmap

- Text recognition in screenshots and scans (Vision) to lift image accuracy.
- Better cold start for new, nearly empty folders.
- Apple's on-device language model for close calls (needs Xcode and the macOS 26 SDK).
- App Intents and a small local MCP server, so Shortcuts and AI agents can ask "where does this go?".
- Sandboxing with security-scoped bookmarks for distribution.
