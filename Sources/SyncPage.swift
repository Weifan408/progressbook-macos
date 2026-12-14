import SwiftUI

struct SyncRulesSheet:View {
    @EnvironmentObject var store:Store
    let link:SyncLink
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Label(tr("配置 Codex 工作规则", "Configure Codex rules"),systemImage:"doc.text").font(.title2.bold())
            Text(link.folder.root.appendingPathComponent("AGENTS.md").path)
                .foregroundStyle(.secondary).textSelection(.enabled)
            Text(tr("写入会创建文件或追加下方规则。已有进度簿标记时只更新标记区域。该文件可能随项目提交，规则中包含本机应用路径。", "Creates or appends rules. Only the marked block is updated if present. The file may be committed and includes your local app path."))
                .fixedSize(horizontal:false,vertical:true)
            ScrollView {
                Text(store.syncRules.text).font(.system(.callout,design:.monospaced))
                    .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }.frame(height:255).background(.quaternary,in:RoundedRectangle(cornerRadius:10))
            if let error = store.saveError { Text(error).foregroundStyle(.red) }
            HStack {
                Button(tr("复制规则", "Copy rules")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.syncRules.text,forType:.string)
                    store.sheet = nil
                    store.message = tr("已复制规则", "Rules copied")
                }
                Spacer()
                Button(tr("取消", "Cancel")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(tr("写入 AGENTS.md", "Write AGENTS.md")) {
                    do {
                        let folder = link.folder
                        guard try folder.load().project == link.id else { throw SyncError(tr("关联已变化，请重新选择目录。", "Link changed. Select the folder again.")) }
                        try store.syncRules.install(at:folder.root)
                        store.sheet = nil
                        store.message = tr("已写入规则，请在关联目录中开启新的 Codex 会话", "Rules saved. Start a new Codex session there.")
                    } catch { store.saveError = error.localizedDescription }
                }.buttonStyle(.borderedProminent)
            }
        }.padding(23).frame(width:570)
    }
}

struct SyncPage: View {
    @EnvironmentObject var store:Store
    @ObservedObject var monitor:SyncMonitor
    var selection:Project? {
        store.book.active.first { $0.id == store.syncSelection } ?? store.book.active.first
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Text(tr("自动同步", "Auto sync")).font(.largeTitle.bold())
                    Spacer()
                    if let p = selection {
                        Picker(tr("同步项目", "Sync project"),selection:Binding(get:{ p.id },set:{ store.syncSelection = $0 })) {
                            ForEach(store.book.active) { project in Text(project.title).tag(project.id) }
                        }.labelsHidden().frame(maxWidth:220)
                    }
                }
                if let project = selection {
                    let link = monitor.link(project.id)
                    DeskPanel {
                        HStack {
                            ProjectMark(p:project,size:40)
                            VStack(alignment:.leading,spacing:4) {
                                Text(project.title).font(.title3.bold()).lineLimit(1)
                                if let link {
                                    Label(link.paused ? tr("同步已暂停", "Sync paused") : tr("自动接收已开启", "Receiving updates"),systemImage:link.paused ? "pause.circle" : "checkmark.circle.fill")
                                        .foregroundStyle(link.paused ? Color.orange : .green)
                                } else { Text(tr("尚未关联本地目录", "No linked folder")).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if let link {
                                Button(link.paused ? tr("继续同步", "Resume sync") : tr("暂停", "Pause")) {
                                    monitor.toggle(link.id)
                                    monitor.scan(store)
                                }
                                Button(tr("立即同步", "Sync now")) { monitor.scan(store,manual:true) }
                                    .disabled(monitor.busy || link.paused).buttonStyle(.borderedProminent)
                            } else {
                                Button(tr("关联项目目录…", "Link project folder…")) { store.selectSyncFolder(project) }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                        if let link {
                            connection(link)
                        } else {
                            Divider()
                            Label(tr("选择可信的开发项目根目录", "Choose a trusted project root"),systemImage:"1.circle").font(.headline)
                            Text(tr("进度簿会把底层任务名称、阶段、编号和进度写入 .progressbook/config.json。目录内的事件可以更新此项目，请勿关联不可信的目录。", "ProgressBook writes leaf task names, stages, IDs and progress to .progressbook/config.json. Events here can change progress. Choose only trusted folders."))
                            Label(tr("查看规则并写入 AGENTS.md", "Review rules and write AGENTS.md"),systemImage:"2.circle").font(.headline)
                            Text(tr("在关联目录开启新的 Codex 会话。完成工作后，Codex 可用本地工具提交工作记录，完成任务时需附验收依据。", "Start a new Codex session there. Codex can log work with the local CLI. Completion requires evidence."))
                            Label(tr("在这里检查同步结果", "Check results here"),systemImage:"3.circle").font(.headline)
                            Text(tr("运行中约每 5 秒检查一次，退出时记录留在目录中，下次启动补录。编辑表单打开时会暂缓处理。", "Checks every 5 seconds while running. Pending events resume at launch. Editing delays processing."))
                        }
                    }
                    if let link, let issues = monitor.problems[link.id], !issues.isEmpty {
                        DeskPanel {
                            Label(tr("待处理 · \(issues.count)", "Pending · \(issues.count)"),systemImage:"exclamationmark.triangle").foregroundStyle(.orange).font(.headline)
                            Text(tr("原文件已保留。解决原因后会自动重试。无需同步的文件可从 events 移出。", "Original kept. Will retry automatically. Move unwanted files out of events.")).foregroundStyle(.secondary)
                            ForEach(issues.prefix(20)) { issue in
                                HStack {
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(issue.reason)
                                        Text(issue.id.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(tr("定位", "Locate")) { NSWorkspace.shared.activateFileViewerSelecting([issue.id]) }
                                }
                            }
                        }
                    }
                    SyncHistory(project:project)
                } else {
                    DeskPanel {
                        Empty(icon:"folder.badge.plus",title:tr("先创建或取消归档一个项目", "Create or unarchive a project"),text:tr("关联项目后，即可接收 Codex 提交的进展。", "Link a project to receive updates from Codex."))
                        Button(tr("新建项目", "New project")) { store.newProject() }.frame(maxWidth:.infinity)
                    }
                }
                ForEach(monitor.links.filter { link in !store.book.active.contains { $0.id == link.id } }) { link in
                    HStack {
                        Text(tr("项目不在使用中，已停止接收 · ", "Project inactive. Sync stopped · ") + link.path).lineLimit(2)
                        Spacer()
                        Button(tr("解除关联", "Unlink")) { disconnect(link) }
                    }.foregroundStyle(.secondary)
                }
            }.frame(maxWidth:890).padding(24).frame(maxWidth:.infinity)
        }.background(Color(nsColor:.windowBackgroundColor))
    }

    @ViewBuilder func connection(_ link:SyncLink) -> some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([link.folder.base]) } label: {
            Label(link.path,systemImage:"folder").lineLimit(2)
        }.buttonStyle(.link).help(tr("在访达中显示 .progressbook", "Show .progressbook in Finder"))
        if let date = monitor.checked[link.id] {
            Text(tr("上次检查 ", "Last check ") + date.formatted(date:.numeric,time:.standard) + tr(" · 运行时约每 5 秒检查一次", " · Checks about every 5 seconds"))
                .font(.callout).foregroundStyle(.secondary)
        }
        Divider()
        HStack {
            Button(tr("配置 Codex 规则…", "Configure Codex rules…")) { store.sheet = .syncRules(link) }
            Button(tr("复制任务列表命令", "Copy list command")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(store.syncRules.quoted + " list",forType:.string)
                store.message = tr("已复制命令，请在项目根目录执行", "Copied. Run in the project root.")
            }
            Spacer()
            Button(tr("解除关联", "Unlink")) { disconnect(link) }.buttonStyle(.link)
        }
        Text(tr("关联后请配置规则。按任务编号或唯一名称匹配，百分比由提交内容决定，父任务按权重汇总。", "Configure rules after linking. Match by ID or unique name. Events set progress. Parents use weighted totals."))
            .font(.callout).foregroundStyle(.secondary)
    }
    func disconnect(_ link:SyncLink) {
        store.prompt = Prompt(title:tr("停止接收此目录的记录？", "Stop receiving updates here?"),body:tr("解除本机关联，保留项目、历史记录和目录中的文件。若已写入规则，请从 AGENTS.md 移除进度簿标记段。", "Removes the local link. Project, history and files remain. Remove the ProgressBook block from AGENTS.md manually."),action:tr("解除关联", "Unlink")) {
            monitor.detach(link.id)
        }
    }
}

