<!--
Copyright © 2026 douxy1994
SPDX-License-Identifier: AGPL-3.0-only
-->

# macOS 同步检查与开发交接：Windows 0.1.6

日期：2026-11-30（Asia/Shanghai）。目标：在保留 macOS 原生 SwiftUI / AppKit / Liquid Glass 体验和用户数据的前提下，将 Windows `0.1.6` 的核心修复与易用性改进同步到 macOS，完成 XCTest 与实机验收后构建 `AI-Memory-0.1.6-macOS-universal.dmg` 并上传至 GitHub `v0.1.6` Release。

## 1. 基线与范围

- Windows 0.1.6 更新说明：[docs/RELEASE_NOTES_0.1.6.md](docs/RELEASE_NOTES_0.1.6.md)
- Windows 侧主要参考实现：
  - Codex 导入修复：[NativeHistoryImportService.cs](Windows/src/AIMemory.Core/Services/NativeHistoryImportService.cs)
  - 交接包富摘要与 `.md` 导出：[RecoveryService.cs](Windows/src/AIMemory.Core/Services/RecoveryService.cs)、[DataPaths.cs](Windows/src/AIMemory.Core/Persistence/DataPaths.cs)
  - 交接包弹窗：[HandoffDialogHelper.cs](Windows/src/AIMemory.Windows/Services/HandoffDialogHelper.cs)
  - 记忆/交接与工作台精简：[MemoryPage.xaml](Windows/src/AIMemory.Windows/Pages/MemoryPage.xaml)、[MemoryPage.xaml.cs](Windows/src/AIMemory.Windows/Pages/MemoryPage.xaml.cs)、[ConversationPage.xaml](Windows/src/AIMemory.Windows/Pages/ConversationPage.xaml)、[WorkbenchPage.xaml](Windows/src/AIMemory.Windows/Pages/WorkbenchPage.xaml)
  - Codex 导入单元测试：[CodexImportTests.cs](Windows/tests/AIMemory.Core.Tests/CodexImportTests.cs)
- 当前 `v0.1.6` Release 先行包含 Windows x64 安装程序（`AI-Memory-0.1.6-Windows-x64-Setup.exe` 与 `.sha256`）。macOS 在本仓库中仍保留 `0.1.5` 版本号，待 macOS 完成本交接清单并验收后再升至 `0.1.6`（build `6`）并上传 DMG。

---

## 2. 新版 Codex 对话识别修复（高优先级）

### 问题根因（macOS 与 Windows 相同）
新版 Codex（桌面端及近期 CLI）发生两项存储变更，导致 [NativeHistoryImporter.swift](AIMemory/Services/NativeHistoryImporter.swift) 中的 `importCodex` 无法识别最近会话：

1. **Rollout 文件被 Zstd 压缩为 `.jsonl.zst`**：`~/.codex/state_5.sqlite` 的 `threads.rollout_path` 仍记录 `.jsonl`，但磁盘文件已被压缩为 `*.jsonl.zst`。`NativeHistoryImporter.swift` 第 146 行 `FileManager.default.fileExists(atPath: rolloutPath)` 直接返回 `false` 导致大量会话被跳过。
2. **新版 `.jsonl` 不再输出 `event_msg/user_message` 与 `event_msg/agent_message`**：
   - 新版改为输出 `type == "event_msg"` + `payload.type == "item_completed"`，其中 `payload.item.type` 为 `"UserMessage"` / `"AgentMessage"`（大小写不敏感），文本位于 `item.text` 或 `item.content` 数组中 `type` 为 `text` / `Text` / `input_text` / `output_text` 的元素。
   - 工具调用新增 `type == "response_item"` + `payload.type == "custom_tool_call"`（参数可能在 `arguments` 或 `input`）与 `"custom_tool_call_output"`。
   - 若既没有旧版 `user_message`/`agent_message` 也没有 `item_completed`，应回退解析 `type == "response_item"` + `payload.type == "message"`（`role` 为 `"user"` 或 `"assistant"`，跳过 `"developer"` 及以 `# AGENTS.md instructions` / `<environment_context>` / `<app-context>` / `<INSTRUCTIONS>` 开头的注入消息）。
