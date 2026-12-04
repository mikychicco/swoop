import Foundation

/// A fictional set of project folders plus a messy Desktop and Downloads, for demos, screenshots and tests.
///
/// It is deliberately not easy: sibling folders share words ("Invoices" exists for three clients),
/// one folder has an uninformative name ("2025"), some files have meaningless names ("scan_0042.txt")
/// and only their contents say where they belong. Being generated, it still flatters any method that
/// reads contents, so accuracy on it is a smoke test, not a claim. Run `swoop eval` on real folders.
public enum DemoCorpus {
    struct FolderSpec {
        let path: String
        let vocabulary: [String]
        let files: [String]
        /// Days ago when this folder was active (files are dated around it).
        let activeDaysAgo: Int
    }

    struct IncomingSpec {
        let name: String
        let vocabulary: [String]
        let toDownloads: Bool
        let source: String?
    }

    static let filler = [
        "please", "review", "next", "week", "team", "update", "attached", "notes", "status", "meeting",
        "call", "agreed", "action", "items", "follow", "deadline", "budget", "question", "send", "thanks",
        "priority", "plan", "monday", "friday", "detail", "summary", "point", "discuss", "share", "today",
    ]

    static let folders: [FolderSpec] = [
        FolderSpec(path: "Acme Robotics/Proposals", vocabulary: ["acme", "robotics", "robot", "arm", "gripper", "warehouse", "automation", "conveyor", "proposal", "scope"],
                   files: ["Acme_Robotics_proposal_2026.md", "acme proposal v3.txt", "scope_of_work_acme.md", "warehouse_automation_outline.md", "gripper_options.txt", "Proposal pricing tiers.md"], activeDaysAgo: 20),
        FolderSpec(path: "Acme Robotics/Invoices", vocabulary: ["acme", "robotics", "invoice", "amount", "due", "payment", "vat", "total", "iban"],
                   files: ["Invoice_2026-03_Acme.csv", "INV-1042.txt", "INV-1057.txt", "scan_0042.txt", "acme_payment_reminder.md"], activeDaysAgo: 35),
        FolderSpec(path: "Acme Robotics/Meetings", vocabulary: ["acme", "kickoff", "robot", "agenda", "minutes", "attendees", "milestone", "pilot"],
                   files: ["2026-05-12 kickoff notes.md", "weekly sync acme.md", "pilot_review_minutes.md", "agenda_steering_committee.md"], activeDaysAgo: 10),
        FolderSpec(path: "Bluefin Bakery/Branding", vocabulary: ["bluefin", "bakery", "logo", "brand", "palette", "typography", "fish", "sourdough", "packaging"],
                   files: ["bluefin_logo_brief.md", "palette.txt", "typography_choices.md", "packaging_mockup_notes.md", "brand_voice.md"], activeDaysAgo: 60),
        FolderSpec(path: "Bluefin Bakery/Menu", vocabulary: ["bluefin", "menu", "cornetto", "focaccia", "pane", "prezzi", "dolci", "stagione", "autunno"],
                   files: ["menu_autunno.md", "listino_prezzi_2026.csv", "dolci_stagione.md", "allergeni.txt"], activeDaysAgo: 45),
        FolderSpec(path: "Bluefin Bakery/Invoices", vocabulary: ["bluefin", "bakery", "fattura", "importo", "iva", "scadenza", "pagamento", "totale"],
                   files: ["Fattura_Bluefin_07.txt", "Fattura_Bluefin_08.txt", "fattura 0815.txt", "solleciti_pagamento.md"], activeDaysAgo: 30),
        FolderSpec(path: "Lumen Studio/Website", vocabulary: ["lumen", "studio", "website", "homepage", "wireframe", "seo", "landing", "copy", "redesign"],
                   files: ["lumen_homepage_wireframe.md", "seo_keywords.csv", "landing_copy_v2.md", "redesign_feedback.md", "sitemap.txt"], activeDaysAgo: 5),
        FolderSpec(path: "Lumen Studio/Contracts", vocabulary: ["lumen", "contract", "agreement", "signed", "clause", "liability", "term", "renewal"],
                   files: ["lumen_contract_signed.txt", "master_services_agreement.md", "nda_lumen.txt", "renewal_terms.md"], activeDaysAgo: 90),
        FolderSpec(path: "Lumen Studio/Invoices", vocabulary: ["lumen", "studio", "invoice", "hours", "retainer", "payment", "total"],
                   files: ["Invoice_Lumen_Q1.csv", "INV-2201.txt", "retainer_hours_log.csv"], activeDaysAgo: 25),
        FolderSpec(path: "Thesis/Literature", vocabulary: ["graph", "neural", "networks", "attention", "transformer", "citation", "paper", "embedding", "benchmark"],
                   files: ["smith2021_graph_neural_networks.txt", "reading_list.md", "attention_survey_notes.md", "benchmark_comparison.csv", "kipf_welling_gcn.txt"], activeDaysAgo: 120),
        FolderSpec(path: "Thesis/Drafts", vocabulary: ["thesis", "chapter", "methodology", "experiment", "results", "introduction", "hypothesis", "gnn"],
                   files: ["chapter2_methods.md", "intro_draft.md", "Document (3).md", "results_discussion.md", "abstract_v4.md"], activeDaysAgo: 15),
        FolderSpec(path: "Personal/Taxes 2025", vocabulary: ["dichiarazione", "redditi", "detrazioni", "irpef", "730", "spese", "mediche", "2025", "commercialista"],
                   files: ["730_precompilato.txt", "spese_mediche_2025.csv", "ricevute_detrazioni.md", "promemoria_commercialista.md"], activeDaysAgo: 200),
        FolderSpec(path: "Personal/Health", vocabulary: ["esami", "sangue", "visita", "referto", "medico", "cardiologica", "colesterolo", "prescrizione"],
                   files: ["esami_sangue_marzo.txt", "visita_cardiologica.md", "referto_ecografia.txt", "prescrizioni.md"], activeDaysAgo: 150),
        FolderSpec(path: "Personal/Travel", vocabulary: ["lisbon", "flight", "hotel", "itinerary", "booking", "alfama", "boarding", "trip", "museum"],
                   files: ["Lisbon itinerary.md", "boarding_pass_TP1234.txt", "hotel_alfama_booking.txt", "trip_budget.csv"], activeDaysAgo: 70),
        FolderSpec(path: "2025", vocabulary: ["northwind", "logistics", "dashboard", "fleet", "routing", "retrospective", "kpi", "shipment"],
                   files: ["northwind_final_report.md", "nw_budget.csv", "retro.md", "fleet_kpi_export.csv", "routing_algorithm_notes.md"], activeDaysAgo: 300),
    ]

