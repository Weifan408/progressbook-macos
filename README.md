# ProgressBook · 进度簿

[English](#english) · [简体中文](#简体中文) · [User guide](Scripts/Guide.en.html) · [使用手册](Scripts/Guide.html)

## English

![Projects overview with sample data for Star Harbor and TD](docs/images/ProgressBook-Projects-en.png)

ProgressBook is an offline macOS app for developers who want to plan a release, focus on one task and keep a searchable record of what changed. Built with SwiftUI and AppKit. No account or third-party dependencies required.

- **Plan a project.** Start with a game, software or general template. Break work into stages, weighted subtasks and milestones. Switch between a list, board and Gantt chart.
- **Plan today.** Schedule tasks independently of deadlines. Review workload, dependencies and blockers on the dashboard.
- **Track work.** Run a stopwatch or Pomodoro, log progress and capture ideas. Export reports to Markdown, PDF or CSV.
- **Connect Codex optionally.** Link a trusted local folder in Manage → Auto sync. Review the rules before writing them. Only explicit CLI events update tasks. See the [setup and troubleshooting guide](Scripts/Guide.en.html#sync).

### Build and try it

Target macOS 13 or later. Use Xcode Command Line Tools with Swift 5.10 and macOS 14.4 SDK or a compatible toolchain. From the repository root, quit any older instance and run

```sh
./test.sh
./build.sh
open "dist/进度簿.app"
```

The build targets your Mac’s architecture and uses an ad hoc signature without Apple notarization. Run `./test.sh --performance` for the benchmark or `zsh Scripts/package.sh` after building for ZIP and DMG packages.

Choose **Try sample** on first launch, or create a project and press **⌘N** to add a task. Right-click the task to schedule it for today. Open it to log progress, then check Journal.

The app follows your language preferences. To override them, choose **System Settings → General → Language & Region → Applications**, select ProgressBook and relaunch. Your own data and existing sample content keep their original language.

### Local data and privacy

The library lives in `~/Library/Application Support/ProgressBook/`. Export a backup before upgrading. Restoring replaces the entire library. JSON backups include notes, trash and attachment paths. Back up the actual files separately.

Keep backups, reports and `.progressbook/` private. They may contain plaintext project details. Review local paths in generated `AGENTS.md` rules before committing. Processes with write access to a linked folder can submit progress events.

## 简体中文

![项目总览，展示星港物语与 TD 的示例数据](docs/images/ProgressBook-Projects.png)

进度簿是一款面向个人开发者的 macOS 离线项目管理工具。从规划版本、专注执行到复盘交付，都能在本机完成。使用 SwiftUI 和 AppKit 开发，无需账号或第三方依赖。

- **规划项目**　从游戏、软件或通用模板开始，拆分阶段、带权重的子任务与里程碑，在列表、看板和甘特图之间切换。
- **安排今天**　独立设置计划日和截止日，在工作台查看工作量、前置任务和阻碍。
- **记录工作**　使用正计时或番茄钟，记录进展、收集灵感，将报告导出为 Markdown、PDF 或 CSV。
- **按需接入 Codex**　在「项目管理 → 自动同步」中关联可信目录，预览后再写入规则。只有通过命令行明确提交的事件才会更新任务。详见[配置与排错](Scripts/Guide.html#sync)。

### 构建与试用

运行需要 macOS 13 或以上版本。开发环境需包含 Swift 5.10 和 macOS 14.4 SDK 的 Xcode 命令行工具或兼容版本。退出旧版，在仓库根目录运行

```sh
./test.sh
./build.sh
open "dist/进度簿.app"
```

脚本按当前 Mac 的处理器架构构建，使用本机临时签名，未经 Apple 公证。运行 `./test.sh --performance` 可测试性能，构建后运行 `zsh Scripts/package.sh` 可生成 ZIP 和 DMG。

首次打开可选「体验示例」，也可以新建项目后按 **⌘N** 添加任务。右键将任务加入今日计划，点击任务记录进展，再到工作日志查看。

界面跟随系统语言。也可在「系统设置 → 通用 → 语言与地区 → 应用程序」中为进度簿指定简体中文或英语，重启应用后生效。用户内容与已创建的示例保留原文。

### 本地资料与隐私

资料库保存在 `~/Library/Application Support/ProgressBook/`。升级前请先导出备份。恢复会整体替换资料库。JSON 备份包含笔记、回收站和附件路径，附件原文件需另行保存。

备份、报告和 `.progressbook/` 可能包含明文项目资料，请妥善保管。提交自动生成的 `AGENTS.md` 前请检查本机路径。对关联目录有写入权限的程序可以提交进度事件。

[版本记录、升级说明与功能详解](CHANGELOG.zh-CN.md)
