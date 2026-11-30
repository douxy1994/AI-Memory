// AI Memory
// Copyright © 2026 douxy1994
// SPDX-License-Identifier: AGPL-3.0-only
//
import XCTest
import SQLite3
@testable import AIMemory

final class NativeHistoryImporterTests: XCTestCase {
    func testInstalledHistorySynchronizationIsLaunchSafeAndDetectsAfterImport() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeLaunchSyncTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB, home: root)

        let codexRoot = root.appendingPathComponent(".codex")
        try FileManager.default.createDirectory(
            at: codexRoot,
            withIntermediateDirectories: true
        )
        let rollout = codexRoot.appendingPathComponent("launch-sync.jsonl")
        let lines = [
            #"{"timestamp":"2026-08-09T01:00:00Z","type":"session_meta","payload":{"id":"codex-1","cwd":"/workspace/launch-sync"}}"#,
            #"{"timestamp":"2026-08-09T01:01:00Z","type":"event_msg","payload":{"type":"user_message","message":"Auto import me"}}"#,
            #"{"timestamp":"2026-08-09T01:02:00Z","type":"event_msg","payload":{"type":"agent_message","message":"Imported"}}"#,
        ]
        try Data(lines.joined(separator: "\n").utf8).write(to: rollout)
        try makeCodexDatabase(
            at: codexRoot.appendingPathComponent("state_5.sqlite"),
            rollout: rollout
        )

        let importer = NativeHistoryImporter(store: store, home: root)
        let firstLaunch = try await importer.synchronizeInstalledHistory()
        XCTAssertEqual(firstLaunch.imported["codex"], 1)
        XCTAssertEqual(firstLaunch.availableAgents, ["codex"])
        let firstConversations = try await store.listConversations(agent: "codex")
        XCTAssertEqual(firstConversations.map(\.id), ["codex-1"])

        let secondLaunch = try await importer.synchronizeInstalledHistory()
        XCTAssertEqual(secondLaunch.imported["codex"], 1)
        XCTAssertEqual(secondLaunch.availableAgents, ["codex"])
        let secondConversations = try await store.listConversations(agent: "codex")
        XCTAssertEqual(secondConversations.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: rollout.path))
    }

    func testCodexAndClaudeImportUseReadOnlySourceHistories() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeHistoryImporterTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB)

        let codexRoot = root.appendingPathComponent(".codex")
        try FileManager.default.createDirectory(at: codexRoot, withIntermediateDirectories: true)
        let rollout = codexRoot.appendingPathComponent("rollout.jsonl")
        let codexLines = [
            #"{"timestamp":"2026-07-23T10:00:00Z","type":"session_meta","payload":{"id":"codex-1","cwd":"/workspace/codex-project"}}"#,
            #"{"timestamp":"2026-07-23T10:01:00Z","type":"event_msg","payload":{"type":"user_message","message":"Implement native storage"}}"#,
            #"{"timestamp":"2026-07-23T10:02:00Z","type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"pwd\"}","call_id":"call-1"}}"#,
            #"{"timestamp":"2026-07-23T10:03:00Z","type":"response_item","payload":{"type":"function_call_output","call_id":"call-1","output":"ok"}}"#,
            #"{"timestamp":"2026-07-23T10:04:00Z","type":"event_msg","payload":{"type":"agent_message","message":"Done"}}"#,
        ]
        try Data(codexLines.joined(separator: "\n").utf8).write(to: rollout)
        try makeCodexDatabase(
            at: codexRoot.appendingPathComponent("state_5.sqlite"),
            rollout: rollout
        )

        let claudeProject = root.appendingPathComponent(".claude/projects/-tmp-claude-project")
        try FileManager.default.createDirectory(
            at: claudeProject,
            withIntermediateDirectories: true
        )
        let claude = claudeProject.appendingPathComponent("claude-1.jsonl")
        let claudeLines = [
            #"{"type":"user","uuid":"u1","timestamp":"2026-07-23T11:00:00Z","cwd":"/workspace/claude-project","message":{"role":"user","content":"Review migration"}}"#,
            #"{"type":"assistant","uuid":"a1","timestamp":"2026-07-23T11:01:00Z","message":{"role":"assistant","id":"api-1","content":[{"type":"text","text":"Reviewed"},{"type":"tool_use","id":"tool-1","name":"Read","input":{"file_path":"/workspace/a"}}]}}"#,
            #"{"type":"user","uuid":"r1","timestamp":"2026-07-23T11:02:00Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"tool-1","content":"contents"}]}}"#,
        ]
        try Data(claudeLines.joined(separator: "\n").utf8).write(to: claude)

        let importer = NativeHistoryImporter(store: store, home: root)
        let report = await importer.importAll()
        XCTAssertEqual(report.imported["codex"], 1)
        XCTAssertEqual(report.imported["claude"], 1)
        XCTAssertTrue(report.warnings.isEmpty)

        let codexDetail = try await store.readConversation(agent: "codex", id: "codex-1")
        XCTAssertEqual(codexDetail.projectDir, "/workspace/codex-project")
        XCTAssertEqual(codexDetail.messages.flatMap(\.toolCalls).first?.name, "exec_command")
        let claudeDetail = try await store.readConversation(agent: "claude", id: "claude-1")
        XCTAssertEqual(claudeDetail.messages.flatMap(\.toolCalls).first?.output, "contents")

        XCTAssertTrue(FileManager.default.fileExists(atPath: rollout.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: claude.path))
    }

    func testGeminiAndHermesImportPreserveToolsAndSourceFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeHistoryImporterMoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB)

        let geminiChat = root.appendingPathComponent(".gemini/tmp/project/chats/session.json")
        try FileManager.default.createDirectory(
            at: geminiChat.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let gemini: [String: Any] = [
            "sessionId": "gemini-1",
            "projectPath": "/workspace/gemini-project",
            "startTime": "2026-07-23T12:00:00Z",
            "lastUpdated": "2026-07-23T12:02:00Z",
            "messages": [
                [
                    "id": "g-user",
                    "type": "user",
                    "timestamp": "2026-07-23T12:00:00Z",
                    "content": "Inspect native importer",
                ],
                [
                    "id": "g-agent",
                    "type": "gemini",
                    "timestamp": "2026-07-23T12:01:00Z",
                    "content": "Inspected",
                    "toolCalls": [[
                        "id": "g-tool",
                        "name": "write_file",
                        "args": ["file_path": "/workspace/gemini-project/a.swift"],
                        "resultDisplay": "ok",
                        "status": "success",
                    ]],
                ],
            ],
        ]
        try JSONSerialization.data(withJSONObject: gemini).write(to: geminiChat)

        let hermesDB = root.appendingPathComponent(".hermes/state.db")
        try FileManager.default.createDirectory(
            at: hermesDB.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try makeHermesDatabase(at: hermesDB)

        let importer = NativeHistoryImporter(store: store, home: root)
        let report = await importer.importAll()
        XCTAssertEqual(report.imported["gemini"], 1)
        XCTAssertEqual(report.imported["hermes"], 1)
        XCTAssertTrue(report.warnings.isEmpty)

        let geminiDetail = try await store.readConversation(agent: "gemini", id: "gemini-1")
        XCTAssertEqual(geminiDetail.messages.flatMap(\.toolCalls).first?.output, "ok")
        XCTAssertEqual(geminiDetail.fileChanges.first?.path, "/workspace/gemini-project/a.swift")
        let hermesDetail = try await store.readConversation(agent: "hermes", id: "hermes-1")
        XCTAssertEqual(hermesDetail.messages.flatMap(\.toolCalls).first?.output, "terminal output")
        XCTAssertTrue(FileManager.default.fileExists(atPath: geminiChat.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: hermesDB.path))
    }

    func testKimiAntigravityOpenCodeAndZCodeImportReadOnly() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeAdditionalHistoryTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB)

        let kimiSession = root.appendingPathComponent(
            ".kimi-code/sessions/work/session-kimi"
        )
        try FileManager.default.createDirectory(
            at: kimiSession.appendingPathComponent("agents/main"),
            withIntermediateDirectories: true
        )
        let kimiState: [String: Any] = [
            "title": "Kimi fixture",
            "workDir": "/workspace/kimi-project",
            "createdAt": "2026-07-23T13:00:00Z",
            "updatedAt": "2026-07-23T13:03:00Z",
        ]
        try JSONSerialization.data(withJSONObject: kimiState)
            .write(to: kimiSession.appendingPathComponent("state.json"))
        let kimiWire = [
            #"{"type":"turn.prompt","time":1784797200000,"input":[{"type":"text","text":"Edit Kimi file"}]}"#,
            #"{"type":"context.append_loop_event","time":1784797260000,"event":{"type":"tool.call","turnId":"t","step":1,"toolCallId":"k-tool","name":"write_file","args":{"file_path":"/workspace/kimi-project/a.swift"}}}"#,
            #"{"type":"context.append_loop_event","time":1784797320000,"event":{"type":"tool.result","turnId":"t","step":1,"toolCallId":"k-tool","result":{"output":"written","isError":false}}}"#,
            #"{"type":"context.append_loop_event","time":1784797380000,"event":{"type":"content.part","turnId":"t","step":1,"part":{"type":"text","text":"Done"}}}"#,
        ]
        let kimiWireURL = kimiSession.appendingPathComponent("agents/main/wire.jsonl")
        try Data(kimiWire.joined(separator: "\n").utf8).write(to: kimiWireURL)

        let antiURL = root.appendingPathComponent(
            ".gemini/antigravity/brain/anti-1/.system_generated/logs/transcript.jsonl"
        )
        try FileManager.default.createDirectory(
            at: antiURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let antiLines = [
            #"{"source":"USER_EXPLICIT","type":"MESSAGE","status":"SUCCESS","content":"<USER_REQUEST>Review Antigravity</USER_REQUEST>","created_at":"2026-07-23T14:00:00Z"}"#,
            #"{"source":"MODEL","type":"MESSAGE","status":"SUCCESS","content":"Reviewed","created_at":"2026-07-23T14:01:00Z","tool_calls":[{"name":"write_file","args":{"cwd":"/workspace/anti-project","file_path":"/workspace/anti-project/a.swift"}}]}"#,
        ]
        try Data(antiLines.joined(separator: "\n").utf8).write(to: antiURL)

        let zcodeURL = root.appendingPathComponent(
            ".zcode/v2/sessions/profile-1/task-1.json"
        )
        try FileManager.default.createDirectory(
            at: zcodeURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let zcode: [String: Any] = [
            "meta": [
                "taskId": "task-1",
                "provider": "claude",
                "title": "ZCode fixture",
                "workspacePath": "/workspace/zcode-project",
                "createdAt": 1_784_797_200_000,
                "updatedAt": 1_784_797_320_000,
                "changeSummary": [
                    "files": [["path": "/workspace/zcode-project/a.swift", "added": 2, "removed": 0]]
                ],
            ],
            "messages": [
                ["role": "user", "content": "Review ZCode", "timestamp": 1_784_797_200_000],
                [
                    "role": "assistant",
                    "content": "Reviewed",
                    "timestamp": 1_784_797_260_000,
                    "tools": [[
                        "title": "Read",
                        "input": ["file_path": "/workspace/zcode-project/a.swift"],
                        "output": "contents",
                        "status": "completed",
                    ]],
                ],
            ],
        ]
        try JSONSerialization.data(withJSONObject: zcode).write(to: zcodeURL)

        let openCodeDB = root.appendingPathComponent(
            ".local/share/opencode/opencode.db"
        )
        try FileManager.default.createDirectory(
            at: openCodeDB.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try makeOpenCodeDatabase(at: openCodeDB)

        let report = await NativeHistoryImporter(store: store, home: root).importAll()
        XCTAssertEqual(report.imported["kimi"], 1)
        XCTAssertEqual(report.imported["antigravity"], 1)
        XCTAssertEqual(report.imported["opencode"], 1)
        XCTAssertEqual(report.imported["zcode"], 1)
        XCTAssertTrue(report.warnings.isEmpty)

        let kimi = try await store.readConversation(agent: "kimi", id: "session-kimi")
        XCTAssertEqual(kimi.messages.flatMap(\.toolCalls).first?.output, "written")
        let anti = try await store.readConversation(agent: "antigravity", id: "anti-1")
        XCTAssertEqual(anti.projectDir, "/workspace/anti-project")
        let openCode = try await store.readConversation(agent: "opencode", id: "oc-1")
        XCTAssertEqual(openCode.messages.flatMap(\.toolCalls).first?.output, "ok")
        let zcodeDetail = try await store.readConversation(
            agent: "zcode",
            id: "claude:task:profile-1:task-1"
        )
        XCTAssertEqual(zcodeDetail.fileChanges.first?.changeType, "created")

        for source in [kimiWireURL, antiURL, zcodeURL, openCodeDB] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        }
    }

    func testSystemTemporaryWorkspaceIsSkippedWithoutTouchingSource() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeTemporaryImport-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("app.db")
        let database = try NativeDatabase(url: databaseURL)
        _ = try await database.currentSchemaVersion()
        let codex = root.appendingPathComponent(".codex")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        let rollout = codex.appendingPathComponent("temporary.jsonl")
        let text = #"{"type":"session_meta","payload":{"cwd":"/private/tmp/review"}}"#
            + "\n" + #"{"type":"event_msg","payload":{"type":"user_message","message":"Review fixture"}}"#
        let source = Data(text.utf8)
        try source.write(to: rollout)
        try makeCodexDatabase(at: codex.appendingPathComponent("state_5.sqlite"), rollout: rollout)
        let store = NativeConversationStore(databaseURL: databaseURL, home: root)
        let report = await NativeHistoryImporter(store: store, home: root).importAgent(.codex)
        XCTAssertEqual(report.imported["codex"], 0)
        let conversations = try await store.listConversations(agent: "codex")
        XCTAssertTrue(conversations.isEmpty)
        XCTAssertEqual(try Data(contentsOf: rollout), source)
    }

    func testImportCodexReadsItemCompletedRolloutNormalizesExtendedPathAndSkipsSubagents() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeCodexItemCompleted-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB, home: root)

        let codexRoot = root.appendingPathComponent(".codex")
        let sessionsDir = codexRoot.appendingPathComponent("sessions/2026/11/24", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let mainRollout = sessionsDir.appendingPathComponent("rollout-main.jsonl")
        let mainLines = [
            #"{"timestamp":"2026-11-24T08:41:02Z","type":"session_meta","payload":{"cwd":"\\\\?\\E:\\X\\ProjectA"}}"#,
            #"{"timestamp":"2026-11-24T08:41:03Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"u1","content":[{"type":"text","text":"Inspect the satellite imagery"}]}}}"#,
            #"{"timestamp":"2026-11-24T08:41:05Z","type":"response_item","payload":{"type":"custom_tool_call","call_id":"c1","name":"exec_command","input":"{\"cmd\":\"dir\"}"}}"#,
            #"{"timestamp":"2026-11-24T08:41:06Z","type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c1","output":"ok"}}"#,
            #"{"timestamp":"2026-11-24T08:41:07Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"a1","content":[{"type":"Text","text":"Found 5 candidate polygons."}]}}}"#,
        ]
        try Data(mainLines.joined(separator: "\n").utf8).write(to: mainRollout)

        let subagentRollout = sessionsDir.appendingPathComponent("rollout-subagent.jsonl")
        let subLines = [
            #"{"timestamp":"2026-11-24T08:42:00Z","type":"session_meta","payload":{"cwd":"\\\\?\\E:\\X\\ProjectA","source":{"subagent":{"thread_spawn":{"parent_thread_id":"main-1"}}}}}"#,
            #"{"timestamp":"2026-11-24T08:42:01Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"su1","content":[{"type":"text","text":"Subagent task"}]}}}"#,
            #"{"timestamp":"2026-11-24T08:42:02Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"sa1","content":[{"type":"Text","text":"Subagent done"}]}}}"#,
        ]
        try Data(subLines.joined(separator: "\n").utf8).write(to: subagentRollout)

        let stateURL = codexRoot.appendingPathComponent("state_5.sqlite")
        var raw: OpaquePointer?
        guard sqlite3_open(stateURL.path, &raw) == SQLITE_OK, let raw else {
            throw TestError.sqlite
        }
        let sql = """
        CREATE TABLE threads(
          id TEXT, rollout_path TEXT, cwd TEXT, title TEXT,
          created_at INTEGER, updated_at INTEGER, source TEXT
        );
        INSERT INTO threads VALUES(
          'main-1', '\\\\?\\\(mainRollout.path)', '\\\\?\\E:\\X\\ProjectA', 'Main Title',
          1795509662, 1795509667, 'vscode'
        );
        INSERT INTO threads VALUES(
          'sub-1', '\\\\?\\\(subagentRollout.path)', '\\\\?\\E:\\X\\ProjectA', '',
          1795509720, 1795509722, '{"subagent":{"thread_spawn":{"parent_thread_id":"main-1"}}}'
        );
        """
        XCTAssertEqual(sqlite3_exec(raw, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(raw)

        let importer = NativeHistoryImporter(store: store, home: root)
        let report = await importer.importAgent(.codex)
        XCTAssertEqual(report.imported["codex"], 1)

        let detail = try await store.readConversation(agent: "codex", id: "main-1")
        XCTAssertEqual(detail.projectDir, #"E:\X\ProjectA"#)
        XCTAssertEqual(detail.storagePath, mainRollout.path)
        XCTAssertEqual(detail.messages.count, 3)
        XCTAssertEqual(detail.messages[0].role, "user")
        XCTAssertEqual(detail.messages[0].content, "Inspect the satellite imagery")
        XCTAssertEqual(detail.messages[1].role, "assistant")
        XCTAssertEqual(detail.messages[1].toolCalls.count, 1)
        XCTAssertEqual(detail.messages[1].toolCalls[0].name, "exec_command")
        XCTAssertEqual(detail.messages[1].toolCalls[0].output, "ok")
        XCTAssertEqual(detail.messages[2].role, "assistant")
        XCTAssertEqual(detail.messages[2].content, "Found 5 candidate polygons.")
        let listed = try await store.listConversations(agent: "codex")
        XCTAssertEqual(listed.map(\.id), ["main-1"])
    }

    func testImportCodexReadsCompressedZstThreadFromThreadHistorySqlite() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeCodexZstHistory-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB, home: root)

        let codexRoot = root.appendingPathComponent(".codex")
        let sessionsDir = codexRoot.appendingPathComponent("sessions/2026/11/17", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)

        let logicalJsonl = sessionsDir.appendingPathComponent("rollout-compressed.jsonl")
        let actualZst = URL(fileURLWithPath: logicalJsonl.path + ".zst")
        try Data([0x28, 0xB5, 0x2F, 0xFD]).write(to: actualZst)

        let stateURL = codexRoot.appendingPathComponent("state_5.sqlite")
        var stateDB: OpaquePointer?
        guard sqlite3_open(stateURL.path, &stateDB) == SQLITE_OK, let stateDB else {
            throw TestError.sqlite
        }
        let stateSQL = """
        CREATE TABLE threads(
          id TEXT, rollout_path TEXT, cwd TEXT, title TEXT,
          created_at INTEGER, updated_at INTEGER, source TEXT
        );
        INSERT INTO threads VALUES(
          'zst-thread-1', '\\\\?\\\(logicalJsonl.path)', '\\\\?\\C:\\Users\\demo\\Repo', 'Compressed Session',
          1794899000, 1794899200, 'vscode'
        );
        """
        XCTAssertEqual(sqlite3_exec(stateDB, stateSQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(stateDB)

        let historyURL = codexRoot.appendingPathComponent("thread_history_1.sqlite")
        var historyDB: OpaquePointer?
        guard sqlite3_open(historyURL.path, &historyDB) == SQLITE_OK, let historyDB else {
            throw TestError.sqlite
        }
        let historySQL = """
        CREATE TABLE thread_items(
          thread_id TEXT, turn_id TEXT, item_id TEXT,
          rollout_ordinal INTEGER, created_at_ms INTEGER,
          item_json TEXT, item_type TEXT
        );
        INSERT INTO thread_items VALUES(
          'zst-thread-1', 't1', 'i1', 1, 1794899010000,
          '{"type":"userMessage","id":"i1","content":[{"type":"text","text":"Fix the parser"}]}',
          'userMessage'
        );
        INSERT INTO thread_items VALUES(
          'zst-thread-1', 't1', 'i2', 2, 1794899050000,
          '{"type":"agentMessage","id":"i2","text":"Parser updated and verified."}',
          'agentMessage'
        );
        INSERT INTO thread_items VALUES(
          'zst-thread-1', 't1', 'i3', 3, 1794899060000,
          '{"type":"commandExecution","id":"c1","command":"dotnet test","aggregatedOutput":"Passed","status":"completed"}',
          'commandExecution'
        );
        INSERT INTO thread_items VALUES(
          'zst-thread-1', 't1', 'i4', 4, 1794899065000,
          '{"type":"mcpToolCall","id":"m1","server":"aimemory","tool":"get_repo_memory","arguments":{"repo_root":"C:\\\\Users\\\\demo\\\\Repo"},"result":{"ok":true},"status":"completed"}',
          'mcpToolCall'
        );
        INSERT INTO thread_items VALUES(
          'zst-thread-1', 't1', 'i4b', 5, 1794899068000,
          '{"type":"mcpToolCall","id":"m2","server":"aimemory","tool":"scan_repo_conversations","arguments":null,"result":null,"error":{"message":"timeout"},"status":"failed"}',
          'mcpToolCall'
        );
        INSERT INTO thread_items VALUES(
          'zst-thread-1', 't1', 'i5', 6, 1794899070000,
          '{"type":"fileChange","id":"f1","changes":[{"path":"\\\\\\\\?\\\\C:\\\\Users\\\\demo\\\\Repo\\\\Parser.cs","kind":{"type":"update"}}]}',
          'fileChange'
        );
        """
        XCTAssertEqual(sqlite3_exec(historyDB, historySQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(historyDB)

        let importer = NativeHistoryImporter(store: store, home: root)
        let report = await importer.importAgent(.codex)
        XCTAssertEqual(report.imported["codex"], 1)

        let detail = try await store.readConversation(agent: "codex", id: "zst-thread-1")
        XCTAssertEqual(detail.projectDir, #"C:\Users\demo\Repo"#)
        XCTAssertEqual(detail.storagePath, actualZst.path)
        XCTAssertEqual(detail.messages.count, 2)
        XCTAssertEqual(detail.messages[0].content, "Fix the parser")
        XCTAssertEqual(detail.messages[1].content, "Parser updated and verified.")
        XCTAssertEqual(detail.messages[1].toolCalls.count, 3)
        XCTAssertEqual(detail.messages[1].toolCalls[0].name, "shell")
        XCTAssertEqual(detail.messages[1].toolCalls[1].name, "aimemory.get_repo_memory")
        XCTAssertEqual(detail.messages[1].toolCalls[2].name, "aimemory.scan_repo_conversations")
        XCTAssertEqual(detail.messages[1].toolCalls[2].status, "error")
        XCTAssertTrue(detail.messages[1].toolCalls[2].output?.contains("timeout") == true)
        XCTAssertEqual(detail.fileChanges.count, 1)
        XCTAssertEqual(detail.fileChanges[0].path, #"C:\Users\demo\Repo\Parser.cs"#)
    }

    func testImportCodexFallsBackToResponseItemMessagesFilteringInjectedPrompts() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeCodexFallback-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let appDB = root.appendingPathComponent("app/aimemory.db")
        var database: NativeDatabase? = try NativeDatabase(url: appDB)
        _ = try await database?.currentSchemaVersion()
        database = nil
        let store = NativeConversationStore(databaseURL: appDB, home: root)

        let sessionsDir = root.appendingPathComponent(".codex/sessions/2026/11/28", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        let rollout = sessionsDir.appendingPathComponent("fallback-session.jsonl")
        let lines = [
            #"{"timestamp":"2026-11-28T10:00:00Z","type":"session_meta","payload":{"cwd":"/workspace/fallback-repo"}}"#,
            #"{"timestamp":"2026-11-28T10:00:01Z","type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"System instruction"}]}}"#,
            #"{"timestamp":"2026-11-28T10:00:02Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<INSTRUCTIONS>injected</INSTRUCTIONS>"}]}}"#,
            #"{"timestamp":"2026-11-28T10:00:03Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Ship the macOS DMG"}]}}"#,
            #"{"timestamp":"2026-11-28T10:00:04Z","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Packaging complete."}]}}"#,
        ]
        try Data(lines.joined(separator: "\n").utf8).write(to: rollout)

        let importer = NativeHistoryImporter(store: store, home: root)
        let report = await importer.importAgent(.codex)
        XCTAssertEqual(report.imported["codex"], 1)

        let detail = try await store.readConversation(agent: "codex", id: "fallback-session")
        XCTAssertEqual(detail.messages.map(\.role), ["user", "assistant"])
        XCTAssertEqual(detail.messages.map(\.content), ["Ship the macOS DMG", "Packaging complete."])
    }

    private func makeCodexDatabase(at url: URL, rollout: URL) throws {
        var raw: OpaquePointer?
        guard sqlite3_open(url.path, &raw) == SQLITE_OK, let raw else {
            throw TestError.sqlite
        }
        defer { sqlite3_close(raw) }
        let sql = """
        CREATE TABLE threads(
          id TEXT, rollout_path TEXT, cwd TEXT, title TEXT,
          created_at INTEGER, updated_at INTEGER, source TEXT
        );
        INSERT INTO threads VALUES(
          'codex-1', '\(rollout.path)', '/workspace/fallback', 'Native importer',
          1784797200, 1784797440, 'cli'
        );
        """
        guard sqlite3_exec(raw, sql, nil, nil, nil) == SQLITE_OK else {
            throw TestError.sqlite
        }
    }

    private func makeHermesDatabase(at url: URL) throws {
        var raw: OpaquePointer?
        guard sqlite3_open(url.path, &raw) == SQLITE_OK, let raw else {
            throw TestError.sqlite
        }
        defer { sqlite3_close(raw) }
        let sql = """
        CREATE TABLE sessions(
          id TEXT, title TEXT, started_at REAL, ended_at REAL,
          cwd TEXT, archived INTEGER
        );
        CREATE TABLE messages(
          id INTEGER, session_id TEXT, role TEXT, content TEXT,
          tool_calls TEXT, tool_name TEXT, timestamp REAL, active INTEGER
        );
        INSERT INTO sessions VALUES(
          'hermes-1', 'Hermes importer', 1784797200.0, 1784797320.0,
          '/workspace/hermes-project', 0
        );
        INSERT INTO messages VALUES(
          1, 'hermes-1', 'user', 'Run a command', NULL, NULL, 1784797200.0, 1
        );
        INSERT INTO messages VALUES(
          2, 'hermes-1', 'assistant', '',
          '[{"id":"h-tool","function":{"name":"terminal","arguments":"{\\"cmd\\":\\"pwd\\"}"}}]',
          NULL, 1784797260.0, 1
        );
        INSERT INTO messages VALUES(
          3, 'hermes-1', 'tool', 'terminal output', NULL, 'terminal',
          1784797320.0, 1
        );
        """
        guard sqlite3_exec(raw, sql, nil, nil, nil) == SQLITE_OK else {
            throw TestError.sqlite
        }
    }

    private func makeOpenCodeDatabase(at url: URL) throws {
        var raw: OpaquePointer?
        guard sqlite3_open(url.path, &raw) == SQLITE_OK, let raw else {
            throw TestError.sqlite
        }
        defer { sqlite3_close(raw) }
        let sql = """
        CREATE TABLE session(
          id TEXT, directory TEXT, title TEXT, time_created INTEGER,
          time_updated INTEGER, time_archived INTEGER
        );
        CREATE TABLE message(
          id TEXT, session_id TEXT, time_created INTEGER, data TEXT
        );
        CREATE TABLE part(
          id TEXT, session_id TEXT, message_id TEXT, time_created INTEGER, data TEXT
        );
        INSERT INTO session VALUES(
          'oc-1', '/workspace/opencode-project', 'OpenCode fixture',
          1784797200000, 1784797320000, NULL
        );
        INSERT INTO message VALUES(
          'oc-user', 'oc-1', 1784797200000,
          '{"role":"user","time":{"created":1784797200000}}'
        );
        INSERT INTO part VALUES(
          'p1', 'oc-1', 'oc-user', 1784797200000,
          '{"type":"text","text":"Review OpenCode"}'
        );
        INSERT INTO message VALUES(
          'oc-agent', 'oc-1', 1784797260000,
          '{"role":"assistant","time":{"created":1784797260000}}'
        );
        INSERT INTO part VALUES(
          'p2', 'oc-1', 'oc-agent', 1784797260000,
          '{"type":"tool","tool":"read","state":{"status":"completed","input":{"file_path":"/workspace/a"},"output":"ok"}}'
        );
        """
        guard sqlite3_exec(raw, sql, nil, nil, nil) == SQLITE_OK else {
            throw TestError.sqlite
        }
    }

    private enum TestError: Error {
        case sqlite
    }
}
