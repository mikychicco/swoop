# Swoop

[![CI](https://github.com/mikychicco/swoop/actions/workflows/ci.yml/badge.svg)](https://github.com/mikychicco/swoop/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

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
   FileInspector: name words · text (PDF, Word, txt; OCR for images and scans) · "Where from" download domain · dates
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
data. Below: one Mac's `~/Projects` folder, 809 destination folders, read-only.

**Documents, images, archives, media** (what lands on a Desktop), 614 files, k-fold:

| Method | Right folder, 1st pick | In top 3 | Right project |
|---|---|---|---|
| Folder names only (what most tools match on) | 7% | 15% | 29% |
| + files inside folders | 47% | 62% | 80% |
| **+ embeddings & habits (Swoop)** | **46%** | **63%** | **80%** |

By type (Swoop, right folder, 1st pick): Word/Pages 63% (38 files) · PDF 52% (193) ·
Spreadsheets 50% (32) · Slides 50% (12) · Audio/Video 57% (7) · Images 40% (316, now with
on-device text recognition) · Archives 38% (16).

**Is the confidence honest?** Share of files covered, and how often Swoop is right there:

| Swoop says | Covers | Right |
|---|---|---|
| at least 50% sure | 34% of files | 74% |
| at least 70% sure | 16% of files | 84% |
| at least 90% sure | 1% of files | 100% |

Notifications are sent from 60%. Auto-move (off by default) needs 95% *and* three earlier
confirmations of that folder.

**Harder test: the newest files.** The newest 20% of files (123), trained only on older ones:

| Method | Right folder, 1st pick | In top 3 | Right project |
|---|---|---|---|
| Folder names only | 2% | 2% | 15% |
| **Swoop** | **26%** | **36%** | **87%** |

By type in this test: PDF 57% · Word/Pages 61% · Images 6%.

This test is harsher than real use. About half of those files belong to folders that were
empty or did not exist yet at the simulated moment, so no method can place them. On these files
the high-confidence suggestions are still often wrong (at least 50% sure covers 23% of files,
right only 14%). That is the next thing to improve.

Before the latest work the same tests gave: k-fold Swoop 43% / 59% / 74% (Images 34%);
newest-files Swoop 15% / 28% / 54%.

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
- **Agents have the same limits.** Through `swoop mcp` an agent may move only files inside the
  watched folders, and only into project folders Swoop indexes. Its moves go into the same
  history and Undo, marked as made by an agent.
- **Local only.** No network code. Text extraction (PDFKit), text recognition in screenshots,
  photos of documents and scanned PDFs (Apple Vision), embeddings (NaturalLanguage) and storage
  (SQLite) are all on-device. Recognised text is kept only in memory, never saved.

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
To start Swoop when you log in, turn on **Open at login** in Settings.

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
| `swoop mcp [--roots a,b] [--folders a,b]` | MCP server for AI agents: suggest, move, undo, history |

### Use Swoop from an AI agent (Claude Code)

Swoop can run as an MCP server, so an agent can ask where a file goes and file it for you.
Register it once:

```bash
claude mcp add swoop -- <path>/build/swoop mcp
```

Add `--roots` (project folders) and `--folders` (watched folders) after `mcp` to override the
app's settings. Safety limits:

- An agent may move only files inside the watched folders (Desktop, Downloads or the ones you chose).
- It may move them only into project folders Swoop indexes.
- Its moves go into the same history and Undo as the app, and are marked as made by an agent.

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
| `Sources/SwoopCLI/` | The `swoop` command, including `swoop mcp` (MCP server for AI agents) |
| `Tests/SwoopCoreTests/` | 60 tests, including the full pipeline on demo folders and crash recovery |

## Roadmap

- Better cold start for new, nearly empty folders.
- Apple's on-device language model for close calls (needs Xcode and the macOS 26 SDK).
- App Intents, so Shortcuts can ask "where does this go?". They need Xcode, because the metadata tool ships only with Xcode.
- Sandboxing with security-scoped bookmarks for distribution.

## License

Apache-2.0, see [LICENSE](LICENSE). Copyright 2026 Michele Balsamo.
