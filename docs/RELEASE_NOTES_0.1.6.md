<!--
Copyright © 2026 douxy1994
SPDX-License-Identifier: AGPL-3.0-only
-->

# AI Memory 0.1.6

本次为 macOS 与 Windows 双端对齐迭代版本，重点解决新版 Codex 桌面端对话与 `.jsonl.zst` 压缩历史无法识别的问题，全面升级跨 Agent 交接包（自动摘录真实进展、本地 `.md` 落盘与弹窗一键复制），并同步精简首页工作台、左侧栏快捷导航与长标题排版体验，同时修复多项 WinUI 3 显示异常与交接详情闪退问题。

## 新版 Codex 对话识别修复（macOS & Windows）

- **支持读取 Codex 原生 `thread_history_1.sqlite`（自动兼容 `thread_history_*.sqlite`）**：单连接只读扫描 `thread_items` 表中的 `userMessage`、`agentMessage`、`commandExecution`、`mcpToolCall` 与 `fileChange`，完整覆盖被 Zstd 压缩为 `.jsonl.zst` 的历史会话与最新桌面端会话，并安全兼容只读环境与 `null` 工具返回字段。
- **支持新版 Codex rollout `.jsonl` 事件结构**：在保留旧版 `user_message` / `agent_message` 兼容的基础上，新增解析新版 `event_msg/item_completed`（`UserMessage` / `AgentMessage`）、`response_item/custom_tool_call(_output)`，并在缺失时回退解析 `response_item/message`（自动过滤 `developer` 与注入指令）。
- **路径规范化与 subagent 防重**：自动清理 Windows 扩展路径前缀（`\\?\` 与 `\\?\UNC\`），正确解析 `.jsonl` / `.jsonl.zst` 存储路径，且避免在目录回扫阶段重复导入 `state_5.sqlite` 已标记为 `subagent` 的线程。

## 交接包（Handoff）体验重构与落盘（macOS & Windows）

- **交接包自动包含真实进展并导出本地 `.md` 文件**：从检查点升级或从对话/面板直接创建交接包时，自动摘录最近多轮对话要点（`用户：` / `助手：`）、涉及文件、常用命令、项目路径与恢复命令，并导出到本机目录：
  - macOS：`~/Library/Application Support/AIMemory/handoffs/handoff-*.md`
  - Windows：`%LOCALAPPDATA%\AIMemory\handoffs\handoff-*.md`
- **创建成功后立即弹出交接包详情弹窗**：内置清晰的三步使用说明、本地 `.md` 文件路径与完整 Markdown 提示词预览，支持一键 **「复制交接提示词」** 或在访达 / 资源管理器中定位文件（macOS **「在访达中显示」** / Windows **「打开文件位置」**），并可跳转来源对话或直接标记已接手。
- **对话详情页直接生成交接包**：对话详情页顶栏与右侧上下文栏新增 **「Agent 交接 / 交接包」** 入口，可直接将当前会话上下文打包交给下一位 Agent。
- **更直观的中文文案与卡片操作**：将“标记已消费”统一改为 **「标记已接手」**，状态 `draft` / `consumed` 显示为 **「待接手」 / 「已接手归档」**；交接包卡片采用 2×2 等宽按钮布局（`复制提示词` / `查看详情` / `来源对话` / `标记已接手`），并在检查点与交接页顶部提供醒目使用说明。
- **修复 Windows「检查点与交接 → 查看详情」必现闪退**：移除 WinUI 3 `TextBlock.FontFamily = null` 赋值导致的 `COMException`。

## macOS 与 Windows 客户端交互精简与显示修复

- **首页工作台精简（双端一致）**：顶部 4 张统计卡片全部改为可点击直达入口（本来源对话 → 打开历史、全 agent 对话 → 显示全部来源、待审候选 → 打开待复核、检查点与交接 → 管理交接包）；将「对话质量整理」「本地隐私与清理」「发布准备状态」及本机诊断类面板收进底部可折叠的 **「更多工具与本机环境状态」**，默认首页聚焦常用工作流。
- **左侧栏一键直达导航与单行折叠（双端一致）**：底部提供 **工作台 / 历史 / 记忆交接 / 收藏 / 回收站 / 设置** 6 个快捷入口；列表与卡片摘要自动折叠多行空白/换行并限制单行省略（悬停可查看完整原始标题）。
- **对话详情页排版优化（双端一致）**：长标题限制最多 2 行省略并提供悬停全文提示，移除重复摘要块，右侧栏底部预留安全留白以避免被右下角悬浮返回按钮遮挡。
- **Windows WinUI 3 专项显示修复**：
  - 底部全局同步进度条与各页 `InfoBar` 改用不透明实底卡片并避开右下角悬浮返回按钮，消除透明叠字。
  - 修复主按钮配色与对比度问题，正常/悬停/按下全状态统一为品牌绿底纯白字。
  - 修复历史页筛选栏 `ComboBox` 被 `CommandBar` 截断、历史页与记忆页 `TabView` 出现多余 `+` 按钮、各页 `ListView` 卡片未铺满宽度、以及记忆页「检查点与交接」列表无法滚动的问题。
  - 修复左侧栏 `TreeView` 长标题溢出遮挡计数徽章、深色模式下工具栏 SVG 图标几乎不可见（改为自适应主题的 `FontIcon`）、标题栏色差与圆角裁切。

## 验证与数据保护

- **macOS 验证**：macOS 单元测试套件 **78 / 78** 通过（新增覆盖新版 Codex `item_completed` / `custom_tool_call` / `response_item` 回退、`thread_history_1.sqlite` + `.jsonl.zst` 读取、扩展路径规范化、subagent 防重及交接包富摘要 `.md` 导出）；macOS 实机同步验证通过，本机已识别 Codex 对话由 **277 条提升至 323 条**，捆绑的 `aimemory-mcp`（`0.1.6`）协议与工具核验通过。
- **Windows 验证**：Windows 核心测试 **135 / 135** 通过（含 [CodexImportTests.cs](../Windows/tests/AIMemory.Core.Tests/CodexImportTests.cs)）；Windows 11 实机验证已识别 Codex 对话由 **270 条提升至 306 条**。
- **跨端契约校验**：全部跨端源码校验（165 个 Agent 目录、22 个 MCP 工具契约、697 条中英本地化、功能对等矩阵与 AGPL-3.0 版权头）通过。
- **数据安全**：对所有原始 Agent 历史目录保持严格只读，升级与同步不会删除或覆盖用户既有的数据库、收藏、回收站、设置或凭据。

## 下载与安装

- **macOS（Universal：Apple silicon + Intel，macOS 14+）**
  - `AI-Memory-0.1.6-macOS-universal.dmg`（内含 `AIMemory.app` 与原生 `aimemory-mcp`）
  - `AI-Memory-0.1.6-macOS-universal.dmg.sha256`（SHA-256 校验文件）
  - 说明：macOS 安装包使用项目固定的本地代码签名身份签名，尚未使用 Apple Developer ID 公证；首次打开若提示无法验证开发者，请在「系统设置 → 隐私与安全性」中确认打开。
- **Windows（Windows 11 x64）**
  - `AI-Memory-0.1.6-Windows-x64-Setup.exe`（Windows 11 x64 安装程序，同步更新本机 `aimemory-mcp.exe`）
  - `AI-Memory-0.1.6-Windows-x64-Setup.exe.sha256`（SHA-256 校验文件）
  - 说明：Windows 安装程序未进行商业代码签名，升级前建议保留数据库备份。
