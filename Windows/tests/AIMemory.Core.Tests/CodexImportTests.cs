// AI Memory
// Copyright © 2026 douxy1994
// SPDX-License-Identifier: AGPL-3.0-only
//
using AIMemory.Core.Persistence;
using AIMemory.Core.Services;
using Microsoft.Data.Sqlite;
using Xunit;

namespace AIMemory.Core.Tests;

public sealed class CodexImportTests : IDisposable
{
    private readonly string _root = Path.Combine(
        Path.GetTempPath(),
        "aimemory-codex-tests-" + Guid.NewGuid().ToString("N"));

    public CodexImportTests() => Directory.CreateDirectory(_root);

    public void Dispose()
    {
        SqliteConnection.ClearAllPools();
        if (Directory.Exists(_root))
        {
            Directory.Delete(_root, recursive: true);
        }
    }

    [Fact]
    public async Task ImportCodexReadsItemCompletedRolloutNormalizesExtendedPathAndSkipsSubagents()
    {
        var home = Path.Combine(_root, "home");
        var codexRoot = Path.Combine(home, ".codex");
        var sessionsDir = Path.Combine(codexRoot, "sessions", "2026", "11", "24");
        Directory.CreateDirectory(sessionsDir);

        var mainRollout = Path.Combine(sessionsDir, "rollout-main.jsonl");
        await File.WriteAllLinesAsync(mainRollout,
        [
            """{"timestamp":"2026-11-24T08:41:02Z","type":"session_meta","payload":{"cwd":"\\\\?\\E:\\X\\ProjectA"}}""",
            """{"timestamp":"2026-11-24T08:41:03Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"u1","content":[{"type":"text","text":"Inspect the satellite imagery"}]}}}""",
            """{"timestamp":"2026-11-24T08:41:05Z","type":"response_item","payload":{"type":"custom_tool_call","call_id":"c1","name":"exec_command","input":"{\"cmd\":\"dir\"}"}}""",
            """{"timestamp":"2026-11-24T08:41:06Z","type":"response_item","payload":{"type":"custom_tool_call_output","call_id":"c1","output":"ok"}}""",
            """{"timestamp":"2026-11-24T08:41:07Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"a1","content":[{"type":"Text","text":"Found 5 candidate polygons."}]}}}""",
        ]);

        var subagentRollout = Path.Combine(sessionsDir, "rollout-subagent.jsonl");
        await File.WriteAllLinesAsync(subagentRollout,
        [
            """{"timestamp":"2026-11-24T08:42:00Z","type":"session_meta","payload":{"cwd":"\\\\?\\E:\\X\\ProjectA","source":{"subagent":{"thread_spawn":{"parent_thread_id":"main-1"}}}}}""",
            """{"timestamp":"2026-11-24T08:42:01Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"su1","content":[{"type":"text","text":"Subagent task"}]}}}""",
            """{"timestamp":"2026-11-24T08:42:02Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"sa1","content":[{"type":"Text","text":"Subagent done"}]}}}""",
        ]);

        var statePath = Path.Combine(codexRoot, "state_5.sqlite");
        await using (var state = new SqliteConnection($"Data Source={statePath}"))
        {
            await state.OpenAsync();
            var cmd = state.CreateCommand();
            cmd.CommandText = """
                CREATE TABLE threads(
                  id TEXT,rollout_path TEXT,cwd TEXT,title TEXT,
                  created_at INTEGER,updated_at INTEGER,source TEXT);
                INSERT INTO threads VALUES(
                  'main-1',$mainPath,'\\?\E:\X\ProjectA','Main Title',
                  1795509662,1795509667,'vscode');
                INSERT INTO threads VALUES(
                  'sub-1',$subPath,'\\?\E:\X\ProjectA','',
                  1795509720,1795509722,'{"subagent":{"thread_spawn":{"parent_thread_id":"main-1"}}}');
                """;
            cmd.Parameters.AddWithValue("$mainPath", @"\\?\" + mainRollout);
            cmd.Parameters.AddWithValue("$subPath", @"\\?\" + subagentRollout);
            await cmd.ExecuteNonQueryAsync();
        }

        var db = new AIMemoryDatabase(Path.Combine(_root, "aimemory.db"));
        await db.InitializeAsync();
        var repo = new ConversationRepository(db);
        var importer = new NativeHistoryImportService(repo, home);

        var imported = await importer.ImportAgentAsync("codex");

        Assert.Equal(1, imported);
        var detail = await repo.ExportAsync("main-1");
        Assert.Equal(@"E:\X\ProjectA", detail.ProjectDir);
        Assert.Equal(mainRollout, detail.StoragePath);
        Assert.Equal(3, detail.Messages.Count);
        Assert.Equal("user", detail.Messages[0].Role);
        Assert.Equal("Inspect the satellite imagery", detail.Messages[0].Content);
        Assert.Equal("assistant", detail.Messages[1].Role);
        Assert.Single(detail.Messages[1].ToolCalls);
        Assert.Equal("exec_command", detail.Messages[1].ToolCalls[0].Name);
        Assert.Equal("ok", detail.Messages[1].ToolCalls[0].Output);
        Assert.Equal("assistant", detail.Messages[2].Role);
        Assert.Equal("Found 5 candidate polygons.", detail.Messages[2].Content);
        Assert.Null(await repo.FindAsync("sub-1"));
    }

    [Fact]
    public async Task ImportCodexReadsCompressedZstThreadFromThreadHistorySqlite()
    {
        var home = Path.Combine(_root, "home");
        var codexRoot = Path.Combine(home, ".codex");
        var sessionsDir = Path.Combine(codexRoot, "sessions", "2026", "11", "17");
        Directory.CreateDirectory(sessionsDir);

        // Only .jsonl.zst exists on disk; state_5.sqlite still points to .jsonl
        var logicalJsonl = Path.Combine(sessionsDir, "rollout-compressed.jsonl");
        var actualZst = logicalJsonl + ".zst";
        await File.WriteAllBytesAsync(actualZst, [0x28, 0xB5, 0x2F, 0xFD]);

        var statePath = Path.Combine(codexRoot, "state_5.sqlite");
        await using (var state = new SqliteConnection($"Data Source={statePath}"))
        {
            await state.OpenAsync();
            var cmd = state.CreateCommand();
            cmd.CommandText = """
                CREATE TABLE threads(
                  id TEXT,rollout_path TEXT,cwd TEXT,title TEXT,
                  created_at INTEGER,updated_at INTEGER,source TEXT);
                INSERT INTO threads VALUES(
                  'zst-thread-1',$path,'\\?\C:\Users\demo\Repo','Compressed Session',
                  1794899000,1794899200,'vscode');
                """;
            cmd.Parameters.AddWithValue("$path", @"\\?\" + logicalJsonl);
            await cmd.ExecuteNonQueryAsync();
        }

        var historyPath = Path.Combine(codexRoot, "thread_history_1.sqlite");
        await using (var history = new SqliteConnection($"Data Source={historyPath}"))
        {
            await history.OpenAsync();
            var cmd = history.CreateCommand();
            cmd.CommandText = """
                CREATE TABLE thread_items(
                  thread_id TEXT, turn_id TEXT, item_id TEXT,
                  rollout_ordinal INTEGER, created_at_ms INTEGER,
                  item_json TEXT, item_type TEXT);
                INSERT INTO thread_items VALUES(
                  'zst-thread-1','t1','i1',1,1794899010000,
                  '{"type":"userMessage","id":"i1","content":[{"type":"text","text":"Fix the parser"}]}',
                  'userMessage');
                INSERT INTO thread_items VALUES(
                  'zst-thread-1','t1','i2',2,1794899050000,
                  '{"type":"agentMessage","id":"i2","text":"Parser updated and verified."}',
                  'agentMessage');
                INSERT INTO thread_items VALUES(
                  'zst-thread-1','t1','i3',3,1794899060000,
                  '{"type":"commandExecution","id":"c1","command":"dotnet test","aggregatedOutput":"Passed","status":"completed"}',
                  'commandExecution');
                INSERT INTO thread_items VALUES(
                  'zst-thread-1','t1','i4',4,1794899070000,
                  '{"type":"fileChange","id":"f1","changes":[{"path":"\\\\?\\C:\\Users\\demo\\Repo\\Parser.cs","kind":{"type":"update"}}]}',
                  'fileChange');
                """;
            await cmd.ExecuteNonQueryAsync();
        }

        var db = new AIMemoryDatabase(Path.Combine(_root, "aimemory.db"));
        await db.InitializeAsync();
        var repo = new ConversationRepository(db);
        var importer = new NativeHistoryImportService(repo, home);

        var imported = await importer.ImportAgentAsync("codex");

        Assert.Equal(1, imported);
        var detail = await repo.ExportAsync("zst-thread-1");
        Assert.Equal(@"C:\Users\demo\Repo", detail.ProjectDir);
        Assert.Equal(actualZst, detail.StoragePath);
        Assert.Equal(2, detail.Messages.Count);
        Assert.Equal("Fix the parser", detail.Messages[0].Content);
        Assert.Equal("Parser updated and verified.", detail.Messages[1].Content);
        Assert.Single(detail.Messages[1].ToolCalls);
        Assert.Equal("shell", detail.Messages[1].ToolCalls[0].Name);
        Assert.Single(detail.FileChanges);
        Assert.Equal(@"C:\Users\demo\Repo\Parser.cs", detail.FileChanges[0].Path);
    }
}