3. **Codex 新增原生结构化历史库 `~/.codex/thread_history_1.sqlite`**：
   - 核心表：`thread_items(thread_id, turn_id, item_id, rollout_ordinal, created_at_ms, item_json, item_type)`。
   - 按 `ORDER BY rollout_ordinal ASC, created_at_ms ASC` 读取即可直接获得所有会话（包括 `.jsonl.zst` 压缩会话）的结构化内容：
     - `userMessage`：`content` 数组中 `type == "text"` 的 `text`（或顶层 `text`）
     - `agentMessage`：顶层 `text`（或 `content` 数组）
     - `commandExecution`：`id`、`command`、`aggregatedOutput` / `output`、`status`
     - `mcpToolCall`：`id`、`server`、`tool`、`arguments`、`result` / `error`、`status`
     - `fileChange`：`changes` 数组中每项的 `path` 与 `kind.type`（`create`/`add` → `created`，`delete`/`remove` → `deleted`，其余 `modified`）

### macOS 修改入口与要求
- 文件：[AIMemory/Services/NativeHistoryImporter.swift](AIMemory/Services/NativeHistoryImporter.swift)（`importCodex`、`parseCodexRollout`），并核对 [AIMemory/Persistence/NativeConversationStore.swift](AIMemory/Persistence/NativeConversationStore.swift) 是否还有对 `state_5.sqlite` 的单独读取。
- 要求：
  1. `state_5.sqlite`（若缺失可回退至最新 `state_*.sqlite`）查询线程时，**不要**因 `!fileExists(rollout_path)` 提前丢弃线程；若 `rollout_path + ".zst"` 存在，将 `storagePath` 解析为实际存在的 `.jsonl.zst` 路径。
  2. 记录 `state_5.sqlite` 中 `source` 以 `{"subagent":` 开头的路径/ID，避免在 `sessions/` 目录扫描回退阶段把 subagent 重新导入。
  3. 优先从 `~/.codex/thread_history_1.sqlite`（自动兼容 `thread_history_*.sqlite`）以只读模式读取 `thread_items`；若某线程不在 `thread_history` 中且磁盘 `.jsonl` 存在，则调用升级后的 `parseCodexRollout`（支持 `item_completed`、`custom_tool_call(_output)` 与 `response_item/message` 回退）。
  4. 保留对跨平台同步过来的 Windows 扩展路径前缀（`\\?\`、`\\?\UNC\`）的清理。
  5. 在 `AIMemoryTests` 中补充与 [CodexImportTests.cs](Windows/tests/AIMemory.Core.Tests/CodexImportTests.cs) 对等的单元测试（新版 `item_completed` rollout + `.jsonl.zst` 配合 `thread_history_1.sqlite` + subagent 过滤）。

---

## 3. 交接包（Handoff）体验重构与易用性优化

### 问题背景
旧版中用户点击「创建交接包」后仅写入数据库并闪现底部提示，用户不知道交接包存在哪、怎么给目标 Agent 使用，也不理解「标记已消费」的含义，同时生成的 `done_json` / `next_json` 为空数组 `[]`。

### macOS 修改入口与要求
- 数据与导出层：[AIMemory/Persistence/NativeConversationStore.swift](AIMemory/Persistence/NativeConversationStore.swift)、[AIMemory/Stores/AppStore.swift](AIMemory/Stores/AppStore.swift)
- 界面层：[AIMemory/ViewControllers/MemoryDrawerView.swift](AIMemory/ViewControllers/MemoryDrawerView.swift) 及对话详情页创建交接包入口
- 要求：
  1. **富内容生成**：创建交接包时，从来源对话的 `messages` 表按时间/顺序倒序取最近最多 6 条非空消息，反转后作为简明摘要写入 `done_json`（区分 `用户：` / `助手：` 并截断到 ~180 字），并向 `next_json` 写入可执行的接续步骤（包含原工具 `resume_command` 与目标 Agent 提示）。
  2. **本地 `.md` 导出目录**：在 `~/Library/Application Support/AIMemory/handoffs/` 自动生成可读 Markdown 文件 `handoff-<yyyyMMdd-HHmmss>-<shortId>.md`，格式与 Windows `RecoveryService.BuildHandoffMarkdown` 保持一致（可直接粘贴给目标 Agent 的提示词，包含交接路径、项目目录、恢复命令、最近进展、建议下一步、涉及文件、相关命令）。
  3. **创建成功即弹窗（Sheet / Alert）**：无论在对话详情还是检查点页点「创建交接包」，创建完成后立即展示交接包弹窗，内容包括：
     - 一句话用法说明（直接复制提示词粘贴给目标 Agent 新对话，或通过 MCP 自动读取）；
     - 本地 `.md` 文件路径；
     - 可滚动的 Markdown 提示词预览；
     - 三个操作按钮：**「复制交接提示词」**、**「在访达中显示」**（`NSWorkspace.shared.activateFileViewerSelecting([fileURL])`）、**「完成」**。
  4. **通俗化文案与快捷按钮**：
     - 状态文案：`draft` → **「待接手」**，`consumed` → **「已接手归档」**；
     - 按钮文案：「标记已消费」→ **「标记已接手」**（附清晰 tooltip 说明）；
     - 在「检查点与交接」顶部增加一行简明使用说明横幅；
     - 交接包卡片上直接提供 **「复制提示词」** 主按钮，并确保窄宽度下按钮不会横向裁切（如使用 2×2 网格或自适应换行）。

---

## 4. 界面精简与列表显示一致性检查

请顺手核对 macOS 端是否存在以下同类体验问题，有则一并收口：
1. **单行标题换行清理**：Codex 新会话摘要常包含 `# Files mentioned by the user:\n\n## ...` 多行文本，在侧边栏、工作台最近对话/项目卡片、历史列表展示前统一将空白/换行折叠为空格并限制单行省略（`.lineLimit(1)`）。
2. **对话详情页超长标题**：限制最多 2 行省略（`.lineLimit(2)`）并提供 tooltip/hover 查看完整标题，避免长提示词把对话正文顶出首屏。
3. **工作台默认聚焦**：确认首页优先展示可点击统计卡片（本来源对话 / 全 Agent 对话 / 待审候选 / 检查点与交接）、最近任务与项目，次要或偏诊断类面板折叠展示，保持界面简洁易上手。

