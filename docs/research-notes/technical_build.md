# Technical build brief: native macOS app that watches Desktop/Downloads and suggests the right project folder (as of 8 Nov 2026)

Scope note: this covers how to build it (APIs, architecture, ML, UX, safety, stack). Competitor products are mentioned only where they show a technical pattern. Platform timeline: macOS 26 "Tahoe" is the 2025 release; WWDC26 was announced on 9 June 2026 ([techpillow/dev.to coverage](https://www.techpillow.co/blog/apple-foundation-models-wwdc-2026-what-developers-need-to-know)); one source says macOS 27 shipped on 14 Sept 2026 ([NYU Shanghai RITS](https://rits.shanghai.nyu.edu/ai/apple-foundation-models-macos-27/)). An Apple forum thread discussing "macOS 27.0.1" ([Apple Developer Forums 852895](https://developer.apple.com/forums/thread/852895?answerId=911938022)) supports the claim that macOS 27 has shipped. Unless noted, Apple doc links below are canonical reference pages that I did not re-fetch in this session (see Gaps under each section).

## 1. File watching, sandboxing/TCC permissions and distribution

### Takeaway
Use **FSEvents with file-level events** (`kFSEventStreamCreateFlagFileEvents`) on ~/Desktop and ~/Downloads, plus a persisted `lastEventId` so the app can replay events it missed while not running. Ship as a **notarized, sandboxed Developer ID app**: Downloads is covered by an entitlement, and Desktop plus each project root are covered by user-picked, security-scoped bookmarks. Avoid Full Disk Access and Endpoint Security. In Oct 2026 Apple said it will tighten Full Disk Access "as AI agents proliferate", so least privilege is now both the safer option and a selling point.

### Cited Findings
**Watcher APIs**
- FSEvents reports directory-level changes by default. Per-file events need `kFSEventStreamCreateFlagFileEvents`, available since macOS 10.7 — [Wikipedia: FSEvents](https://en.wikipedia.org/wiki/FSEvents); API reference — [Apple: File System Events](https://developer.apple.com/documentation/coreservices/file_system_events); persistent event IDs and replay are covered in the [FSEvents Programming Guide](https://developer.apple.com/library/archive/documentation/Darwin/Conceptual/FSEvents_ProgGuide/Introduction/Introduction.html).
- An Apple forum reply says FSEvents is low-level and "quite tricky" to call from Swift, and that file events require checking `isDirectory` on each event — [Apple Developer Forums 115387](https://developer.apple.com/forums/thread/115387). Reference Swift wrappers are available as gists — [ollieatkinson FSEvents gist](https://gist.github.com/ollieatkinson/38e8561ab95a6a1ad6702d2ee37072c9), [DivineDominion gist](https://gist.github.com/DivineDominion/56e56f3db43216d9eaab300d3b9f049a).
- FSEvents fires `ItemRenamed` for both sides of a rename, and the two events are not paired. The Nightwatch project decides between created and deleted by checking whether the path still exists — [Nightwatch FSEvents.zig](https://git.flow-control.dev/neurocyte/nightwatch/src/commit/0dc78afb1cc6eb21bd6f73ff7d2a5b5e2a8a1563/src/backend/FSEvents.zig). The Python watchdog library notes that create and remove flags are sometimes also set on rename and modify events — [watchdog fsevents2.py](https://github-redirect.dependabot.com/gorakhargosh/watchdog/blob/a60ab4f6c46035cb0db3728fe2f4b361f6a6db27/src/watchdog/observers/fsevents2.py). Event coalescing can merge flags, so rename events should be treated as hints — [SO: broken event compression in FSEventStream](https://kiwix.lema.org/stackoverflow.com_en_all_2023-11/questions/43638230/how-to-solve-broken-event-compression-in-fseventstream).
- During a download the file is locked or still being written and is usually renamed when complete, so the create event fires before the file is usable — [SO: why can't I move a file after it's downloaded](https://kiwix.lema.org/stackoverflow.com_en_all_2023-11/questions/52087721/why-can-t-i-move-a-file-after-it-s-downloaded).
- Alternatives:
  - `DispatchSource.makeFileSystemObjectSource` needs an open file descriptor per watched item — [Apple doc](https://developer.apple.com/documentation/dispatch/dispatchsource/makefilesystemobjectsource(filedescriptor:eventmask:queue:)).
  - `NSFilePresenter` sees coordinated file operations — [Apple doc](https://developer.apple.com/documentation/foundation/nsfilepresenter).
  - Endpoint Security is a system-extension API that requires an Apple-granted entitlement — [Apple: Endpoint Security](https://developer.apple.com/documentation/endpointsecurity).

**Sandbox, TCC, bookmarks**
- `com.apple.security.files.downloads.read-write` gives a sandboxed app read/write access to ~/Downloads — [Apple: Enabling App Sandbox (entitlement key reference)](https://developer.apple.com/library/prerelease/mac/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/EnablingAppSandbox.html).
- There is no equivalent entitlement for Desktop. The recommended pattern is to show an `NSOpenPanel`, have the user pick ~/Desktop, and store a security-scoped bookmark (community answer on Apple forums) — [Apple Developer Forums 749714](https://developer.apple.com/forums/thread/749714).
- Persistent sandbox access requires the security-scoped bookmark entitlements (`com.apple.security.files.bookmarks.app-scope` / `document-scope`) — [Apple: Accessing files from the macOS App Sandbox](https://developer.apple.com/tutorials/data/documentation/security/accessing-files-from-the-macos-app-sandbox.md). A resolved bookmark must be bracketed with `startAccessingSecurityScopedResource()`/`stop…` — [troz.net, "Playing in the Mac App Sandbox" (2026)](https://troz.net/post/2026/playing_mac_sandbox/); [Axiom: sandbox and file access](https://charleswiltgen.github.io/Axiom/skills/macos/sandbox-and-file-access).
- TCC is separate from the sandbox. TCC protects ~/Desktop, ~/Documents, ~/Downloads, iCloud Drive and third-party cloud storage, and leaving the sandbox does not remove TCC protection — [Eclectic Light, "Explainer: Permissions, privacy and TCC" (Nov 2025)](https://eclecticlight.co/2025/11/08/explainer-permissions-privacy-and-tcc/); [Apple Developer Forums 678819](https://developer.apple.com/forums/thread/678819).
- A macOS 27.0.1 report: an app with the Documents TCC switch off could still create and re-create its own directory under ~/Documents, which matches the "app-created item" exception from WWDC19 session 701. Apple DTS did not confirm the mechanism, and noted that custom SBPL sandboxes used by LLM tools are unsupported — [Apple Developer Forums 852895](https://developer.apple.com/forums/thread/852895?answerId=911938022).
- A forum thread title points to a pitfall: whether the quarantine attribute is preserved when a sandboxed process copies files — [Apple Developer Forums 846027](https://developer.apple.com/forums/thread/846027).

**Full Disk Access and how Hazel-type apps get access**
- Hazel (Noodlesoft) asks for Full Disk Access for some operations, for example managing the Trash — [Noodlesoft: Giving Hazel Full Disk Access on Mojave and later](https://www.noodlesoft.com/?p=1327); [Install Hazel](https://www.noodlesoft.com/?p=845).
- Full Disk Access is a user privacy setting, not an entitlement App Review can grant. A sandboxed App Store app should be fully functional without it — [Apple Developer Forums 807142](https://developer.apple.com/forums/thread/807142); a similar claim appears in [LiveCode forum](https://forums.livecode.com/viewtopic.php?p=219986) (forum, not official).
- **Oct 2026:** Apple said it "will introduce additional controls" so that only "very explicit user action" can grant broad access, "as AI agents become increasingly capable and autonomous". No timeline or form was given — [Macworld](https://www.macworld.com/article/3250604/apple-tightens-macos-full-disk-access-controls-as-ai-agents-proliferate.html). TidBITS (12 Oct 2026) links the statement to a 5 Oct 2026 piece and asks whether interim changes will land in macOS 27 with a fuller redesign in macOS 28. It notes there is currently **no public API to check whether Full Disk Access is granted**: the only test is to try reading a protected file. It also says apps using the standard open dialog or Finder already get per-file access automatically — [TidBITS](https://tidbits.com/2026/10/12/why-full-disk-access-matters-and-what-apple-should-fix/).
- Every's Sparkle lets users choose which folders it manages (Desktop, Documents, Downloads, cloud-synced folders) and can run on a schedule — [Every: Re-re-introducing Sparkle](https://every.to/on-every/re-re-introducing-sparkle-marie-kondo-your-mac); [How Sparkle works](https://help.every.to/en/articles/13225419-how-sparkle-works).

### Inferences
- **Recommended watcher design:**
  - Run one `FSEventStream` per watched root with `FileEvents | NoDefer | UseCFTypes(or ExtendedData)` and about 0.5–1 s latency.
  - Persist the last event ID in SQLite and resume with `sinceWhen` on launch, so files that arrived while the app was quit are not lost.
  - Debounce each path, then wait until the file is stable: size and mtime unchanged for N seconds, no temp extension, quarantine/`kMDItemWhereFroms` present for downloads.
  - Run a full directory diff at startup and after `kFSEventStreamEventFlagMustScanSubDirs` or `HistoryDone`.
  - Watch only the top level of Desktop/Downloads. Ignore subfolders the user creates there, or offer to treat them as items.
- **Partial-download extensions to ignore:**
  - Chrome/Edge/Brave `.crdownload`
  - Safari `.download` (a bundle directory that is renamed on completion)
  - Firefox `.part` and its zero-byte placeholder
  - `.partial`, `.tmp`, `.opdownload`
  - Treat "rename from temp extension to final name" as the "download complete" trigger. Only the `.crdownload` pattern is documented in the sources above; the others come from general knowledge and should be confirmed by testing.
- **Why not the alternatives:**
  - `DispatchSource`/kqueue fits watching a handful of known files, but it does not tell you which child changed.
  - `NSFilePresenter` only hears about coordinated operations, so it will likely miss browsers and `mv` from Terminal.
  - Endpoint Security needs an Apple-granted entitlement, a system extension and Full Disk Access. That is wrong for a portfolio app and would conflict with Apple's FDA tightening.
- **Distribution:**
  - A sandboxed Developer ID app (notarized, with Sparkle-framework auto-updates) keeps the option of a later Mac App Store release.
  - The App Store adds review risk for background file-moving and limits helper processes, but the WWDC26 PCC offer (Section 3) is tied to the App Store Small Business Program, which is an argument to keep App Store eligibility.
  - In practice: Downloads via entitlement, Desktop via a one-time `NSOpenPanel` with a pre-selected directory, and each "project root" (e.g., ~/Clients, ~/Projects) via its own bookmark. Never ask for Full Disk Access.
- **Screenshots:** they land on Desktop as "Screenshot YYYY-MM-DD at …". The Spotlight attribute `kMDItemIsScreenCapture` (from memory; verify) and the `com.apple.screencapture location` default identify them. Good UX is to route them to a "Screenshots" holding area or treat them as low-priority suggestions.
- **iCloud "Desktop & Documents":** ~/Desktop may be an iCloud-synced folder.
  - Files can be dataless/evicted. Check `URLResourceValues.ubiquitousItemDownloadingStatus` before reading content ([Apple doc](https://developer.apple.com/documentation/foundation/urlresourcevalues/ubiquitousitemdownloadingstatus)), and don't force a download just to classify. Fall back to filename and metadata.
  - Use `NSFileCoordinator` for moves.
  - Moving a file from iCloud Desktop into a local-only project folder changes where it syncs. Show this in the UI as "will leave iCloud".

### Gaps
- No primary Apple doc fetched this session confirming the exact Safari `.download` / Firefox `.part` behaviour, or `kMDItemIsScreenCapture`.
- Apple has not specified the form or timing of the new FDA controls, as of Oct 2026 reporting.
- No source found on why Noodlesoft stays off the Mac App Store, or on the exact access mechanism Sparkle uses (bookmarks vs Full Disk Access).
- Whether the macOS 27 "app-created item" TCC exception applies to Desktop as well as Documents is unconfirmed.

## 2. Signals for classification

### Takeaway
Filename, extension/UTType, download source URL (`kMDItemWhereFroms`), quarantine origin app, timestamps and the first page of text (PDFKit / Vision OCR) carry most of the signal at low cost. Add a "recency" prior: which project folders the user touched in the last hours or days. As of WWDC26, the on-device Foundation Models also take images directly, ship `OCRTool`, and include a Spotlight-backed local RAG tool. This makes a "look at it and name/route it" step feasible without third-party models.

### Cited Findings
- **Spotlight metadata:**
  - `kMDItemWhereFroms` stores the download origin URL(s) — [Apple: kMDItemWhereFroms](https://developer.apple.com/documentation/coreservices/kmditemwherefroms).
  - `NSMetadataQuery`/`MDQuery` can run live Spotlight queries scoped to folders — [Apple: NSMetadataQuery](https://developer.apple.com/documentation/foundation/nsmetadataquery).
  - `URLResourceValues.contentType` gives the UTType — [Apple: UTType](https://developer.apple.com/documentation/uniformtypeidentifiers/uttype).
- **Text extraction:**
  - `PDFDocument.string` / per-page `PDFPage.string` — [Apple: PDFKit PDFDocument](https://developer.apple.com/documentation/pdfkit/pdfdocument).
  - Vision text recognition, with the Swift-native `RecognizeTextRequest` (macOS 15+) and `VNRecognizeTextRequest` — [Apple: RecognizeTextRequest](https://developer.apple.com/documentation/vision/recognizetextrequest).
- **Thumbnails:** `QLThumbnailGenerator` renders previews for UI and as image input — [Apple: QLThumbnailGenerator](https://developer.apple.com/documentation/quicklookthumbnailing/qlthumbnailgenerator).
- **WWDC26 Foundation Models (on-device):**
  - Accepts image attachments (`NSImage`, `CGImage`, CVPixelBuffer, file URLs) of any size; larger images cost more tokens and latency.
  - Ships system tools `OCRTool` and `BarcodeReaderTool` (both Vision-backed) and a Spotlight search tool for "fully local RAG using a Core Spotlight index".
  - The `fm` CLI demo in macOS 27 generated a descriptive file name from an image — [WWDC26 session 241, "What's new in the Foundation Models framework"](https://developer.apple.com/videos/play/wwdc2026/241/).
  - The macOS 27 guide lists "LLM search using Core Spotlight" as a session, and App Intents entity schemas that feed app content into the Spotlight semantic index — [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/).
- Every's original Sparkle (2024) classified using file names only, sent to GPT-4, not contents. This is a privacy and latency trade-off that limits accuracy on generic names like "document(3).pdf" — [CO/AI summary](https://getcoai.com/news/sparkle-uses-ai-to-organize-all-your-desktop-files-and-reduce-digital-clutter); [Every: Introducing Sparkle](https://every.to/p/introducing-sparkle).

### Inferences
- **Feature tiers, cheapest first:**

  | Tier | When it runs | Signals |
  |---|---|---|
  | T0 | Always, under 5 ms | Normalized filename tokens (split camelCase/snake/dates/version suffixes like `_v2`, `final`); extension/UTType; size; creation time; `kMDItemWhereFroms` domain and path (e.g., `drive.google.com`, a client's portal domain, `mail.google.com` → attachment); quarantine agent bundle ID (which browser or Mail saved it); whether it is a screenshot |
  | T1 | Text-bearing files, background QoS | First about 2 pages of PDF text; `textutil`-style extraction for docx/rtf; spreadsheet header rows; OCR for images and screenshots |
  | T2 | Images or ambiguous cases, on demand | Foundation Models image input or OCRTool summary → "topic + likely client/project + suggested file name" via `@Generable` |
- **Folder-side signals:** names along the folder path (client names like "Acme", "Northwind"); sample filenames inside; dominant UTTypes; top TF-IDF terms of contained documents; whether it is a git repo (`.git` present) and its remote name; last-modified/last-opened recency of files inside (Spotlight `kMDItemLastUsedDate`); and how often the user accepted moves into it.
- **Context signals:**
  - Recent Finder windows or frontmost-app document paths would need Accessibility/Apple Events permissions. That is a heavy cost, so skip it for the MVP. The recency of activity in project folders, from your own FSEvents watch of the project roots (watch those too), is a cheap and privacy-friendly substitute.
  - Email-sourced files: `kMDItemWhereFroms` on Mail attachments often includes the sender/subject (verify).
- **Folder-index refresh:** Spotlight already indexes content. Querying `kMDItemTextContent` is not exposed for reading, but `NSMetadataQuery` can restrict by `kMDItemContentType` and dates to build folder profiles cheaply without walking every file.

### Gaps
- Whether `kMDItemWhereFroms` on Mail-saved attachments reliably includes the sender/subject was not verified.
- The exact type name of the WWDC26 Spotlight RAG tool was not given in the session summary.
- No benchmark found on how much content features improve over filename-only for personal file routing.

## 3. Matching approach: embeddings, on-device LLM, cloud reranking, learning loop, thresholds, email-foldering lessons

### Takeaway
Use a **hybrid ranker**:
- (a) A fast lexical/metadata scorer: TF-IDF / BM25 over filename and path tokens, domain→folder co-occurrence, and a recency prior.
- (b) Embedding nearest-neighbour against per-folder centroids and exemplars. `NLContextualEmbedding` costs zero downloads; an MLX/Core AI sentence-embedding model gives better quality.
- (c) Optional LLM reranking and explanation of the top 3–5 candidates, on-device first (Foundation Models), with PCC or Claude via the WWDC26 `LanguageModel` protocol as opt-in fallback.

Learn incrementally from every accept/correct/ignore. The email-foldering research supports **top-3 suggestions rather than auto-filing** (top-1 about 60–81%, top-3 about 80–90%).

### Cited Findings
**Apple on-device options**
- **Foundation Models context window:**
  - The macOS 26 on-device model has **4096 tokens per session**, input plus output combined.
  - Every `@Generable` type is converted to a JSON schema that is sent to the model, and `@Guide` descriptions also consume tokens.
  - Overflow throws `exceededContextWindowSize` — [Apple TN3193: Managing the on-device foundation model's context window](https://developer.apple.com/tutorials/data/documentation/technotes/tn3193-managing-the-on-device-foundation-model-s-context-window.md); [Apple: Managing the context window](https://developer.apple.com/documentation/foundationmodels/managing-the-context-window.md).
  - Community references describe guided generation as constrained decoding that masks tokens against the schema — [Axiom foundation-models ref (unofficial)](https://skills.cat/skills/charleswiltgen/axiom/axiom-foundation-models-ref).
- **WWDC26 (June 2026):**
  - A rebuilt on-device model with better tool calling.
  - `SystemLanguageModel().contextSize` (the demo printed 8192) and `tokenCount(for:)`, available from iOS 26.4.
  - `PrivateCloudComputeLanguageModel` with a 32,000-token context and `reasoningLevel` (.light/.deep). It needs no API keys, and Apple says no prompts are stored.
  - A `LanguageModel` protocol so a `LanguageModelSession` can be backed by local or server models. Open-source `CoreAILanguageModel` and `MLXLanguageModel` exist, and **Anthropic and Google ship Swift packages** that plug in with "everything downstream the same".
  - `response.usage` token accounting.
  - Dynamic Profiles (swap model, tools and instructions mid-session).
  - A new **Evaluations framework** for measuring quality as prompts change.
  - A Python SDK (`apple_fm_sdk`) and an open-source core framework.
  - **No embedding API was announced** — [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/).
- **PCC pricing and access:** Small Business Program members with fewer than 2M first-time App Store downloads get PCC at no cloud API cost — [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/). An entitlement is required, but its name was not given in the session — [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/).
- **Core AI (new in the 27 releases):** a memory-safe Swift API to load, specialize and run models on-device, with ahead-of-time compilation and zero-copy paths — [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/).
- **Embeddings:**
  - `NLEmbedding` covers word/sentence vectors — [Apple: NLEmbedding](https://developer.apple.com/documentation/naturallanguage/nlembedding).
  - `NLContextualEmbedding` (macOS 14+) is a BERT-based model producing per-token 512-dim vectors for up to 256 tokens, so you need pooling — [Callstack](https://callstack.com/blog/on-device-ai-introducing-apple-embeddings-in-react-native). One package reports 768-dim on macOS, which conflicts with the 512 figure; check on device — [NaturalLanguageEmbeddings package](https://swiftpackageregistry.com/buh/NaturalLanguageEmbeddings).
  - Model assets may need a first-use download — [agentick apple docs](https://agenticklabs.github.io/agentick/api/@agentick/apple/).
  - One small self-reported test gave Precision@1 1.00 and MRR 0.83 — [NaturalLanguageEmbeddings](https://swiftpackageregistry.com/buh/NaturalLanguageEmbeddings).
  - MLX sentence-transformer models (Metal-only, downloaded from Hugging Face; the default in one package is 1024-dim, about 1.2 GB) are stronger. The suggested workflow is to prototype with NLEmbedding and move to MLX for production — [dyerlab/Linguistics](https://github.com/dyerlab/Linguistics).
  - Static on-device embeddings via model2vec-swift are a lightweight middle option — [r/iOSProgramming: model2vec-swift](https://redlib.hackliberty.org/r/iOSProgramming/comments/1l6f9za/introducing_model2vecswift_fast_static_ondevice).

**Email auto-foldering research (direct analog)**
- **MailCat (Segal & Kephart, AAAI 1999)** simulated on six real users' mailboxes:
  - **One button: 59.8%–81.1% accuracy.**
  - **Three buttons: about 80%–90%.**
  - The UI offered shortcut "file to" buttons rather than auto-filing — [AAAI99 paper PDF](https://cdn.aaai.org/AAAI/1999/AAAI99-141.pdf); [MailCat on mlanthology](https://mlanthology.org/aaai/1999/segal1999aaai-mailcat).
- **SwiftFile (Segal & Kephart, ICML 2000):** incremental learning adapts quickly as users keep changing their folders. The classifier is "surprisingly responsive" and does not need extensive up-front training — [Incremental Learning in SwiftFile](https://mlanthology.org/icml/2000/segal2000icml-incremental/). The shipped product claimed it learns "after just a few seconds of training" — [HCL Notes: Using SwiftFile](https://help.hcl-software.com/notes/11.0.1/client/using_swift_file.html).
- **UMass benchmark:** Segal & Kephart were the only prior work to evaluate a TF-IDF classifier in a **time-based incremental** setup. Accuracy on real email is "often relatively low", which is why that study argues for chronological train/test splits — [UMass benchmark paper](https://maroo.cs.umass.edu/pub/web/getpdf.php?id=562).
- Related: rule suggestion from simple term statistics — [Incremental E-Mail Classification and Rule Suggestion Using Simple Term Statistics](https://www.academia.edu/94123073/Incremental_E_Mail_Classification_and_Rule_Suggestion_Using_Simple_Term_Statistics).

### Inferences
- **Folder profile:** for each candidate leaf folder, store:
  - (1) name and path tokens
  - (2) a centroid embedding of the about 20 most recent or representative file "cards" (filename + first 512 tokens of text)
  - (3) an exemplar set (k most recent accepted files) for kNN
  - (4) metadata histograms (UTType, source domains)
  - (5) recency (last activity) and acceptance counts

  Store vectors in SQLite (GRDB plus a BLOB column, brute-force cosine). Even 2,000 folders × 768 dims is trivially fast in Accelerate/vDSP, so no vector DB is needed for an MVP.
- **Scoring:** `score = w1·lexical + w2·max(cos(file, exemplars)) + w3·cos(file, centroid) + w4·domainPrior + w5·recencyPrior + w6·userAcceptRate`. Learn the w's by logistic regression on your own accept/reject log, which you can refit on-device in milliseconds. Before 50 or so labels exist, use hand-set weights.
- **Learning loop:**
  - Every accepted move adds the file as an exemplar and updates the centroid with an exponential moving average.
  - Every correction adds a hard negative for the suggested folder.
  - Every "Ignore/keep here" trains a "stay" class: model "no move" explicitly, as SwiftFile-style systems model each folder.
  - Rules emerge from repeated patterns ("3 of 3 invoices from `fatture.aruba.it` went to Clients/X/Fatture → create a rule?"), the same idea as the rule-suggestion literature above.
- **LLM role:** keep the LLM out of the hot path.
  - Call Foundation Models only when the top-2 margin is small, or to produce a short explanation and a cleaned-up file name.
  - Use a `@Generable struct Suggestion { folderID: String (enum of candidates), confidence: Double, reason: String, newName: String? }`, and pass only the top-5 candidates plus short file and folder cards so the call stays inside 4k/8k tokens.
  - PCC (32k) or Claude can be an opt-in "deep think" path for batches (e.g., "organize these 40 files"). The `LanguageModel` protocol lets one code path swap providers.
- **Thresholds:**
  - Calibrate on your own logs, e.g., with isotonic regression over the score.
  - Defaults: **auto-move** only when calibrated P ≥ 0.95, the folder has ≥ N prior accepts, and the file matches a user-confirmed rule.
  - **Notify with one-tap suggestion** at 0.6–0.95.
  - **Inbox-only (no interruption)** below 0.6.
  - Always show top-3: the MailCat data says top-3 recovers about 10–20 points over top-1.
- **Evaluation:** replay your own Desktop/Downloads history chronologically, using files whose final location is known (they were moved into project folders). Measure top-1/top-3 accuracy and "would-have-auto-moved precision". The time-based split matches the UMass guidance, and Apple's Evaluations framework or a plain XCTest harness can track regressions as prompts change.

### Gaps
- The ICML 2000 SwiftFile paper's exact accuracy table was not retrieved; the numbers above come from MailCat (AAAI 1999).
- Apple has published no official dimension or quality benchmark for `NLContextualEmbedding` vs MLX embedding models; the sources conflict on 512 vs 768 dims.
- Unclear whether the free PCC tier applies to Developer ID (non-App Store) apps. The wording ties it to the App Store Small Business Program and first-time App Store downloads.
- The PCC entitlement name and its rate limits are not documented in the sources retrieved.
- The exact on-device context size for macOS 27 (the demo printed 8192) should be confirmed in the docs.

## 4. UX patterns

### Takeaway
Use a **menu bar app** (SwiftUI `MenuBarExtra` with `.window` style) whose badge counts pending suggestions. Add **actionable notifications** ("Move to Acme / Other… / Keep") for high-confidence single files, and a **keyboard-first Inbox panel** (a floating `NSPanel` opened by a global hotkey) for batch review with drag-to-correct. Back it with a visible **undo history**. Reach outward through **App Intents** (Shortcuts, Siri, Spotlight; WWDC26 added intent/entity schemas and a testing framework) and optionally a **Finder Sync** extension for badges and context menus on watched folders.

### Cited Findings
- `MenuBarExtra` is SwiftUI's menu bar scene (macOS 13+) and supports a window-style popover — [Apple: MenuBarExtra](https://developer.apple.com/documentation/swiftui/menubarextra).
- Notification actions use `UNNotificationAction` / `UNNotificationCategory`, including text-input actions — [Apple: UNNotificationAction](https://developer.apple.com/documentation/usernotifications/unnotificationaction).
- Finder Sync extensions can add badges, toolbar items and context-menu items for monitored folders — [Apple: Finder Sync](https://developer.apple.com/documentation/findersync).
- App Intents is the system framework for Shortcuts, Siri and Spotlight actions — [Apple: App Intents](https://developer.apple.com/documentation/appintents).
- **WWDC26 App Intents:**
  - Entity schemas contribute app content to the Spotlight semantic index.
  - Intent schemas allow natural-language actions without defined phrases.
  - A View Annotations API maps on-screen views to entities.
  - **AppIntentsTesting** validates intents through real system pathways — [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/).
- Secondary reports (not confirmed by Apple docs) say SiriKit is deprecated with compile-time warnings as of WWDC26, and App Intents gained streaming responses and multi-turn follow-ups — [DEV Community WWDC 2026 App Intents](https://dev.to/malik_chohra/wwdc-2026-app-intents-foundation-models-and-what-rn-devs-should-ship-3o8a); [Bitrise: WWDC26 under the radar](https://bitrise.io/blog/post/wwdc26-under-the-radar).
- Existing open-source Downloads sorters show the expected "ask once per file type" UX (Boo, MIT, Swift menu bar) and "per-folder toggles in a menu bar panel" (Forel) — [Product Hunt: Boo 5](https://www.producthunt.com/products/boo-5); [lab421/forel release](https://newreleases.io/project/github/lab421/forel/release/v0.1.0-beta.1).
- Every's Sparkle rebuild cleans first (screenshots, installers, junk), then organizes, which shows a "triage then route" flow — [Every: Re-re-introducing Sparkle](https://every.to/on-every/re-re-introducing-sparkle-marie-kondo-your-mac).

### Inferences
- **Interaction model ("calm proactivity"):**
  - Never interrupt for low-confidence files. Accumulate them in the Inbox with a menu bar count.
  - Notify only for "new file + confident + user not in focus mode".
  - Group notifications per burst (e.g., 6 files from one zip).
  - macOS shows notification actions behind an "Options" disclosure for alert-style notifications, so keep it to 2–3 actions: "Move to {top1}", "Choose…" (opens the Inbox focused on the file), "Keep here".
- **Inbox panel (Raycast-like):**
  - A nonactivating `NSPanel` opened by a global hotkey (e.g., sindresorhus/KeyboardShortcuts), with a list of pending files: thumbnail via QuickLook, top-3 chips, and reason text.
  - Keys: ↩ accept top-1, 1/2/3 pick a chip, ⌘K fuzzy-search all project folders, Space Quick Look, ⌫ "keep", ⌘Z undo, ⇧-select plus ↩ for batch accept.
  - Drag a row onto any folder chip, or onto a Finder window, to correct. That correction is a labeled training example.
- **"Snooze/keep on Desktop for N days":** the user can mark a file "working copy". After N days of no access (`kMDItemLastUsedDate`), resurface it as a suggestion. This matches how people use Desktop as short-term working memory.
- **Explanations:** each suggestion shows a one-line reason ("Similar to Acme_proposal_v2.pdf in Clients/Acme · from portal.acme.it · you worked in this folder 2 h ago"). Clicking it reveals the evidence (feature contributions) for trust and debugging.
- **Finder integration priority:**
  - App Intents (cheap, testable, exposed to Shortcuts and Spotlight).
  - Then a Services/Quick Action "Sort with …" on Finder selections.
  - Finder Sync last: extra target, flaky in recent macOS releases, and only for monitored folders (from experience; unverified).

### Gaps
- No primary source fetched on macOS notification action limits (count, display), or on the current reliability of Finder Sync extensions.
- No research done on "excellent proactive-suggestion UX" exemplars beyond the email-foldering papers (e.g., Apple Mail's suggested mailbox, Gmail's categories). This needs a separate look.

## 5. Safety: undo, never-delete, conflicts, aliases vs moves, open files

### Takeaway
Treat every action as a **journaled, reversible transaction**:
- Record source path, destination path, file resource ID and bookmark data, timestamps and the reason in SQLite before the move.
- Move with `NSFileCoordinator`.
- Never delete; at most `FileManager.trashItem`.
- Resolve name collisions with Finder-style suffixes, never overwrite.
- Skip files that are still being written or are open.
- Support one-click and batch undo from the history view.

### Cited Findings
- `NSFileCoordinator` coordinates reads, writes and moves with other processes and file presenters, including `item(at:didMoveTo:)` notifications — [Apple: NSFileCoordinator](https://developer.apple.com/documentation/foundation/nsfilecoordinator).
- `FileManager.trashItem(at:resultingItemURL:)` moves items to the Trash, which the user can recover, rather than deleting — [Apple doc](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)).
- Bookmark data (`URL.bookmarkData`) survives renames and moves and can be written as a Finder alias file (`.suitableForBookmarkFile`) — [Apple: bookmarkData](https://developer.apple.com/documentation/foundation/url/bookmarkdata(options:includingresourcevaluesforkeys:relativeto:)).
- Quarantine-attribute preservation when a sandboxed process copies files is a known support topic — [Apple Developer Forums 846027](https://developer.apple.com/forums/thread/846027).
- Hazel needs Full Disk Access to manage the Trash, which suggests a sandboxed app should avoid Trash management and just use `trashItem` — [Noodlesoft](https://www.noodlesoft.com/?p=1327).

### Inferences
- **Move semantics:**
  - A same-volume `moveItem` is an atomic `rename(2)` that keeps xattrs (quarantine, WhereFroms) and the inode.
  - A cross-volume move is copy + delete, which is not atomic and may drop xattrs if done with a naive copy. For external or cloud destinations, use copy → verify size/hash → `trashItem(source)`, and journal each step so a crash mid-way is recoverable.
- **Conflicts:**
  - If the destination name exists, propose "name (2).ext", or a "Replace?" prompt only when the hashes match (true duplicate → offer to trash the duplicate, never auto-delete).
  - Record the final name in the journal so undo restores the original.
- **"File open/in use":** there is no simple public API. Heuristics:
  - (a) mtime/size changed in the last X seconds
  - (b) temp extensions or Office lock files (`~$name.docx`, `.~lock.*#`)
  - (c) optionally `proc_listpidspath` / `lsof` for a pre-move check (works unsandboxed; likely blocked in the sandbox)
  - (d) after a coordinated move, apps that adopted NSFilePresenter will follow the file.

  When in doubt, defer.
- **Aliases vs moves:** offer "Move + leave alias on Desktop" as an option during a trust-building period, so the user's mental map isn't broken. Default to a plain move with undo.
- **Undo design:**
  - Keep the journal as an append-only table (`id, ts, op, src, dst, fileID, bookmark, hash, reason, model_version, confidence, user_action`).
  - Undo = reverse move after verifying the file still exists at dst with the same fileID.
  - Offer "Undo last batch" from the menu bar for 24 h, and a full history view.
  - The same table is the training and evaluation dataset.
- **Hard rules:**
  - Never touch files outside the watched roots.
  - Never move into a git repo's working tree without explicit confirmation, since it would create untracked files.
  - Never move app bundles or `.dmg` files that are mounted, or files with an active iCloud upload.
  - Rate-limit auto-moves (e.g., 20/hour) as a circuit breaker.

### Gaps
- No primary source fetched on a sandbox-compatible way to detect files open by other processes.
- No source on xattr preservation behaviour in sandboxed cross-volume moves beyond the forum thread title.

## 6. Stack options (Swift/SwiftUI vs Tauri vs Electron) and open-source references

### Takeaway
**Native Swift/SwiftUI is the clear choice** for this use case. Every critical capability is Swift-first or Swift-only: FSEvents, security-scoped bookmarks, `MenuBarExtra`, UserNotifications, App Intents and AppIntentsTesting, Finder Sync, Vision, PDFKit, and Foundation Models with the `LanguageModel` protocol, PCC and the Evaluations framework. Swift is also the strongest portfolio signal in 2026. Tauri is viable only with substantial Swift sidecars; Electron adds about 100+ MB and a background Chromium process for a menu bar utility.

### Cited Findings
- Apple's on-device AI stack (Foundation Models, Core AI, App Intents, Evaluations) is exposed as Swift frameworks. The core FoundationModels framework is open source and runs wherever Swift runs — [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/); [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/).
- A Python SDK (`apple_fm_sdk`) and the `fm` CLI expose the same on-device model outside Swift. A Tauri or Electron app could shell out to them, but only on macOS 27 for the CLI — [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/).
- Rust's `notify` crate, which Tauri apps typically use, has an FSEvents backend — [notify fsevent.rs (vendored in Fuchsia)](https://fuchsia.googlesource.com/fuchsia/+/b0d7666213098c239430eca03b0410c97405ab75/third_party/rust_crates/vendor/notify/src/fsevent.rs); [fsevent crate](https://docs.rs/crate/fsevent/latest/source/src/lib.rs).
- Apple's NL embeddings have been bridged to React Native, which shows that JS stacks can reach them only through native modules — [Callstack](https://callstack.com/blog/on-device-ai-introducing-apple-embeddings-in-react-native).
- **Open-source Swift references:**
  - **Boo** (MIT, native Swift, menu bar, sorts Downloads on arrival, asks once per file type) — [Product Hunt](https://www.producthunt.com/products/boo-5)
  - **Forel** (Swift rewrite, FSEvents-based watcher, menu bar per-folder toggles) — [lab421/forel](https://newreleases.io/project/github/lab421/forel/release/v0.1.0-beta.1)
  - **StoreAway** (menu bar/Dock, watched-folder auto-organize, file-type presets) — [GitHub](https://github.com/Finch-Ing/StoreAway)
  - **DropSweep** (MIT, Swift menu bar for Downloads cleanup to Trash, requires macOS 26) — [GitHub mirror](https://gh.r-mj.com/timokoethe/DropSweep)
  - **Binky** (native Downloads tidier) — [GitHub](https://github.com/heyderekj/binky)
  - FSEvents Swift wrappers in the gists cited in Section 1.

### Inferences
- **Suggested Swift package map:**
  - FSEvents wrapper: own code, or adapt the gists above.
  - GRDB.swift: SQLite journal, feature store and vectors.
  - sindresorhus/KeyboardShortcuts: global hotkey.
  - Sparkle (sparkle-project): updates.
  - swift-collections.
  - Accelerate/vDSP: cosine search.
  - MLX Swift or Core AI: optional stronger embeddings.
  - FoundationModels: rerank, explain, rename.
  - Anthropic's Swift package for the Foundation Models `LanguageModel` protocol: opt-in cloud path.
  - Official MCP Swift SDK ([modelcontextprotocol/swift-sdk](https://github.com/modelcontextprotocol/swift-sdk)) for agent exposure.
- **Architecture:**
  - A single app (sandboxed) with a menu bar scene and background actors: `WatcherActor` → `IngestQueue` (stability check) → `FeatureExtractor` (T0/T1/T2) → `Ranker` → `DecisionPolicy` → `Mover` (journaled) → `FeedbackStore`.
  - A `FolderIndexer` refreshes project-folder profiles incrementally from FSEvents on the project roots.
  - Use a login item via `SMAppService.mainApp` so it starts at login (Apple's ServiceManagement API; not fetched this session).
- **Tauri trade-off:** a small binary and a Rust watcher are fine, but bookmarks, notifications with actions, App Intents, Finder Sync and Foundation Models would all need Swift plugins. You end up writing the Swift app anyway, plus IPC. Electron has the same problem plus heavy memory for an always-on agent.
- **Minimum OS:** targeting macOS 26 gets Foundation Models (4k), Liquid Glass UI and the stable `MenuBarExtra`. Gate macOS 27 extras behind `if #available`: image input, OCRTool, PCC, Dynamic Profiles, the `fm` CLI, Evaluations and AppIntentsTesting.

### Gaps
- GitHub repo URLs, licenses and code quality were not verified directly for Boo and Forel; the sources were Product Hunt and a release-notes aggregator.
- No measured RAM/CPU benchmark found comparing Swift vs Tauri vs Electron menu bar watchers.
- The Anthropic Swift package for the `LanguageModel` protocol is described in Apple's session, but its repo or name was not verified.

## 7. What makes it portfolio-worthy and differentiated

### Takeaway
Being an "AI sorter" alone is crowded: commercial tools already advertise MCP and CLI support. The differentiators that show engineering depth are:
- **Least-privilege, fully on-device classification** (no Full Disk Access, sandboxed, Foundation Models + local embeddings), timely given Apple's Oct 2026 FDA tightening statement.
- **Explainable suggestions with evidence**.
- **A closed learning loop with a reproducible evaluation harness** on your own chronologically replayed data, reporting top-k accuracy and auto-move precision.
- **Agent exposure via App Intents (system) and a small MCP server**, so Claude and other agents can ask "where does this file go?" or "what's pending?".

### Cited Findings
- Apple stated it will add Full Disk Access controls "as AI agents become increasingly capable and autonomous" — [Macworld](https://www.macworld.com/article/3250604/apple-tightens-macos-full-disk-access-controls-as-ai-agents-proliferate.html); context in [TidBITS](https://tidbits.com/2026/10/12/why-full-disk-access-matters-and-what-apple-should-fix/).
- A commercial auto-organizer already markets "MCP & CLI support" — [hunted.space: AutoShelf](https://www.hunted.space/dashboard/autoshelf).
- **MCP status in Apple's stack:**
  - macOS Tahoe 26.1 betas (Sept 2025) contained early MCP code tied to App Intents — [9to5Mac](https://9to5mac.com/2025/09/22/macos-tahoe-26-1-beta-1-mcp-integration/); [AppleInsider](https://appleinsider.com/articles/25/09/22/ios-26-could-get-a-major-ai-boost-with-the-model-context-protocol).
  - The WWDC26 macOS developer guide does **not** mention MCP — [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/).
  - Third-party blogs claim MCP servers can be invoked by the new Siri and are registered explicitly by users or MDM, but this is unconfirmed by Apple docs — [MindStudio](https://www.mindstudio.ai/blog/apple-wwdc-ai-strategy-siri-app-intents-mcp); [gravity.fast](https://gravity.fast/blog/what-wwdc-2026-means-for-ai-agents/).
  - Xcode exposes an MCP server, and Claude Code and Codex connect to it — [WWDC26 coverage, fonearena](https://www.fonearena.com/blog/?p=484623); [everydev](https://www.everydev.ai/p/news-wwdc-2026-for-devs-the-ai-stuff-that-actually-matters-tldr).
- Apple ships an **Evaluations framework** for measuring AI feature quality as prompts and models change, and **AppIntentsTesting** for validating intents end to end — [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/); [Apple WWDC26 macOS guide](https://developer.apple.com/wwdc26/guides/macos/).
- The email-foldering literature gives a citable baseline to beat or compare against (top-1 59.8–81.1%, top-3 about 80–90%) and a time-based evaluation protocol — [MailCat AAAI99](https://cdn.aaai.org/AAAI/1999/AAAI99-141.pdf); [UMass benchmark](https://maroo.cs.umass.edu/pub/web/getpdf.php?id=562).
- The `fm` CLI demo (descriptive file name from an image) shows Apple sees file naming and organizing as a showcase use of the on-device model — [WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/).

### Inferences
- **MVP scope (about 4–6 weeks solo):**
  - (1) Sandboxed menu bar app; Downloads via entitlement and Desktop plus 1–3 project roots via bookmarks.
  - (2) FSEvents watcher with stability gating and temp-file filtering.
  - (3) Folder indexer (names, filenames, PDF first-page text) with `NLContextualEmbedding` mean-pooled vectors plus BM25.
  - (4) Top-3 suggestions with reason strings; actionable notification plus Inbox panel; journaled moves with undo.
  - (5) Feedback logging and a nightly weight refit.
  - (6) Offline evaluation CLI that replays the journal and history and prints top-1/top-3, coverage and precision at the auto-move threshold.
- **V2:**
  - Foundation Models rerank, explanation and rename via `@Generable`.
  - Image/OCR path (macOS 27).
  - App Intents: `SuggestFolderIntent(file)`, `PendingFilesQuery`, `MoveFileIntent`, plus entities for ProjectFolder.
  - Local MCP server: stdio, launched by Claude Desktop/Code, read-mostly tools such as `list_pending`, `suggest(path)`, `explain(path)`, and `move(path, folder)` gated by a confirmation in the app.
  - Rule mining ("make this a rule?").
  - Opt-in PCC/Claude for batch cleanup.
- **README/demo assets that signal quality:**
  - An architecture diagram.
  - A privacy table (what is read, what leaves the device: by default, nothing).
  - An evaluation chart on real anonymized data (accuracy vs number of labels, showing the learning curve).
  - A calibration plot justifying the auto-move threshold.
  - A short video of the keyboard flow.
  - Tests for the watcher's edge cases (`.crdownload` rename, iCloud dataless files, name collisions).

### Gaps
- Whether Apple shipped a supported "App Intents → MCP" bridge in macOS 26.x/27 could not be confirmed from primary sources. Plan on a self-hosted MCP server.
- No user research found on acceptance rates or trust thresholds specifically for proactive file-move suggestions on desktop OSes. The email literature is the closest evidence.
