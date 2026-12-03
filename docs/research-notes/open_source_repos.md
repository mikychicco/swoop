# Open-source AI / rule-based desktop file sorters: landscape as of November 2026

Method note: I pulled star counts, creation dates, last commit on the default branch, licenses and open-issue counts from the GitHub REST API (via authenticated `gh`) on **2026-11-08**. Unless a line says otherwise, every star count and date below comes from that pull. I fetched READMEs raw from GitHub and grepped them for feature claims. Where a claim is quoted, the quote is from the README or issue I cite. I found repos through GitHub keyword search, topic pages (`file-organizer`, `ai-file-organizer`, `downloads-organizer`, `desktop-cleaner`, `file-sorter`, `file-organization`, `folder-organizer`), the raycast/extensions tree, and the HN Algolia API.

Abbreviations: ★ = stars; "last" = date of last commit on the default branch; HITL = human-in-the-loop approval before moves.

## Which repos exist? (catalog with AI approach, watcher vs one-shot, UI, HITL, undo, taxonomy)

### Takeaway
The landscape has three layers:
- Three older, high-star LLM projects: LlamaFS (5.8k★), Local-File-Organizer (3.4k★) and ai-renamer (2.1k★). All are stale or dead.
- One mature, actively shipped cross-platform GUI: hyperfield/ai-file-sorter (1.9k★, Qt/C++, AGPL).
- A large 2026 wave of small native macOS/Windows tray and menu-bar apps (Forel, Mouzi, Binky, Sorty, FileMorrow, Magpie, Sortflow, Inlet) plus MCP servers and agent skills (tidybot, aichivist, FilePilot). Most of these are rule-based, or LLM-classify into categories the tool generates itself.

Rule-based "Hazel for hackers" tools (organize 3.2k★, maid 1.9k★, Forel 927★, hazelnut 330★) remain the most robust watchers.

### Cited Findings

