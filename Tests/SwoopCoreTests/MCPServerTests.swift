import Foundation
import Testing
@testable import SwoopCore

/// `swoop mcp`: the protocol, and the four tools on demo folders in a temporary directory.
@Suite(.serialized) struct MCPServerTests {
    private struct Setup {
        let server: MCPServer
        let demo: (projects: URL, desktop: URL, downloads: URL)
        let journalPath: String
    }

    private func setup(_ temp: TempDir) throws -> Setup {
        let demo = try DemoCorpus.create(at: temp.url)
        let journalPath = temp.url.appendingPathComponent("journal.sqlite").path
        let configuration = MCPConfiguration(
            projectRoots: [demo.projects], watchedFolders: [demo.desktop, demo.downloads], journalPath: journalPath)
        return Setup(server: MCPServer(configuration: configuration), demo: demo, journalPath: journalPath)
    }

    private func line(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func reply(_ server: MCPServer, _ request: [String: Any]) throws -> [String: Any] {
        let text = try #require(server.handle(line: try line(request)))
        #expect(!text.contains("\n"), "one message per line")
        return try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    /// Calls a tool and returns its result (content, isError, structuredContent).
    private func call(_ server: MCPServer, _ name: String, _ arguments: [String: Any] = [:]) throws -> [String: Any] {
        let response = try reply(server, ["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": ["name": name, "arguments": arguments]])
        return try #require(response["result"] as? [String: Any])
    }

    private func text(_ result: [String: Any]) -> String {
        ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    }

    private func isError(_ result: [String: Any]) -> Bool { result["isError"] as? Bool ?? false }

    @Test func initializeAndListTools() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let server = try setup(temp).server

        let response = try reply(server, [
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": ["protocolVersion": "2025-06-18", "capabilities": [String: Any](), "clientInfo": ["name": "test", "version": "1"]],
        ])
        #expect(response["id"] as? Int == 1)
        let result = try #require(response["result"] as? [String: Any])
        #expect(result["protocolVersion"] as? String == "2025-06-18")
        #expect((result["serverInfo"] as? [String: Any])?["name"] as? String == "swoop")
        #expect((result["capabilities"] as? [String: Any])?["tools"] != nil)

        let unknownVersion = try reply(server, ["jsonrpc": "2.0", "id": "a", "method": "initialize", "params": ["protocolVersion": "1999-01-01"]])
        #expect(unknownVersion["id"] as? String == "a")
        #expect((unknownVersion["result"] as? [String: Any])?["protocolVersion"] as? String == MCPServer.latestProtocolVersion)

        #expect(server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil, "notifications get no reply")

        let list = try reply(server, ["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
        let tools = try #require((list["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == ["suggest", "move", "undo", "history"])
        for tool in tools {
            #expect(!((tool["description"] as? String) ?? "").isEmpty)
            #expect((tool["inputSchema"] as? [String: Any])?["type"] as? String == "object")
        }
    }

    @Test func suggestFindsTheRightFolder() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let setup = try setup(temp)
        let result = try call(setup.server, "suggest", ["path": setup.demo.downloads.appendingPathComponent("Fattura_0912.txt").path])
        #expect(!isError(result))
        let structured = try #require(result["structuredContent"] as? [String: Any])
        let suggestions = try #require(structured["suggestions"] as? [[String: Any]])
        #expect(suggestions.first?["name"] as? String == "Projects/Bluefin Bakery/Invoices")
        #expect(suggestions.count == 3)
        #expect(structured["movable"] as? Bool == true)
        #expect(text(result).contains("Bluefin Bakery/Invoices"))
    }

    @Test func moveIsJournaledAndUndoPutsItBack() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let setup = try setup(temp)
        let source = setup.demo.downloads.appendingPathComponent("Fattura_0912.txt")
        let suggested = try call(setup.server, "suggest", ["path": source.path])
        let folder = try #require(((suggested["structuredContent"] as? [String: Any])?["suggestions"] as? [[String: Any]])?.first?["folder"] as? String)

        let moved = try call(setup.server, "move", ["path": source.path, "folder": folder])
        #expect(!isError(moved), "\(text(moved))")
        let destination = URL(fileURLWithPath: folder).appendingPathComponent("Fattura_0912.txt")
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: source.path))

