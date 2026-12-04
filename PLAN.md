# Swoop — MVP build plan

> This is the original MVP plan; the README is the current reference for features and commands.

Swoop is a macOS menu bar app. It watches Desktop and Downloads and suggests, file by file,
which of the user's EXISTING project folders each new file belongs in. The user approves with
one click or key; every move can be undone. Nothing leaves the Mac.

Source: research report "AI desktop file sorter landscape" (Nov 2026). The gap it fills: no
shipping tool combines (1) continuous watching, (2) the user's own folders as targets,
(3) matching on folder *contents* not just folder names, (4) per-file suggestions with undo,
(5) a published accuracy number.

## Constraints

- Toolchain: Swift 6.1 Command Line Tools only (no Xcode, macOS 15.5 SDK). So: SwiftPM only,
  no FoundationModels framework, Swift Testing (not XCTest). The `.app` bundle is assembled by
  a shell script and ad-hoc signed.
- Zero third-party dependencies (system SQLite3, NaturalLanguage, PDFKit, CoreServices).
- Never delete user files. Never overwrite. Every move journaled before it happens.
- Real user folders are only ever read (dry run). Tests use temp directories.
- Auto-move is OFF by default.

## Package layout

```
Swoop/
  Package.swift                 swift-tools-version 6.0, macOS 14+
  Sources/SwoopCore/           library, all logic, fully testable
  Sources/SwoopCLI/            CLI executable `swoop` (demo, scan, suggest, eval, index, watch, history, undo)
  Sources/SwoopApp/            SwiftUI MenuBarExtra app executable
  Tests/SwoopCoreTests/        Swift Testing
  scripts/build-app.sh          wraps SwoopApp binary into build/Swoop.app (LSUIElement)
```

## SwoopCore modules

1. **Tokenizer** — split names on separators, camelCase and digit boundaries; lowercase;
   fold diacritics; drop stopwords (EN + IT, plus noise like `copy`, `final`, `v2`, `img`,
   dates); keep tokens of length ≥ 2.
2. **FileInspector** — features of a file: name tokens, extension, size, dates, download
   source domain from the `com.apple.metadata:kMDItemWhereFroms` xattr (binary plist), and a
   text sample (plain-text types: first 16 KB; PDF: first 3 pages via PDFKit; others: none).
3. **FolderIndex** — destination folders = directories under user-chosen project roots, up to
   depth 3. Excluded: hidden dirs, bundles/packages, `node_modules`, `.build`, `build`,
   `dist`, `venv`/`.venv`, `__pycache__`, `Pods`, `DerivedData`. A folder that is a code
   repo (`.git`, `Package.swift`, `package.json`, `pyproject.toml`, `Cargo.toml`) is a
   destination itself but is not descended into. Each folder gets a profile:
   name tokens, path tokens, tokens of file names inside (capped, depth ≤ 2), text-sample
   tokens of a few recent files, extension histogram, last activity date, and the list of
   member file names (for "similar to X" explanations).
4. **Scorer** (hybrid ranker):
   - BM25F-style lexical score over profile fields (name ×3, path ×1.5, files ×1, text ×0.7,
     learned ×2), normalized by the best folder.
   - Embedding cosine (NLEmbedding.sentenceEmbedding, language detected per file with
     NLLanguageRecognizer; skipped when unavailable).
   - Priors: download-domain → folder counts learned from history; extension share in folder;
     recency of folder activity (half-life 14 days).
   - Combined score → confidence via softmax over candidates (temperature tuned on eval) and
     an absolute-evidence gate (no shared evidence ⇒ low confidence).
   - Reasons: shared words, most similar member file, domain history, recent activity.
   - Name-only baseline mode (only folder-name tokens) for the eval comparison.
5. **Learning** (no separate module; Journal and Scorer handle it) — accepted/corrected decisions add the file's tokens to the folder's "learned"
   field and increment domain→folder counts. Persisted in SQLite.
6. **Journal** (SQLite, WAL) — tables `moves` (id, batch, ts, src, dst, state) and
   `decisions` (ts, file, chosen folder, top-3 suggested, action) and `snoozes`
   (path, until). Undo = move back if source path is free, else to a free variant name.
7. **Mover** — `NSFileCoordinator` move; collision ⇒ "name (2).ext"; journal row written as
   `pending` before the move, `done` after; same-volume move only in MVP (cross-volume:
   copy, verify size, then `trashItem` the source).
