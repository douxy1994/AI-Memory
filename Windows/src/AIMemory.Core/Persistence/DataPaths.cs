// AI Memory
// Copyright © 2026 douxy1994
// SPDX-License-Identifier: AGPL-3.0-only
//
namespace AIMemory.Core.Persistence;

public static class DataPaths
{
    // Explicit process-local profile for desktop acceptance tests. Normal launches
    // never set this; do not persist it or derive it from downloaded content.
    public static string? TestProfileDirectory { get; private set; }

    public static void UseTestProfile(string directory)
    {
        if (!Path.IsPathFullyQualified(directory))
            throw new ArgumentException("Test profile requires an absolute path.", nameof(directory));
        var path = Path.GetFullPath(directory);
        var normal = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AIMemory");
        if (path.TrimEnd(Path.DirectorySeparatorChar).Equals(normal, StringComparison.OrdinalIgnoreCase))
            throw new ArgumentException("Test profile must not use the normal data directory.", nameof(directory));
        TestProfileDirectory = path;
    }

    public static string SupportDirectory =>
        TestProfileDirectory ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "AIMemory");

    public static string DatabasePath => Path.Combine(SupportDirectory, "aimemory.db");
    public static string SettingsPath => Path.Combine(SupportDirectory, "settings.json");
    public static string TrashDirectory => Path.Combine(SupportDirectory, "trash");
    public static string BackupDirectory => Path.Combine(SupportDirectory, "backups");
    public static string HandoffDirectory => Path.Combine(SupportDirectory, "handoffs");
    public static string UpdateDirectory => Path.Combine(SupportDirectory, "updates");
    public static string HelperDirectory => Path.Combine(SupportDirectory, "helpers");
    public static string McpHelperPath => Path.Combine(
        HelperDirectory,
        "aimemory-mcp.exe");

    public static IReadOnlyList<string> ChatMemDatabaseCandidates =>
    [
        Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "ChatMem", "chatmem.db"),
        Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "ChatMem", "chatmem.db"),
    ];

    public static IReadOnlyList<string> ChatMemSettingsCandidates =>
    [
        Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "ChatMem", "settings.json"),
        Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "ChatMem", "settings.json"),
    ];

    public static void EnsureDirectories()
    {
        Directory.CreateDirectory(SupportDirectory);
        Directory.CreateDirectory(TrashDirectory);
        Directory.CreateDirectory(BackupDirectory);
        Directory.CreateDirectory(HandoffDirectory);
        Directory.CreateDirectory(HelperDirectory);
        Directory.CreateDirectory(UpdateDirectory);
    }
}