        // The same journal the app reads: its Undo and `swoop history` see the move, marked as an agent's.
        let journal = try Journal(path: setup.journalPath)
        let record = try #require(try journal.recentMoves(limit: 1).first)
        #expect(record.state == .done)
        #expect(Paths.same(URL(fileURLWithPath: record.destination), destination))
        #expect(record.byAgent)
        #expect(try journal.liveAccuracy().count == 0, "an agent's move is not the user's decision")
        let history = try call(setup.server, "history")
        let entry = try #require(((history["structuredContent"] as? [String: Any])?["moves"] as? [[String: Any]])?.first)
        #expect(entry["byAgent"] as? Bool == true)
        #expect(entry["state"] as? String == "done")

        let undone = try call(setup.server, "undo")
        #expect(!isError(undone), "\(text(undone))")
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(try journal.recentMoves(limit: 1).first?.state == .undone)
        let afterUndo = try call(setup.server, "history")
        let undoneEntry = try #require(((afterUndo["structuredContent"] as? [String: Any])?["moves"] as? [[String: Any]])?.first)
        #expect(undoneEntry["state"] as? String == "undone")
        #expect(undoneEntry["byAgent"] as? Bool == true, "undo keeps who made the move")
        #expect(isError(try call(setup.server, "undo")), "nothing left to undo")
    }

    @Test func moveRefusesOutsideItsLimits() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let setup = try setup(temp)
        let invoices = setup.demo.projects.appendingPathComponent("Bluefin Bakery/Invoices").path
        let downloadsFile = setup.demo.downloads.appendingPathComponent("Fattura_0912.txt")

        // Source outside the watched folders: a file already filed, and a file elsewhere.
        let filed = setup.demo.projects.appendingPathComponent("Acme Robotics/Invoices/INV-1042.txt")
        let elsewhere = try temp.file("Elsewhere/notes.txt", "bluefin fattura")
        for file in [filed, elsewhere] {
            let result = try call(setup.server, "move", ["path": file.path, "folder": invoices])
            #expect(isError(result))
            #expect(text(result).contains("not in a folder Swoop watches"))
            #expect(FileManager.default.fileExists(atPath: file.path))
        }

        // Destination outside the indexed folders: an unrelated folder, a watched folder, a project root itself.
        let outside = try temp.folder("Elsewhere")
        for folder in [outside, setup.demo.desktop, setup.demo.projects] {
            let result = try call(setup.server, "move", ["path": downloadsFile.path, "folder": folder.path])
            #expect(isError(result), "\(folder.path)")
            #expect(text(result).contains("not one of Swoop's destination folders"))
        }

        // Bad arguments are explained, not crashed on.
        #expect(isError(try call(setup.server, "move", ["path": downloadsFile.path])))
        #expect(isError(try call(setup.server, "move", ["path": "relative/file.txt", "folder": invoices])))
        #expect(isError(try call(setup.server, "move", ["path": setup.demo.downloads.appendingPathComponent("missing.pdf").path, "folder": invoices])))

        #expect(FileManager.default.fileExists(atPath: downloadsFile.path))
        #expect(try Journal(path: setup.journalPath).recentMoves().isEmpty, "nothing was attempted")
    }

    @Test func malformedLinesGetErrorsAndServingContinues() throws {
        let temp = try TempDir()
        defer { temp.remove() }
        let server = try setup(temp).server
        var input = [
            "{not json",
            "",
            #"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#,
            #"{"jsonrpc":"2.0","id":2,"method":"no/such/method"}"#,
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"delete_everything"}}"#,
            #"{"jsonrpc":"2.0","id":4,"method":"tools/list"}"#,
        ][...]
        var output: [[String: Any]] = []
        server.serve(readLine: { input.popFirst() }, write: { line in
            if let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] { output.append(object) }
        })
        let codes = output.map { ($0["error"] as? [String: Any])?["code"] as? Int }
        #expect(codes == [-32700, -32600, -32601, -32602, nil])
        #expect(output.first?["id"] is NSNull)
        #expect(output.last?["id"] as? Int == 4)
        #expect(((output.last?["result"] as? [String: Any])?["tools"] as? [Any])?.count == 4)
    }
}