    /// Pictures inside project folders whose names say nothing: only the text drawn in them (read on this
    /// Mac by Vision) says where they belong. Rendered when the corpus is generated, so none are checked in.
    struct ImageSpec {
        let folder: String
        let name: String
        let lines: [String]
        let daysAgo: Int
    }

    static let images: [ImageSpec] = [
        ImageSpec(folder: "Acme Robotics/Invoices", name: "Screenshot 2026-04-02 at 09.15.33.png",
                  lines: ["Invoice INV-1063", "Acme Robotics Ltd", "Amount due 12,400.00 EUR", "Payment due in 30 days, VAT included", "IBAN for the bank transfer"], daysAgo: 38),
        ImageSpec(folder: "Bluefin Bakery/Invoices", name: "IMG_4021.jpg",
                  lines: ["Fattura n. 0913", "Bluefin Bakery S.r.l.", "Importo totale 480,00 EUR", "IVA 22%, scadenza pagamento 30 giorni"], daysAgo: 33),
        ImageSpec(folder: "Lumen Studio/Contracts", name: "scan_0007.png",
                  lines: ["Master services agreement", "Lumen Studio and the client", "Clause 4: liability and renewal term", "Signed by both parties"], daysAgo: 95),
        ImageSpec(folder: "Personal/Travel", name: "Screenshot 2026-02-11 at 18.02.47.png",
                  lines: ["Boarding pass TP1234", "Lisbon flight, gate 14", "Hotel Alfama booking confirmed", "Check-in from 15:00"], daysAgo: 74),
    ]

    static let incoming: [IncomingSpec] = [
        IncomingSpec(name: "gripper_specs_rev2.md", vocabulary: ["acme", "gripper", "robot", "arm", "payload", "scope"], toDownloads: true, source: "https://portal.acme-robotics.com/files/gripper_specs_rev2.md"),
        IncomingSpec(name: "Fattura_0912.txt", vocabulary: ["bluefin", "bakery", "fattura", "importo", "iva", "totale"], toDownloads: true, source: "https://mail.google.com/mail/u/0/"),
        IncomingSpec(name: "scan_0099.txt", vocabulary: ["northwind", "fleet", "dashboard", "kpi", "logistics"], toDownloads: false, source: nil),
        IncomingSpec(name: "Lisbon_hotel_confirmation.txt", vocabulary: ["hotel", "booking", "lisbon", "alfama", "checkin"], toDownloads: true, source: "https://www.booking.com/confirmation"),
        IncomingSpec(name: "GAT_attention_paper.txt", vocabulary: ["graph", "attention", "networks", "neural", "benchmark", "citation"], toDownloads: true, source: "https://arxiv.org/abs/1710.10903"),
        IncomingSpec(name: "kickoff agenda draft.md", vocabulary: ["acme", "kickoff", "agenda", "milestone", "attendees"], toDownloads: false, source: nil),
        IncomingSpec(name: "lumen_sow_signed.txt", vocabulary: ["lumen", "agreement", "signed", "clause", "term"], toDownloads: true, source: "https://lumen-studio.com/docs/sow"),
        IncomingSpec(name: "Screenshot 2026-11-30 at 10.14.22.txt", vocabulary: ["random", "cat", "meme", "funny"], toDownloads: false, source: nil),
    ]