---

## 5. macOS 版本更新与合并发布命令

完成上述改动与测试验收后：

1. 将以下 macOS 文件中的版本从 `0.1.5` 升至 **`0.1.6`**（build `6`）：
   - `project.yml`（`MARKETING_VERSION: "0.1.6"`、`CURRENT_PROJECT_VERSION: "6"`）
   - `AIMemory.xcodeproj/project.pbxproj`（如通过 `xcodegen generate` 重建请检查 diff）
   - `script/package_macos_release.sh`（默认 `VERSION="${AIMEMORY_RELEASE_VERSION:-0.1.6}"`）
   - `README.md`（将 macOS 下载链接与说明更新至 `v0.1.6`）
   - `docs/FEATURE_MATRIX.md`（更新 macOS 公开安装包为 `v0.1.6`）
   - `docs/RELEASE_NOTES_0.1.6.md`（补充 macOS 0.1.6 验收结果与 DMG 说明）
2. 运行 macOS 测试与打包：
   ```bash
   xcodebuild test -project AIMemory.xcodeproj -scheme AIMemory -destination 'platform=macOS'
   ./script/package_macos_release.sh
   ```
3. 将 macOS 产物上传至已发布的 `v0.1.6` Release（不要覆盖已有的 Windows EXE）：
   ```bash
   gh release upload v0.1.6 \
     release/0.1.6/AI-Memory-0.1.6-macOS-universal.dmg \
     release/0.1.6/AI-Memory-0.1.6-macOS-universal.dmg.sha256 \
     --repo douxy1994/AI-Memory
   ```