8. **Watcher** — FSEvents stream (file-level events, 1 s latency) on watched folders, top-level
   items only, plus a full scan at start. A file becomes a candidate when: not hidden, not a
   partial download (`.crdownload`, `.download`, `.part`, `.partial`, `.tmp`), size unchanged
   across two checks 2 s apart.
9. **Policy** — Downloads: suggest as soon as stable. Desktop: suggest only once "cold"
   (not modified/opened for N hours, default 6; research says desktop files act as reminders).
   "Keep here" snoozes a file for 7 days. Auto-move only if enabled AND confidence ≥ 0.95 AND
   the folder has ≥ 3 prior accepted decisions.
10. **Engine** (actor) — wires everything: `reindex()`, `suggest(url)`, `accept(file, folder)`,
    `keep(file)`, `undoLast()`, `pending` stream for the UI.
11. **Evaluator** — replay harness on existing folders (ground truth = where files already are):
    k-fold (5 folds by stable hash, each held-out file's own tokens removed from its folder)
    and chronological (train on older 80 % by date, test on newest 20 %). Metrics: top-1,
    top-3, MRR, and precision/coverage at confidence thresholds. Always reports the name-only
    baseline next to the hybrid.

## CLI (`swoop`)

`swoop demo <dir>` (fictional corpus) · `swoop scan` · `swoop index --roots <dirs>` ·
`swoop suggest <file> --roots <dirs>` ·
`swoop eval --roots <dirs> [--split kfold|chrono] [--limit N] [--no-content] [--types all]` ·
`swoop watch --roots <dirs>` (dry run, prints suggestions) · `swoop history` · `swoop undo`.

## App (`Swoop.app`)

- `MenuBarExtra` (window style). Icon shows the number of pending files.
- Panel lists pending files: icon, name, age, top-3 destinations as buttons with a one-line
  reason; keys 1/2/3 to move, K keep, C choose folder (NSOpenPanel), ⌘Z undo last.
- Notification per suggestion (UNUserNotificationCenter category with actions
  "Move to <top-1>", "Keep here"); opens the panel on click.
- Settings: watched folders, project roots, Desktop cold delay, auto-move toggle (off).
- History view: last moves with undo.
- Config stored in Application Support/Swoop (JSON + SQLite).

## Tests (Swift Testing)

Tokenizer cases; partial-download and stability detection; FolderIndex exclusions and repo
leaves; BM25 ranks the right folder in a toy corpus; content beats name in a case where the
folder name is uninformative (e.g. `2026/`); Mover collision naming, journal, undo; Policy cold
rule and snooze; Evaluator on the demo corpus (`swoop demo`) runs and hybrid ≥ name-only.

## Done means

`swift build` and `swift test` pass; `scripts/build-app.sh` produces a launchable
`Swoop.app`; `swoop eval` prints a comparison table on the demo corpus; README documents
architecture, safety model, eval results and how to run. Cross-model review run and triaged.

## Changes after the plan review (2026-12-02, cursor:auto)

1. **Folder permission (TCC).** On first launch the app lists ~/Desktop and ~/Downloads, which
   triggers the macOS "Files and Folders" prompt. If listing fails, the panel shows
   "Swoop can't see your Desktop" with a button to the Privacy settings pane.
2. **Notifications.** The bundle Info.plist (from `scripts/build-app.sh`) has a bundle id,
   LSUIElement and the folder usage descriptions. The app calls `requestAuthorization`; if it is
   denied, the panel still works and Settings says notifications are off.
3. **Crash recovery.** At startup `Mover.reconcile()` checks every `pending` move: destination
   exists and source gone → `done`; source still there → `failed`; both exist → `failed` with a
   note (both copies kept, nothing deleted).
4. **First run.** With no project roots, the panel shows one step: "Choose your project folders".
5. **Watcher threading.** FSEvents runs on its own serial queue; the callback only forwards paths
   to the engine actor; `stop()` stops, invalidates and releases the stream.
6. **Never delete.** The MVP refuses moves to another disk (`MoveError.otherDisk`) instead of
   copy + Trash. Same-disk moves are renames.
7. **Names.** CLI target is `SwoopCLI` (binary `swoop`); the indexer is `FolderIndexer`.
8. **Tests added:** reconcile of pending moves, other-disk refusal message, journal priors and
   undo round-trip, scoring with embeddings unavailable.
9. **"Read only" means the builder.** While building, the agent only reads real user folders
   (dry runs). The app itself moves files, but only after a click (auto-move is off by default).

## Out of scope for MVP

Foundation Models reranking (needs Xcode + macOS 26 SDK), OCR for images, App Intents, MCP
server, global hotkey, sandboxing with security-scoped bookmarks, launch at login.