#### A. Major LLM-based organizers (highest stars)
- **LlamaFS** (iyaja/llama-fs). https://github.com/iyaja/llama-fs
  - Stats: 5,830★, 378 forks, 63 open issues. Created 2024-05-11, last commit 2025-08-08. TypeScript plus a Python backend. MIT. — [GitHub](https://github.com/iyaja/llama-fs)
  - What it does: "automatically renames and organizes your files based on their content and well-known conventions (e.g., time)". It handles images through Moondream and audio through Whisper. — [README](https://github.com/iyaja/llama-fs)
  - Two modes:
    - **Batch mode**: returns a suggested file structure.
    - **Watch mode**: "starts a daemon that watches your directory… uses your most recent edits to proactively learn… if you create a folder for your 2023 tax documents, and start moving 1-3 files in it, LlamaFS will automatically create and move the files for you!" — [README](https://github.com/iyaja/llama-fs)
  - Stack: Llama 3 through Groq for "file content summarization and tree structuring", an "incognito mode" toggle that is supposed to route requests through Ollama, and an Electron frontend "that allows users to interact with the suggested file structures before finalizing changes". The README also says "Groq… can be replaced with Ollama in the code directly (TODO.)" — [README](https://github.com/iyaja/llama-fs)
  - Undo/dry-run: none documented. HN launch drew 221 points and 62 comments (2024-05-26). — [HN](https://news.ycombinator.com/item?id=40484512)
- **Local-File-Organizer** (QiuYannnn). https://github.com/QiuYannnn/Local-File-Organizer
  - Stats: 3,370★, 335 forks. Created 2024-09-21, last commit 2024-10-01. Python. MIT. — [GitHub](https://github.com/QiuYannnn/Local-File-Organizer)
  - AI: a Llama3.2 3B text model and a LLaVA vision-language model running locally through the Nexa SDK, plus pytesseract OCR. Three sorting options (by content, by date, by type), a "Dry Run Mode" and a "Silent Mode". — [README](https://github.com/QiuYannnn/Local-File-Organizer)
  - Form factor: a one-shot interactive Python CLI. No watcher, no GUI: issue #50 "Feature request UI" is open, and "Copilot Mode" is still an unchecked roadmap item. — [README](https://github.com/QiuYannnn/Local-File-Organizer), [issues](https://github.com/QiuYannnn/Local-File-Organizer/issues)
  - Show HN posts drew 11 points (2024-09-21) and 36 points (2024-10-01). — [HN 1](https://news.ycombinator.com/item?id=41613385), [HN 2](https://news.ycombinator.com/item?id=41715459)
- **AI File Sorter** (hyperfield/ai-file-sorter). https://github.com/hyperfield/ai-file-sorter
  - Stats: 1,880★, 190 forks. Created 2025-01-30. C++ with Qt6. AGPL-3.0. Windows, macOS and Linux. — [GitHub](https://github.com/hyperfield/ai-file-sorter)
  - Activity: latest release v1.9.2 on 2026-08-14; `dev` branch commits through 2026-11-08. — [releases](https://github.com/hyperfield/ai-file-sorter/releases)
  - Models:
    - Local GGUF models through llama.cpp/ggml. Built-in choices are Gemma 3 4B IT, Gemma 1.1 7B and Mistral 7B; on the dev branch, "Qwen3.5 4B is the default local text and visual backend".
    - Remote OpenAI, Gemini or a custom OpenAI-compatible endpoint.
    — [README](https://github.com/hyperfield/ai-file-sorter), [dev README](https://github.com/hyperfield/ai-file-sorter/blob/dev/README.md)
  - Content analysis: a visual LLM for images (rename suggestions such as IMG_2048.jpg → clouds_over_lake.jpg), document content analysis, and audio/video metadata. — [README](https://github.com/hyperfield/ai-file-sorter)
  - Safety: HITL by design ("no move or rename happens until you approve it"), a Categorization Review dialog, a "Dry run / preview-only mode", and "Persistent Undo ('Undo last run')". — [README](https://github.com/hyperfield/ai-file-sorter)
  - Consistency controls: "Category whitelists", "taxonomy normalization", "More Refined" vs "More Consistent" modes, and "Local learning from approved reviews". — [README](https://github.com/hyperfield/ai-file-sorter)
  - Watching: my README grep found no watch daemon. v1.9.0 added "headless Explorer review gating so context-menu jobs can prepare saved review plans without moving or renaming files until explicitly approved." — [CHANGELOG (dev)](https://github.com/hyperfield/ai-file-sorter/blob/dev/CHANGELOG.md)
  - Show HN posts drew 3–6 points (2025-07 to 2025-11). — [HN](https://news.ycombinator.com/item?id=44626550)
- **ai-renamer** (ozgrozer). https://github.com/ozgrozer/ai-renamer
  - Stats: 2,135★. Last commit 2025-02-09. JavaScript.
  - A Node CLI that renames files only (no folder routing) "by their contents" using Ollama, LM Studio or OpenAI models (Llava, Gemma, Llama). — [GitHub/README](https://github.com/ozgrozer/ai-renamer)
- **aifiles** (jjuliano). https://github.com/jjuliano/aifiles
  - Stats: 210★. Created 2023-02-24, last commit 2025-11-18. TypeScript.
  - CLI/TUI. Providers: ChatGPT, Grok, DeepSeek, Ollama and LM Studio. Vision through GPT-4 Vision or LLaVA, with an EXIF fallback. "Dry-run mode" and an "`aifiles watch` command for continuous file monitoring". — [README](https://github.com/jjuliano/aifiles)
- **FileWizardAI** (AIxHunter). https://github.com/AIxHunter/FileWizardAI
  - Stats: 213★. Last commit 2025-01-04. No license file. TypeScript (Angular) plus Python FastAPI, served as a local web UI on localhost:4200.
  - Organizes "into a well-structured directory hierarchy and rename[s] them according to their content", adds prompt-based semantic file search, and caches results to cut API calls. Providers: Ollama, Groq, OpenAI. — [README](https://github.com/AIxHunter/FileWizardAI)

#### B. 2026-wave native GUI / tray / menu-bar apps (watch folders)
- **Forel** (lab421/forel). https://github.com/lab421/forel
  - Stats: 927★. Created 2026-06-13, last commit 2026-11-08. Swift. GPL-3.0. macOS menu-bar app.
  - Pitch: "The Hazel alternative for macOS. Open source and privacy-focused." Rules match on filename, extension, kind, size, date, tags, color label or contents, plus "on-device OCR".
  - Watching uses FSEvents. "Dry Run & Run Now", "History & Undo".
  - Explicitly no LLM: matching runs "without a cloud processing service or AI API keys".
  - Open-core: Free covers "2 watched folders and 300 processed files per calendar month"; OCR is Pro-only. — [README](https://github.com/lab421/forel)
- **Mouzi** (hsr88/mouzi). https://github.com/hsr88/mouzi
  - Stats: 1,061★. Created 2026-05-09, last commit 2026-10-29. TypeScript plus a Rust `notify` file watcher. MIT. System-tray app (Windows install documented).
  - Watches Downloads and other folders. Each folder runs in silent, manual or paused mode. SQLite history with one-click undo. "Preview matched rules and destinations, then approve selected operations."
  - Rule-based today. The roadmap lists "Local AI tagging (ONNX runtime for content classification)" and "Rule learning from user manual moves" as unchecked. — [README](https://github.com/hsr88/mouzi)
- **Binky** (heyderekj/binky). https://github.com/heyderekj/binky
  - Stats: 389★. Created 2026-04-30, last commit 2026-10-30. Swift. MIT. Native macOS app plus a `binky` CLI.
  - "Quick Sort" and "Routines" (named watchers). Rules cover extensions, names, origins, "OCR/receipt hints" and Finder tags.
  - Unknown or ambiguous files land in a **Review** folder. Destinations are a fixed type-based set (Images, PDFs, Media, Documents, Archives, Apps, Screenshots, Misc). — [README](https://github.com/heyderekj/binky)
- **Sorty** (sorty-organizer/Sorty). https://github.com/sorty-organizer/Sorty
  - Stats: 55★. Created 2025-12-29, last commit 2026-11-08. Swift/SwiftUI. GPL-3.0. macOS.
  - Providers: OpenAI, Anthropic, Gemini, Groq, OpenRouter, Ollama, custom endpoints, and "Apple Foundation Models (on-device…; requires macOS 26+)". Vision support.
  - UI and safety: menu-bar controls, "Interactive Preview: Review and tweak suggested organization before any files are moved", "dry-run modes", Watched Folders background monitoring, history and undo.
  - "Learnings Profile" (quoted under the existing-taxonomy question below). It also "sends relative folder structure and available file metadata to your selected provider". — [README](https://github.com/sorty-organizer/Sorty)
- **Sortflow** (Da0t/sortflow). https://github.com/Da0t/sortflow
  - Stats: 0★. Created 2026-07-01. TypeScript. MIT. macOS menu-bar app.
  - Node-based canvas: Watch → Filter → AI classify (local Ollama) → Move. "New files become proposals in a review tray; nothing moves until you approve. After ~10 straight approvals a rule's Move node grows a one-click 'Make automatic' option." Journaled moves and "Undo all". — [README](https://github.com/Da0t/sortflow)
- **FileMorrow** (M-Nabeegh). https://github.com/M-Nabeegh/FileMorrow
  - Stats: 75★. Last commit 2026-10-23. Swift. MIT. macOS Downloads organizer.
  - Uses "on-device Apple Intelligence" (Foundation Models) plus local Vision OCR.
  - "Plan-first approval before any eligible file moves", "Undo Last Organization", a "Needs Review" state for low-confidence items, custom categories, and a menu-bar companion.
  - Top-level only: "downloaded folders and their contents are never moved." — [README](https://github.com/M-Nabeegh/FileMorrow)
- **Magpie** (hsen-hash/magpie). https://github.com/hsen-hash/magpie
  - Stats: 4★. v0.3 "preview". Last commit 2026-06-28. Swift. MIT. Menu bar.
  - "quietly files every new download into a folder called `AI Library/<Category>/`" using Gemini Flash or Ollama.
  - SQLite log with one-click revert, a per-move "Why this category?" explanation, a button to turn an AI decision into a rule, and a per-call cost dashboard. — [README](https://github.com/hsen-hash/magpie)
- **Inlet** (Tech-Reign-Era-Services/inlet). https://github.com/Tech-Reign-Era-Services/inlet
  - Stats: 1★. Last commit 2026-09-27. Electron. macOS. Watches Downloads and Desktop.
  - "Change where Inlet puts a file (in the app or by dragging it in Finder) and it suggests a rule for next time". ⌘Z undo.
  - The classifier is "ignore checks → custom rules → file-type categories → Other". — [README](https://github.com/Tech-Reign-Era-Services/inlet)
- **Firefly AI Folder** (Leonard-Li777). https://github.com/Leonard-Li777/firefly-ai-folder-desktop
  - Stats: 155★. Last commit 2026-11-08. Electron/TypeScript. No license detected by GitHub. Chinese-first.
  - Uses a local LLM to analyze content and extract metadata and organizes files virtually along several dimensions. Claims a "100% local AI engine" with local OCR. — [README](https://github.com/Leonard-Li777/firefly-ai-folder-desktop)
- **Other small GUI/watch tools**:
  - **AutoTidy** (KhazP): 11★, Rust/Tauri, Windows tray. Rules, "Dry-run mode", "Watch mode", undo. — [README](https://github.com/KhazP/AutoTidy)
  - **Порядок / poryadok** (kozliq): 4★, Rust, created 2026-10-31. Sorts Desktop, Downloads and Documents. Explains each decision (name keyword, text phrase, format). Never deletes; undo journal. — [README](https://github.com/kozliq/poryadok)
  - **guiwei** (xntj-ai): 27★, Python. Watches an inbox folder with a Windows PowerShell watcher. The LLM reads content and renames to `date_type_subject…`. OpenAI-compatible models for documents and images, Gemini for audio and video. Dry-run and undo. — [README](https://github.com/xntj-ai/guiwei)
  - **Sortwise** (Dheya-12): 6★. "ML/LLM classifiers, real-time dashboard, watch mode, and undo". — [GitHub](https://github.com/Dheya-12/sortwise)
  - **DeskBox** (Tianyu199509): 8,667★, WinUI 3 desktop widgets. Adjacent (Fences-style), not AI routing. — [GitHub](https://github.com/Tianyu199509/DeskBox)
  - **NeatShift** (BytexGrid): 615★, Windows, symlink-based. Last push 2025-07-04. — [GitHub](https://github.com/BytexGrid/NeatShift)

#### C. Rule-based "Hazel-like" open-source tools
- **organize** (tfeldmann/organize). https://github.com/tfeldmann/organize
  - Stats: 3,188★. Created 2017. Python. MIT. Latest release v3.3.0 on 2024-11-25; main still receives merged fixes (last commit 2026-11-08).
  - YAML rules with EXIF, duplicate detection, inline Python/shell filters, and "Everything can be simulated" (`organize sim`). CLI only. — [README](https://github.com/tfeldmann/organize)
  - No watch mode: issue #18 "Watch folder?" has been open since 2018-10-12. — [issue #18](https://github.com/tfeldmann/organize/issues/18)
  - Open PR #502 (2026-11-01) adds an opt-in `ai` filter that "classifies files by type and content with Claude, OpenAI or Gemini… into categories you define", plus undo and watch mode. — [PR #502](https://github.com/tfeldmann/organize/pull/502)
- **Maid** (maid/maid). https://github.com/maid/maid
  - Stats: 1,912★. Created 2011. Ruby. GPL-2.0. Last commit 2026-10-17.
  - "Think of Maid as 'Hazel for hackers'". Ruby-DSL rules, `maid clean --dry-run` (aliases `-n`, `--noop`), and daemon mode with watch/repeat rules ("using fsevent/inotify"). — [README](https://github.com/maid/maid)
- **hazelnut** (ricardodantas/hazelnut). https://github.com/ricardodantas/hazelnut
  - Stats: 330★. Created 2026-02-04, last commit 2026-08-02. Rust. GPL-3.0.
  - A TUI plus a `hazelnutd` background daemon ("only available on macOS and Linux"). Recursive watching with debouncing. `hazelnut run` performs a dry run. — [README](https://github.com/ricardodantas/hazelnut)
- **Others**:
  - Foldr (foldrhq): 103★, Python CLI with preview, undo and `foldr watch`. — [README](https://github.com/foldrhq/Foldr)
  - iris (ereinaimer): 243★, Rust config-driven engine. — [GitHub](https://github.com/ereinaimer/iris)
  - librarian (jasonrogena): 20★, Rust, runs commands on files matching filters. — [GitHub](https://github.com/jasonrogena/librarian)
  - Sift (taevel02): 8★, Rust, "1-click transaction undo"; Show HN 2026-08-09. — [HN](https://news.ycombinator.com/item?id=49231192)

#### D. MCP servers and agent skills (the LLM is external, e.g. Claude Code or Claude Desktop)
- **tidybot** (mondaychen/tidybot). https://github.com/mondaychen/tidybot
  - Stats: 109★. Created 2023-05-26, last commit 2026-10-19. TypeScript. Apache-2.0.
  - "tidybot has no model inside it. An AI agent (Claude Code, or any agent that can run shell commands)" makes decisions into "a plan you can review". `tidybot undo --last`; `apply --dry-run`. — [README](https://github.com/mondaychen/tidybot)
- **aichivist** (luftphilipp/aichivist). https://github.com/luftphilipp/aichivist
  - Stats: 3★. Created 2026-10-23, last commit 2026-11-07. Python. MIT.
  - Packaged as a Claude Desktop `.mcpb` extension and a Claude Code plugin, with MCP configs for Cursor, VS Code and Codex.
  - "You approve every step, and everything can be undone." Its watch is a nudge, not a mover: `aichivist watch ~/Downloads --install` "reminds you once 25 files have piled up". Claims it was "Tried in real use on 25,000 photos and 1,500 documents". — [README](https://github.com/luftphilipp/aichivist)
- **FilePilot AI** (cuiheng511). https://github.com/cuiheng511/filepilot-ai
  - Stats: 19★. Python/PySide6 desktop app, CLI and MCP server.
  - "Plans are dry-run first, saved by ID… then applied only with `confirm=True`". Includes an `undo_organization_plan` tool. — [README](https://github.com/cuiheng511/filepilot-ai)
- **Other MCP servers**:
  - hamster-archiver (CarlosZ16420): 117★, Windows, "MCP tools for AI assistants". — [GitHub](https://github.com/CarlosZ16420/hamster-archiver)
  - fileman (xiaojiou176-open): 1★, "Review-first… dry-run apply, rollback, and agent-safe MCP". — [GitHub](https://github.com/xiaojiou176-open/fileman)
  - MCP-file-organizer (Asaad-Suliman): 0★, last commit 2026-11-04. — [README](https://github.com/Asaad-Suliman/MCP-file-organizer)
  - cursor-mcp-file-organizer (AlexanderVTr): 6★, sorts Downloads by type. — [GitHub](https://github.com/AlexanderVTr/cursor-mcp-file-organizer)
- **Agent skills**:
  - smithjoshua/claude-code-cowork-skills-file-organizer: 59★. Claude Code and Cowork skills using the PARA method, an inbox workflow and an "audit trail for rollback". — [README](https://github.com/smithjoshua/claude-code-cowork-skills-file-organizer)
  - surrealier/SmartFileOrganizer: 6★. Skill with a "Dry-run approval flow — iterates until user explicitly approves" and a rollback map. — [README](https://github.com/surrealier/SmartFileOrganizer)

#### E. Raycast extensions (all in raycast/extensions)
- **File Organizer** (author felix_wortmann). "Automatically find where a file should go." Its single command `place-file` scans configured existing directories (default ~/Documents, ~/Desktop, ~/Downloads, ~/Pictures, ~/Movies, ~/Music; depth 10). It scores directories with Levenshtein name similarity plus a parent-directory score (`locationSuggester.ts`, `levenshtein.ts`, HIGH_SIMILARITY_THRESHOLD = 0.8). It has no AI dependency. Last commit 2026-09-11. — [extension](https://github.com/raycast/extensions/tree/main/extensions/file-organizer)
- Other Raycast extensions:
  - **File Tidy** (fhf1121): "prefixed category archives with byte-level dedup, near-duplicate and similar-image detection, and one-step undo". — [extension](https://github.com/raycast/extensions/tree/main/extensions/file-tidy)
  - **Folder Organizer** (madushanj): sorts Downloads into categorized subfolders by type. — [extension](https://github.com/raycast/extensions/tree/main/extensions/folder-organizer)
  - **Folder Cleaner** (StereoPT): moves files by extension. — [extension](https://github.com/raycast/extensions/tree/main/extensions/folder-cleaner)
  - None of these declares an AI/LLM dependency in package.json.

#### F. Adjacent analog: Paperless-ngx AI companions (documents → existing tags, correspondents, types)
- **paperless-gpt** (icereed): 2,825★, Go, last commit 2026-10-16.
  - `CREATE_NEW_TAGS` is opt-in: "Allow the LLM to suggest new tags that don't exist in paperless-ngx yet".
  - `AUTO_GENERATE_DOCUMENT_TYPE`: "Only existing document types from paperless-ngx will be used".
  - Prompt templates expose `{{.AvailableTags}}`, the "List of existing tags in paperless-ngx". — [README](https://github.com/icereed/paperless-gpt)
- **paperless-ai** (clusterzx): 5,991★, JS, last commit 2026-03-31.
  - The default system prompt says "FIRST check the existing tags before suggesting new ones", and the `.env.example` has `USE_EXISTING_DATA`. — [.env.example](https://github.com/clusterzx/paperless-ai/blob/main/.env.example)
  - GitHub code search finds `RESTRICT_TO_EXISTING` in config/config.js, routes/setup.js and services/paperlessService.js. — [repo](https://github.com/clusterzx/paperless-ai)

#### G. Long tail (small, mostly single-commit or demo repos)
- TheSethRose/AI-File-Organizer-Agent: 38★, Gemini through Agno, proposes and executes a plan; last commit 2025-04-04. — [GitHub](https://github.com/TheSethRose/AI-File-Organizer-Agent)
- geetbatth/tidyai: 45★, PowerShell plus OpenAI, saves folder structure to `.tidyai` for undo; last commit 2025-08-20. — [README](https://github.com/geetbatth/tidyai)
- yousefebrahimi0/Offline-AI-File-Organizer: 20★; single-day activity on 2025-12-23. — [GitHub](https://github.com/yousefebrahimi0/Offline-AI-File-Organizer)
- jihadkhawaja/AI.FileOrganizer: 9★, C#, runs on a schedule, **archived**. — [GitHub](https://github.com/jihadkhawaja/AI.FileOrganizer)
- xSarumo/TidyFS: 19★, Go plus Python, Linux TUI. Classifiers are TF-IDF/scikit-learn ("fast") or Ollama ("LLM slow"). Output modes: virtual FUSE, copy or move into a target folder. — [README](https://github.com/xSarumo/TidyFS)
- drforse/not-llama-fs: 66★; last commit 2024-11-01. — [GitHub](https://github.com/drforse/not-llama-fs)
- thomashirtz/renaiming: 51★; last commit 2024-02-06. — [GitHub](https://github.com/thomashirtz/renaiming)
- michelcrypt4d4mus/clown_sort: 31★, sorts screenshots by OCR'd text. — [GitHub](https://github.com/michelcrypt4d4mus/clown_sort)
- realspqrk/autorename-pdf: 123★, renames and archives PDFs. — [GitHub](https://github.com/realspqrk/autorename-pdf)
- thebearwithabite/ai-file-organizer: 51★. The README credits Claude Opus "agents" as builders and its clone URL is a placeholder (`github.com/example-org/...`). Treat as an AI-generated personal project. — [README](https://github.com/thebearwithabite/ai-file-organizer)

### Inferences
- Watchers plus GUI are now common, but mostly rule- or type-based: Forel, Mouzi, Binky, hazelnut, AutoTidy, Foldr. The LLM watchers (Sorty, Sortflow, Magpie, FileMorrow, aifiles, LlamaFS) are all small (≤ ~75★), except LlamaFS, which is stale.
- A clear 2026 safety pattern has emerged across nearly all new entrants:
  - proposals or a "review tray" before moves;
  - journaled moves with undo;
  - no overwrites;
  - "Needs Review" or unsure buckets;
  - graduated autonomy, e.g. Sortflow's "Make automatic" after ~10 approvals.
- Two of the three best-known LLM projects (LlamaFS and Local-File-Organizer) have no undo and either no watcher or a broken one. ai-file-sorter, the only actively shipped high-star GUI, has review, undo and dry-run but no folder watcher.
- MCP/skill-based organizers (tidybot, aichivist, FilePilot) offload the LLM to Claude or other agents and focus on plan, approve and undo primitives. They are on-demand, not continuous watchers.

### Gaps
- I could not verify whether ai-file-sorter has any scheduled or continuous watch mode beyond the Explorer context-menu headless jobs; README greps for "watch" found nothing.
- Star counts for the raycast extensions are not available (they live in a monorepo). I found no Raycast extension that uses an LLM for file routing.
- I did not check Reddit (r/LocalLLaMA, r/macapps, r/selfhosted) directly. Community sentiment comes from HN and GitHub issues only.
- I did not verify TagSpaces' (5,368★, AGPL, last commit 2026-11-06) AI auto-tagging claims; its README grep showed no LLM mentions. — [GitHub](https://github.com/tagspaces/tagspaces)

## Which are actively maintained vs. abandoned demo/hackathon projects?

### Takeaway
LlamaFS and Local-File-Organizer, the two most-starred AI organizers, are effectively abandoned: there are no commits since Aug 2025 and Oct 2024 respectively, installs break, and maintainers do not respond. hyperfield/ai-file-sorter is the only high-star AI organizer with sustained releases. organize and maid are maintained but slow-moving. Most 2026 entrants are weeks to months old with tiny star counts.

### Cited Findings
- **LlamaFS (stale)**
  - Last commit 2025-08-08 after creation on 2024-05-11; 63 open issues. — [GitHub API](https://github.com/iyaja/llama-fs)
  - The README uses Devpost-style "How we built it" and "What's next for LlamaFS" sections, and leaves Ollama replacement as "(TODO.)". — [README](https://github.com/iyaja/llama-fs)
  - Open issues show install rot: #66 "FastAPI Standard Package Missing", #67 "Missing 'agents' Module Dependency", #69 "Missing Documentation for Running the Electron App", #71 npm error (2025-06). — [issues](https://github.com/iyaja/llama-fs/issues)
- **Local-File-Organizer (abandoned)**
  - Last default-branch commit 2024-10-01. — [GitHub API](https://github.com/QiuYannnn/Local-File-Organizer)
  - Its dependency broke: #65 "404 on Nexa AI SDK download (Metal, macOS)" (2025-10-13) and #68 "Installation Error: Cannot install Nexa SDK (404…)" (2025-11-10). — [issues](https://github.com/QiuYannnn/Local-File-Organizer/issues)
  - Recurring #7/#18/#30/#43 "Requested tokens exceed context window of 2048". #30 has 15 comments. — [issues](https://github.com/QiuYannnn/Local-File-Organizer/issues)
- **ai-file-sorter (active)**
  - Releases v0.9.0 (2025-07-18) → v1.0.0 (2025-10-30) → v1.9.2 (2026-08-14). v2.0.0 is "Unreleased" on `dev`, which had commits on 2026-11-07/08. — [CHANGELOG](https://github.com/hyperfield/ai-file-sorter/blob/dev/CHANGELOG.md), [releases](https://github.com/hyperfield/ai-file-sorter/releases)
  - The maintainer answers issues (e.g. #72 fixed in 1.7; #85 "I'll consider adding this in 1.9.0"). — [#72](https://github.com/hyperfield/ai-file-sorter/issues/72), [#85](https://github.com/hyperfield/ai-file-sorter/issues/85)
- **organize (maintained but slow)**: the last release, v3.3.0 (2024-11-25), is almost two years old, but community fix PRs were merged on 2026-10-19 and 2026-11-08. — [releases](https://github.com/tfeldmann/organize/releases), [commits](https://github.com/tfeldmann/organize/commits/main)
- **maid (maintained)**: last commit 2026-10-17 on a repo created in 2011. — [GitHub](https://github.com/maid/maid)
- **Stale or archived 2024–2025 AI repos**:
  - ai-renamer: last commit 2025-02-09. — [GitHub](https://github.com/ozgrozer/ai-renamer)
  - FileWizardAI: 2025-01-04. — [GitHub](https://github.com/AIxHunter/FileWizardAI)
  - TheSethRose agent: 2025-04-04. — [GitHub](https://github.com/TheSethRose/AI-File-Organizer-Agent)
  - not-llama-fs: 2024-11-01. — [GitHub](https://github.com/drforse/not-llama-fs)
  - jihadkhawaja/AI.FileOrganizer is archived. — [GitHub](https://github.com/jihadkhawaja/AI.FileOrganizer)
- **Active 2026 entrants (last commit within roughly 30 days of 2026-11-08)**:
  - Forel (2026-11-08), Sorty (2026-11-08), Mouzi (2026-10-29), Binky (2026-10-30), FileMorrow (2026-10-23), tidybot (2026-10-19), aichivist (2026-11-07), Foldr (2026-11-03), AutoTidy (2026-10-25). — GitHub API pulls for each (repo links above)
  - Less recent: hazelnut (2026-08-02) and Sortflow (2026-07-03).

### Inferences
- LlamaFS's star count (5.8k) is a 2024 launch artifact (HN 221 points), not a sign of a living product. Its README and issues read like a hackathon demo: Devpost template headings, hardcoded keys, a TODO for Ollama.
- The typical 2026 project is a solo developer's native app with fewer than 100★. Few have been around long enough to show durable maintenance.

### Gaps
- I did not find a primary source in this pass confirming *which* hackathon LlamaFS came from. Its hackathon origin is inferred from the README's Devpost-style headings.
- Release cadence for most 2026 apps (Forel, Mouzi, Sorty, Binky) was not checked beyond last-commit dates.

## Which use the user's EXISTING folder structure as the target set? (key gap)

### Takeaway
Very few do. As of 2026-11-08, no released, high-star open-source tool watches Desktop/Downloads and routes files into the user's existing project folders by matching content (embeddings or LLM) against those folders. The closest are:
- ai-file-sorter v2.0.0's "Sort into an existing folder structure by default" mode: merged on `dev`, **unreleased**, and one-shot (no watcher).
- Sorty's "Learnings Profile" that "trains from your existing folder structures".
- Agent-driven tidybot "places" and aichivist "your own filing rules", where user-declared destinations are described in natural language.
- The non-AI Raycast File Organizer, which matches files to existing directory names by Levenshtein similarity.

I found **no** repo that embeds existing folders (their names and member files) and routes new files to the nearest one. Sortflow lists "embedding-based category suggestions" only as a v2 roadmap item.

### Cited Findings
- **ai-file-sorter v2.0.0 (unreleased)**
  - CHANGELOG: "Sort into an existing folder structure by default, with a separate destination, optional new-folder suggestions, and explanations for folder choices." — [CHANGELOG (dev)](https://github.com/hyperfield/ai-file-sorter/blob/dev/CHANGELOG.md)
  - Dev README: "In existing-folder mode, the app considers the destination's folder names and structure when choosing a target. Enable **Suggest new folders when needed** if you want it to propose missing folders. Review the target folder and routing explanation before applying changes." — [dev README](https://github.com/hyperfield/ai-file-sorter/blob/dev/README.md)
  - The demo walkthrough "follows 60 files from Downloads into an existing library". The dev README also mentions "Starter structures and optional folder-structure plugins… such as Johnny.Decimal". — [dev README](https://github.com/hyperfield/ai-file-sorter/blob/dev/README.md)
  - The maintainer said on 2026-11-04: "The upcoming v2.0.0 introduces sorting into existing folder structures and supports optional folder-purpose descriptions." — [issue #115 comment](https://github.com/hyperfield/ai-file-sorter/issues/115#issuecomment-6631561457)
  - It recommends Qwen3.5 4B "for more reliable folder choices" in existing-folder mode. — [dev README](https://github.com/hyperfield/ai-file-sorter/blob/dev/README.md)
  - The released v1.x constrains the taxonomy only through user-defined "Category whitelists" ("Main categories / top-level folders defines the destination category folders"). — [README](https://github.com/hyperfield/ai-file-sorter)
- **Sorty**: "The Learnings Profile: A passive learning system that trains from your existing folder structures, manual corrections, and even cancelled organizations to continuously improve future suggestions." It sends "relative folder structure and available file metadata to your selected provider". — [README](https://github.com/sorty-organizer/Sorty)
- **LlamaFS watch mode** learns from user moves into a newly created folder ("create a folder for your 2023 tax documents… moving 1-3 files… LlamaFS will automatically create and move the files for you"). This is learning by demonstration, not mapping onto a pre-existing tree. Batch mode generates a new structure. — [README](https://github.com/iyaja/llama-fs)
- **tidybot**: sorts "into **places**: destination directories that each have a natural-language rule". The `survey <dirs...>` command "Summarizes existing folder trees, for onboarding". "Your setup stays. Places, rules and naming style are saved." — [README](https://github.com/mondaychen/tidybot)
- **aichivist**: "Your rules say which documents go where – the AI follows them"; it gives the AI "your own filing rules". — [README](https://github.com/luftphilipp/aichivist)
- **Sortflow**: "Describe It… a local Ollama model drafts the pipeline, grounded in your real folder names". A "Your Folders" tree lets you drag existing folders in as Move targets. The roadmap lists "embedding-based category suggestions from the unsure pile". — [README](https://github.com/Da0t/sortflow)
- **Raycast File Organizer (non-AI)**: suggests "the most appropriate location on your system" by scanning existing directories with Levenshtein name similarity and parent-directory scoring. — [extension](https://github.com/raycast/extensions/tree/main/extensions/file-organizer)
- **Inlet**: learns from Finder drags ("it suggests a rule for next time"). This is rule induction, not semantic matching. — [README](https://github.com/Tech-Reign-Era-Services/inlet)
- **smithjoshua PARA skill**: claims "An AI agent that learns *your* structure", but it categorizes into PARA (Projects, Areas, Resources, Archive). — [README](https://github.com/smithjoshua/claude-code-cowork-skills-file-organizer)
- **Tools that generate their own taxonomy**:
  - Magpie: `AI Library/<Category>/`. — [README](https://github.com/hsen-hash/magpie)
  - Binky: fixed type folders. — [README](https://github.com/heyderekj/binky)
  - Local-File-Organizer: content/date/type folders. — [README](https://github.com/QiuYannnn/Local-File-Organizer)
  - FileWizardAI: "well-structured directory hierarchy". — [README](https://github.com/AIxHunter/FileWizardAI)
  - FileMorrow: subject folders "such as University, Finance, or Medical". — [README](https://github.com/M-Nabeegh/FileMorrow)
- **Paperless analog (constrained vocabulary)**: paperless-gpt makes new tags opt-in (`CREATE_NEW_TAGS`) and uses "Only existing document types"; paperless-ai's prompt says "FIRST check the existing tags". — [paperless-gpt](https://github.com/icereed/paperless-gpt), [paperless-ai .env.example](https://github.com/clusterzx/paperless-ai/blob/main/.env.example)
- **Demand signal from users**:
  - ai-file-sorter #115: a user's "fairly well sorted TTRPG pdf collection" produced "very bad" results. Another commenter said "otherwise realy not usable for my goals." — [#115](https://github.com/hyperfield/ai-file-sorter/issues/115)
  - #85 asks to "Start with AI-generated taxonomy". A commenter wants the tool to "organize folders that already have a cohesive idea among its files". — [#85](https://github.com/hyperfield/ai-file-sorter/issues/85)
  - LlamaFS #73 "Allow to setup custom instructions" (2025-10-12). — [issues](https://github.com/iyaja/llama-fs/issues)

### Inferences
- Watch Desktop/Downloads, route into the user's existing project folders, with a GUI and HITL: no single open-source repo delivers all of this today.
  - ai-file-sorter v2 (when released) covers the routing and the GUI, but not watching.
  - Sorty covers watching, GUI and learning from existing structure, but its README does not describe nearest-folder matching. It is also small (55★).
  - tidybot and aichivist cover routing into user-declared destinations, but need an external agent and do not auto-watch.
- Folder-name-only matching (Raycast extension; ai-file-sorter's "folder names and structure") is the dominant approach. Content-grounded folder matching (judging a folder by the files in it, as PaperRouter-Agent does) appears absent from desktop tools.

### Gaps
- I could not inspect Sorty's source to see whether its "Learnings" uses embeddings, few-shot examples or rules.
- I could not test ai-file-sorter v2's existing-folder mode or measure its accuracy. It is unreleased as of 2026-11-08.
- I did not exhaustively search GitHub code for "nearest folder" or embedding-based routers with fewer than 10★. Such hobby repos may exist.

## What do issues/discussions reveal about failure modes?

### Takeaway
The dominant failure modes are:
- **Taxonomy sprawl**: near-duplicate or hallucinated folders.
- **Small-context local models** failing or hallucinating on long or empty files.
- **Very slow local inference** on large folders.
- **Privacy claims not matching the code** (LlamaFS "incognito").
- **Leaked API keys.**
- **Unwanted renames.**
- **Breaking project folders** (node_modules, Unity/Blender).
- **Fragile installs** around native model runtimes (Nexa SDK, GGML/CUDA).
- **Overwrite and undo bugs** in early MCP tools.

### Cited Findings
- **Taxonomy sprawl / near-duplicate folders**
  - ai-file-sorter #72: "On a directory with 46 files, it created 76 directories… Archives / Backup / backup files / Backups (which are all the same thing)… Graphics / Image Files / File File / Images / Media / photos" (Mistral 7B). The maintainer said it was fixed in 1.7. — [#72](https://github.com/hyperfield/ai-file-sorter/issues/72)
  - Local-File-Organizer #24: "it creates too many folders". The maintainer said "I'll consider allowing users to choose the number or type of folders". — [#24](https://github.com/QiuYannnn/Local-File-Organizer/issues/24)
  - ai-file-sorter #77: "[LLM-ERROR] invalid category/subcategory for all files". — [issues](https://github.com/hyperfield/ai-file-sorter/issues)
- **Hallucination / context limits**
  - Local-File-Organizer #26: "if the text file is empty the llm take too much time and it start hallucination of content". — [#26](https://github.com/QiuYannnn/Local-File-Organizer/issues/26)
  - Repeated "Requested tokens exceed context window of 2048" (#7, #18, #30, #43). — [issues](https://github.com/QiuYannnn/Local-File-Organizer/issues)
- **Slowness**
  - ai-file-sorter #120: "Do I really have to wait another 20 hours?" Users couldn't find saved results after "Continue later". — [#120](https://github.com/hyperfield/ai-file-sorter/issues/120)
  - ai-file-sorter #84 (Russian): "долго работает" ("takes a long time"). — [issues](https://github.com/hyperfield/ai-file-sorter/issues)
  - ai-file-sorter #88: "halting on rate limits" (remote APIs). — [issues](https://github.com/hyperfield/ai-file-sorter/issues)
  - TidyFS labels its LLM classifier "LLM slow" versus the TF-IDF "fast" option. — [README](https://github.com/xSarumo/TidyFS)
- **Privacy claims vs. reality**
  - LlamaFS #24 "This is NOT running ollama, privacy issue": in incognito mode the user still got `groq.RateLimitError`. A commenter: "There is only an implementation for handling text files using groq; there is no implementation currently for using ollama." Also #21 "!Warning! incognito flag is ignored!" — [#24](https://github.com/iyaja/llama-fs/issues/24), [issues](https://github.com/iyaja/llama-fs/issues)
  - LlamaFS #4 "Hard Coded Groq API Keys Found", #41 "Groq key available in the repo", and #74 "Public API Key Leak" (2025-11-11), which lists Groq keys in notebooks across commits. — [#74](https://github.com/iyaja/llama-fs/issues/74)
  - ai-file-sorter's dev branch (2026-11-08) added disclosure that photo place lookup "sends photo GPS coordinates, rounded to three decimal places, to OpenStreetMap's Nominatim service… even with local models." — [dev README](https://github.com/hyperfield/ai-file-sorter/blob/dev/README.md)
- **Unwanted renames**: Local-File-Organizer #23 "Renaming files might not be a good idea… it would be good if there was an option to select if the user wants to rename files or not." — [#23](https://github.com/QiuYannnn/Local-File-Organizer/issues/23)
- **Breaking structured folders**
  - LlamaFS #13: it "goes through all nested files… every file in `venv` or node_modules… if you move them - the project will break". — [#13](https://github.com/iyaja/llama-fs/issues/13)
  - ai-file-sorter #73 "Auto-Detection and Protection for Unity and Blender Projects" and #106 "protect software project folders / exclude patterns". — [issues](https://github.com/hyperfield/ai-file-sorter/issues)
  - FileMorrow's design response: "downloaded folders and their contents are never moved". — [README](https://github.com/M-Nabeegh/FileMorrow)
- **Ignoring the user's existing logic**: ai-file-sorter #115 says the tool doesn't "pick up on the rational behind the filenames… doesn't even realize which files are related to each other". — [#115](https://github.com/hyperfield/ai-file-sorter/issues/115)
- **Install fragility**
  - Local-File-Organizer: Nexa SDK 404s (#65, #68); "no module llama_cpp" (#51, 11 comments). — [issues](https://github.com/QiuYannnn/Local-File-Organizer/issues)
  - LlamaFS: AgentOps and FastAPI errors (#17 has 11 comments, #63–#67). — [issues](https://github.com/iyaja/llama-fs/issues)
  - ai-file-sorter: segfault (#135), Windows Defender flag (#76), "Mac can't verify if it has malware" (#81). — [issues](https://github.com/hyperfield/ai-file-sorter/issues)
- **Overwrite / undo bugs**: the MCP-file-organizer README documents its own first version's bugs:
  - "Moving a file onto an existing file of the same name **silently destroyed the original.**"
  - "The undo system handled exactly one action type out of six."
  - "Undoing a folder move **wiped the entire history stack**".
  — [README](https://github.com/Asaad-Suliman/MCP-file-organizer)
- **Philosophical pushback (HN)**: "Organising the data is at least as important as knowing what the data is. If you don't have a mental map of what you have, you will not know what you can search." (poisonborz, LlamaFS thread). — [HN](https://news.ycombinator.com/item?id=40484512)
- **Unmet demand**:
  - "Ask HN: Help finding a smart file organizer that uses a local LLM" (2025-01-07). — [HN](https://news.ycombinator.com/item?id=42625166)
  - "Ask HN: Local, Minimalistic Alternative to LlamaFS?" (2024-11-18). — [HN](https://news.ycombinator.com/item?id=42170610)

### Inferences
- Users' main complaint is that the tool ignores *their* organization (sprawl, wrong vocabulary, broken project trees), not that the LLM is weak. This explains the 2026 turn toward constrained vocabularies (whitelists, existing-folder mode, "places", Paperless "existing tags only") and toward review-first UX.
- Watch-mode automation raises the stakes for silent mistakes. Newer tools add "Review"/"unsure" buckets, journaled undo and stable-file gates (e.g. Binky: "Binky won't touch a file it isn't sure about"). — [Binky README](https://github.com/heyderekj/binky)

### Gaps
- I did not systematically review issue trackers of the 2026 macOS apps (Forel has 20 open issues, Mouzi 13), so failure modes of continuous watchers are under-sampled.
- I gathered no quantitative accuracy benchmarks for any desktop organizer. None of the READMEs reviewed publish accuracy numbers.

## Academic papers / prior work on auto-classifying files into personal folder hierarchies

### Takeaway
The closest prior art is email auto-foldering: MailCat (1999), SwiftFile, the Bekkerman et al. Enron/SRI benchmark (2004), and EmFORE (2023–24). File-system work includes TaskTracer's FolderPredictor (2006/2011) and Placeless Documents (2000), which argues against single-location hierarchies. The most directly relevant LLM-era paper is PaperRouter-Agent (arXiv, July 2026). It routes items into a user's personal, evolving folder tree, without training, by inspecting folder contents rather than folder names.

### Cited Findings
- **MailCat (Segal & Kephart, IBM, AAAI 1999)**: a text classifier that adapts to a user's filing habits and suggests the three most likely folders. Predictions were reported accurate 80–90% of the time for typical users. — [AAAI PDF](https://cdn.aaai.org/AAAI/1999/AAAI99-141.pdf), [mlanthology](https://mlanthology.org/aaai/1999/segal1999aaai-mailcat)
- **SwiftFile (HCL/IBM Notes)**: adds three shortcut buttons with best-guess folders and learns from previously filed mail and ongoing filing choices. Known limitation: it will not suggest desktop private folders. — [HCL docs](https://help.hcl-software.com/notes/14.0.0/client/swift_file_intro.html), [limitations](https://help.hcl-software.com/notes/11.0.1/client/swift_file_limitations.html)
- **Bekkerman, McCallum & Huang (CIIR TR IR-418, 2004)**: "Automatic Categorization of Email into Folders: Benchmark Experiments on Enron and SRI Corpora". The SRI/CALO corpus covers 196 users and about 22k messages. It introduced a timeline-based evaluation and found accuracy "relatively low in many cases". — [UMass PDF](https://maroo.cs.umass.edu/pub/web/getpdf.php?id=562), [BibBase](https://bibbase.org/network/publication/bekkerman-mccallum-huang-automaticcategorizationofemailintofoldersbenchmarkexperimentsonenronandsricorpora-2004)
- **Klimt & Yang (ECML 2004)**: introduced the Enron corpus for email classification research. — [mlanthology](https://mlanthology.org/ecmlpkdd/2004/klimt2004ecml-enron)
- **EmFORE (Microsoft Research, CIKM 2023 / AAAI 2024)**: "Learning Email Folder Classification Rules by Demonstration". — [MSR PDF](https://microsoft.com/en-us/research/uploads/prod/2023/11/3583780.3614863-EmFORE.pdf), [AAAI 2024](https://mlanthology.org/aaai/2024/singh2024aaai-emfore)
- **FolderPredictor / TaskTracer (Bao & Dietterich)**
  - IUI 2006 "Fewer Clicks and Less Frustration"; ACM TIST 2(1), 2011.
  - Cost-sensitive prediction from the user's file-access history. Predicted folders appear in Open/Save dialogs and Windows Explorer, with task-aware predictions from TaskTracer.
  - Reported cutting the cost of reaching the right folder roughly in half. That figure comes from the 2006 abstract and was not re-verified in the 2011 paper.
  — [IUI06 PDF](https://web.engr.oregonstate.edu/~tgd/publications/IUI06-FolderPredictor.pdf), [TIST PDF](https://web.engr.oregonstate.edu/~tgd/publications/TIST-FolderPredictor.pdf), [AAAI WS 2005](https://cdn.aaai.org/Workshops/2005/WS-05-04/WS05-04-003.pdf)
- **Placeless Documents (Dourish et al., Xerox PARC, ACM TOIS 2000)**: "Extending Document Management Systems with User-Specific Active Properties". Organizes by properties instead of locations. It critiques hierarchies because a document can sit in only one place though it may belong to several categories. The predecessor was Presto (UIST 1999, TOCHI). — [TOIS PDF](https://www.dourish.com/publications/2000/tois-placeless.pdf), [Presto TOCHI](https://faculty.cc.gatech.edu/~keith/pubs/tochi-presto.pdf)
- **PaperRouter-Agent (Zhou et al., arXiv 2607.11564, submitted 2026-07-13)**
  - Formalizes "personalized hierarchical paper routing". Each user's tree is "a private and evolving folksonomy".
  - Method: training-free; grounds routing in the papers already inside each folder rather than folder names; narrows candidates; inspects member papers; uses similarity-gated feedback from past rejections.
  - Results on personal libraries: Recall@1 0.39 → 0.61 and Recall@3 0.57 → 0.83. On organizational (venue/year) folders, R@1 went from 0.09 to 0.50.
  - On LaMP-2 the abstract reports 44.5% → 51.5% accuracy (it also mentions +9.0 macro-F1). Check the tables before citing that number.
  - No code repo was listed on the abstract page.
  — [arXiv abs](https://arxiv.org/abs/2607.11564)
- **"Content-Based File Classification and Organization System Using LLMs"** (*Electronics* 15(7):1524): LLM content summaries plus tags to assign files to folders, per a search-result summary. The MDPI page returned HTTP 403, so I could not verify details. — [DOI](https://doi.org/10.3390/electronics15071524)
- **Other LLM-era work**:
  - "From Commands to Prompts: LLM-based Semantic File System" (arXiv 2410.11843). — [arXiv](https://arxiv.org/html/2410.11843v2)
  - "Filesystem-Based Memory for LLM Agents" (arXiv 2607.26637): agents left alone tend to build subject-based trees. — [arXiv](https://arxiv.org/html/2607.26637v1)
- **Industry blog**: Dropbox's ML content-suggestion work predicts which file you need next. This is related prediction from access history, not foldering. — [Dropbox tech blog](https://dropbox.tech/machine-learning/content-suggestions-machine-learning)

### Inferences
- The email-foldering literature solved essentially the same problem (route a new item into the user's *existing* folders, learn from their filing behavior, suggest the top 3 for one-click confirmation) 25 years ago. Desktop LLM file sorters have largely not adopted that design. They generate new taxonomies instead of learning the user's.
- PaperRouter-Agent's finding that folder *contents* beat folder *names*, especially for organizational folders such as year or venue, suggests that name-only existing-folder matching (Raycast extension, likely ai-file-sorter v2) will underperform on project folders whose names are opaque (client codes, years).

### Gaps
- I did not retrieve Bergman/Whittaker-style PIM studies on folder navigation versus search ("Don't take my folders away!", the "user-subjective approach") in this pass. They are relevant background for why users keep their own hierarchies.
- I did not verify the *Electronics* 2026 paper's authors, date or results (403).
- I found no peer-reviewed evaluation of any open-source desktop LLM file sorter listed above.