struct SyncHistory:View {
    @EnvironmentObject var store:Store
    let project:Project
    @State private var limit = 25
    var body: some View {
        let records = store.book.receipts.reversed().filter { $0.project == project.id }
        let tasks = Dictionary(uniqueKeysWithValues:project.tasks.map { ($0.id,$0) })
        DeskPanel {
            HStack {
                Text(tr("同步历史", "Sync history")).font(.title3.bold())
                Spacer()
                Text(tr("\(records.count) 条", "\(records.count)")).foregroundStyle(.secondary)
            }
            if records.isEmpty {
                Text(tr("还没有同步记录。成功导入后，可在这里查看进度变化和撤销最近的更新。", "No synced entries. Imported changes appear here and the latest can be undone.")).foregroundStyle(.secondary)
            }
            ForEach(records.prefix(limit)) { record in
                let task = tasks[record.task]
                let entry = task?.history.last(where:{ $0.id == record.update })
                Divider()
                HStack {
                    Button(task?.title ?? tr("任务已移除", "Task removed")) {
                        store.page = .project(project.id)
                        store.selected = record.task
                    }.buttonStyle(.link).disabled(task == nil)
                    Spacer()
                    Text("\(record.from)% → \(record.to)%").monospacedDigit()
                    if record.undone {
                        Text(tr("已撤销", "Undone")).foregroundStyle(.secondary)
                    } else {
                        Button(tr("撤销", "Undo")) { store.reverse(record) }.disabled(!store.book.canReverse(record))
                            .help(tr("仅可撤销该任务最后一条记录，计时结束后可操作", "Only the last update can be undone once timing ends"))
                    }
                }
                if let entry { Text(entry.note).textSelection(.enabled) }
                Text(record.time.formatted(date:.numeric,time:.standard) + " · " + record.id.uuidString)
                    .foregroundStyle(.secondary).font(.caption).textSelection(.enabled)
            }
            if records.count > limit { Button(tr("查看更多", "More")) { limit += 25 } }
        }
    }
}

struct SyncSidebar:View {
    @ObservedObject var monitor:SyncMonitor
    var body:some View {
        HStack {
            Label(tr("自动同步", "Auto sync"),systemImage:"arrow.triangle.2.circlepath")
            if monitor.problems.values.contains(where:{ !$0.isEmpty }) {
                Spacer()
                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .accessibilityLabel(tr("有待处理的同步记录", "Pending sync events"))
            }
        }.contentShape(Rectangle())
    }
}