    /// Creates `Projects/`, `Desktop/` and `Downloads/` under `root`. Deterministic for a given seed.
    @discardableResult
    public static func create(at root: URL, seed: UInt64 = 42, now: Date = Date()) throws -> (projects: URL, desktop: URL, downloads: URL) {
        let fm = FileManager.default
        let projects = root.appendingPathComponent("Projects", isDirectory: true)
        let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        for folder in [projects, desktop, downloads] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        var random = SplitMix64(seed: seed)

        for spec in folders {
            let folder = projects.appendingPathComponent(spec.path, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var newest = Date.distantPast
            for (index, name) in spec.files.enumerated() {
                let url = folder.appendingPathComponent(name)
                try text(vocabulary: spec.vocabulary, random: &random).write(to: url, atomically: true, encoding: .utf8)
                let daysAgo = Double(spec.activeDaysAgo + index * 3 + Int(random.next() % 5))
                let date = now.addingTimeInterval(-daysAgo * 86_400)
                newest = max(newest, date)
                try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
            }
            try fm.setAttributes([.modificationDate: newest], ofItemAtPath: folder.path)
        }
        for image in images {
            let url = projects.appendingPathComponent(image.folder, isDirectory: true).appendingPathComponent(image.name)
            // If the system cannot draw (no fonts, no graphics), the demo simply goes without its pictures.
            guard TextImageRenderer.writeImage(lines: image.lines, to: url) else { continue }
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(-Double(image.daysAgo) * 86_400)], ofItemAtPath: url.path)
        }
        // Parent folders ("Acme Robotics") look as old as their most recent child.
        for spec in folders where spec.path.contains("/") {
            let parent = projects.appendingPathComponent(String(spec.path.split(separator: "/").first!))
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(-Double(spec.activeDaysAgo) * 86_400)], ofItemAtPath: parent.path)
        }

        // A code repository: a destination in its own right, never descended into.
        let repo = projects.appendingPathComponent("swoop-app", isDirectory: true)
        try fm.createDirectory(at: repo.appendingPathComponent("Sources/App"), withIntermediateDirectories: true)
        try "// swift-tools-version: 6.0\n".write(to: repo.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try "# swoop-app\nMenu bar app that files desktop downloads into project folders.\n".write(to: repo.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try "import SwiftUI\n".write(to: repo.appendingPathComponent("Sources/App/App.swift"), atomically: true, encoding: .utf8)

        for spec in incoming {
            let url = (spec.toDownloads ? downloads : desktop).appendingPathComponent(spec.name)
            try text(vocabulary: spec.vocabulary, random: &random).write(to: url, atomically: true, encoding: .utf8)
            if let source = spec.source { setWhereFrom(url, source) }
            // Desktop files are a day old, so they are past the default "still in use" window.
            if !spec.toDownloads {
                try fm.setAttributes([.modificationDate: now.addingTimeInterval(-86_400)], ofItemAtPath: url.path)
            }
        }
        return (projects, desktop, downloads)
    }

    /// 3–6 sentences mixing the folder's own words with generic office words.
    static func text(vocabulary: [String], random: inout SplitMix64) -> String {
        var sentences: [String] = []
        for _ in 0..<(3 + Int(random.next() % 4)) {
            var words: [String] = []
            for _ in 0..<(8 + Int(random.next() % 7)) {
                let pool = random.next() % 10 < 6 ? vocabulary : filler
                words.append(pool[Int(random.next() % UInt64(pool.count))])
            }
            sentences.append(words.joined(separator: " ").capitalized(with: nil) + ".")
        }
        return sentences.joined(separator: " ") + "\n"
    }

    /// Writes Finder's "Where from" attribute, as browsers do for downloads.
    static func setWhereFrom(_ url: URL, _ source: String) {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: [source], format: .binary, options: 0) else { return }
        _ = data.withUnsafeBytes { buffer in
            setxattr(url.path, "com.apple.metadata:kMDItemWhereFroms", buffer.baseAddress, data.count, 0, 0)
        }
    }
}

/// Small deterministic random generator (Swift's default generator cannot be seeded).
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
