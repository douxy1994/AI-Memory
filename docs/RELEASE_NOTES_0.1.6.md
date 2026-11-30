<!--
Copyright © 2026 douxy1994
SPDX-License-Identifier: AGPL-3.0-only
-->

# AI Memory 0.1.6

本次为 Windows 优先发布版本（后续 macOS 将按 [handoff.md](../handoff.md) 对齐同步并补充 macOS DMG），重点修复新版 Codex 对话无法识别、交接包详情闪退，以及多项 WinUI 3 显示异常与易用性问题。

## 新版 Codex 对话识别修复

- **支持读取 Codex 原生 `thread_history_1.sqlite`（自动兼容 `thread_history_*.sqlite`）**：直接读取 `thread_items` 表中的 `userMessage`、`agentMessage`、`commandExecution`、`mcpToolCall` 与 `fileChange`，完整覆盖被 Zstd 压缩为 `.jsonl.zst` 的历史会话与最新桌面端会话。
- **支持新版 Codex rollout `.jsonl` 事件结构**：在保留旧版 `user_message` / `agent_message` 兼容的基础上，新增解析新版 `event_msg/item_completed`（`UserMessage` / `AgentMessage`）、`response_item/custom_tool_call(_output)`，并在缺失时回退解析 `response_item/message`（自动过滤 `developer` 与注入指令）。
- **路径规范化与 subagent 防重**：自动清理 Windows 扩展路径前缀（`\\?\` 与 `\\?\UNC\`），正确解析 `.jsonl` / `.jsonl.zst` 存储路径，且避免在目录回扫阶段重复导入 `state_5.sqlite` 已标记为 `subagent` 的线程。

## 交接包（Handoff）体验重构与闪退修复

- **修复「检查点与交接 → 查看详情」必现闪退**：移除 WinUI 3 `TextBlock.FontFamily = null` 赋值导致的 `COMException`。
- **交接包自动包含真实进展并导出本地 `.md` 文件**：创建交接包时自动摘录最近几轮对话要点、涉及文件、常用命令、项目路径与恢复命令，并保存到 `%LOCALAPPDATA%\AIMemory\handoffs\handoff-*.md`。
- **创建成功后立即弹出交接包弹窗**：内置清晰的使用说明、本地 `.md` 文件路径与完整 Markdown 提示词预览，支持一键 **「复制交接提示词」** 或 **「打开文件位置」**（在资源管理器中定位该文件）。
- **更直观的中文文案与卡片操作**：将“标记已消费”改为 **「标记已接手」**，状态 `draft` / `consumed` 显示为 **「待接手」 / 「已接手归档」**；交接包卡片改为 2×2 等宽按钮布局并新增一键 **「复制提示词」**。

## Windows 客户端 UI 修复与易用性精简

- **首页工作台精简**：顶部 4 张统计卡片改为可点击直达入口（打开历史 / 显示全部来源 / 打开待复核 / 管理交接包）；将「对话质量整理」「本地隐私与清理」「发布准备状态」「Windows 11 原生对等状态」「已安装 Agent 列表」收进底部可折叠的 **「更多工具与本机环境状态」**，默认首页更清爽。
- **左侧栏一键直达导航**：底部补充 **工作台 / 历史 / 记忆交接 / 收藏 / 回收站 / 设置** 6 个快捷按钮，无需再去顶部菜单栏寻找入口。
- **修复多项 WinUI 3 显示异常**：
  - 底部全局同步进度条与各页 `InfoBar` 改用不透明实底卡片并避开右下角悬浮返回按钮，消除透明叠字。
  - 修复主按钮配色与对比度问题，正常/悬停/按下全状态统一为品牌绿底纯白字。
  - 修复历史页筛选栏 `ComboBox` 被 `CommandBar` 截断、历史页与记忆页 `TabView` 出现多余 `+` 按钮、各页 `ListView` 卡片未铺满宽度、以及记忆页「检查点与交接」列表无法滚动的问题。
  - 修复左侧栏 `TreeView` 长标题溢出遮挡计数徽章、深色模式下工具栏 SVG 图标几乎不可见（改为自适应主题的 `FontIcon`）、标题栏色差与圆角裁切。
  - 折叠列表摘要中的换行符并限制单行省略（`MaxLines="1"`），对话详情页长标题收紧为 20px 最多 2 行并支持悬停查看全文，右侧栏底部增加留白避免被悬浮返回按钮遮挡。

## 验证与下载

- Windows 核心测试 **135 / 135** 通过（含新增 [CodexImportTests.cs](../Windows/tests/AIMemory.Core.Tests/CodexImportTests.cs)）；全部 6 项 Windows 源码校验（697 条中英本地化、124 个 XAML 事件绑定、165 个 Agent 目录、22 个 MCP 工具契约、Package Manifest、版权头）通过。
- Windows 11 实机安装验证：Codex 已识别对话由 270 条提升至 306 条（含 2026-11-27 最新对话与所有 `.jsonl.zst` 历史会话），且仓库路径无 `\\?\` 残留。
- 本版本下载：
  - `AI-Memory-0.1.6-Windows-x64-Setup.exe`（Windows 11 x64 安装程序，同时同步更新本机 `aimemory-mcp.exe`）
  - `AI-Memory-0.1.6-Windows-x64-Setup.exe.sha256`（SHA-256 校验文件）
  - macOS 0.1.6 Universal DMG 将在 macOS 侧按 [handoff.md](../handoff.md) 完成对齐验证后补充上传至本 Release。
