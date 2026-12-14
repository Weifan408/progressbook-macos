import SwiftUI
import UniformTypeIdentifiers

private struct BackupFacts: View {
    let book: Book
    var body: some View {
        let tasks = book.projects.flatMap(\.tasks)
        Grid(alignment:.leading,horizontalSpacing:22,verticalSpacing:9) {
            GridRow {
                Label(tr("\(book.projects.count) 个项目", "Projects: \(book.projects.count)"),systemImage:"folder")
                Label(tr("\(tasks.count) 项任务", "Tasks: \(tasks.count)"),systemImage:"checklist")
            }
            GridRow {
                Label(tr("\(tasks.reduce(0) { $0 + $1.history.count }) 条进展", "Updates: \(tasks.reduce(0) { $0 + $1.history.count })"),systemImage:"clock")
                Label(tr("\(book.entries.count) 条笔记", "Notes: \(book.entries.count)"),systemImage:"note.text")
            }
            GridRow {
                Label(tr("\(book.trash.count) 项回收记录", "Trash: \(book.trash.count)"),systemImage:"trash")
                Label(tr("\(book.templates.count) 个模板", "Templates: \(book.templates.count)"),systemImage:"square.stack")
            }
        }.monospacedDigit()
    }
}

struct BackupCenter: View {
    @EnvironmentObject var store: Store
    let initial: URL?
    @AppStorage("cadence") private var cadence = BackupCadence.off
    @State private var files = [BackupFile]()
    @State private var selected: URL?
    @State private var preview: BackupPreview?
    @State private var failure: String?
    @State private var confirm = false
    @State private var generation = 0

    func refresh(_ preferred:URL? = nil) {
        store.saveError = nil
        do {
            var entries = try store.backups.history()
            if let preferred, !entries.contains(where:{ $0.id == preferred }) {
                entries.insert(try BackupFile(preferred),at:0)
            }
            files = entries
            selected = preferred ?? entries.first?.id
            generation += 1
        } catch { store.saveError = error.localizedDescription }
    }

    func create() {
        do {
            var copy = store.book
            copy.timer?.pause(Date())
            refresh(try store.backups.snapshot(copy.data()))
        } catch { store.saveError = error.localizedDescription }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let source = panel.url { refresh(source) }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Label(tr("备份中心", "Backup Center"),systemImage:"externaldrive.badge.checkmark").font(.title2.bold())
                Spacer()
                Button(tr("刷新", "Refresh")) { refresh() }
                Button(tr("选择文件…", "Choose file…"),action:choose)
                Button(tr("立即备份", "Back up now"),action:create).disabled(store.locked)
            }
            HStack {
                Picker(tr("自动备份", "Auto backup"),selection:$cadence) {
                    ForEach(BackupCadence.allCases,id:\.self) { Text(localizedLabel($0.rawValue)).tag($0) }
                }.frame(width:168)
                Text(tr("每天或每周首次修改前保存，同一周期只生成一份。", "Save once before the first change each day or week."))
                    .foregroundStyle(.secondary).font(.callout)
            }
            HStack(spacing:0) {
                List(files,selection:$selected) { file in
                    VStack(alignment:.leading,spacing:5) {
                        Text(file.label).font(.headline).lineLimit(1)
                        Text(file.modified.formatted(date:.numeric,time:.shortened) + " · " +
                             ByteCountFormatter.string(fromByteCount:file.size,countStyle:.file))
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,5).help(file.id.path).tag(file.id)
                }.listStyle(.inset).frame(width:235)
                Divider()
                ScrollView {
                    VStack(alignment:.leading,spacing:13) {
                        if let selected {
                            Text(selected.lastPathComponent).font(.callout).textSelection(.enabled).lineLimit(2)
                            if let preview, preview.source == selected {
                                Label(preview.verified ? tr("SHA-256 与资料结构校验通过", "SHA-256 and structure verified") : tr("资料结构有效，未附校验值", "Valid structure, no checksum"),
                                      systemImage:preview.verified ? "checkmark.shield.fill" : "info.circle")
                                    .foregroundStyle(preview.verified ? Color.green : .secondary)
                                BackupFacts(book:preview.book)
                                if preview.book.timer != nil { Text(tr("备份含未结束的计时，恢复后将暂停。", "The active timer will be paused on restore.")).foregroundStyle(.orange) }
                                ForEach(preview.book.projects.prefix(8)) { project in
                                    HStack {
                                        ProjectMark(p:project,size:23)
                                        Text(project.title).lineLimit(1)
                                        Spacer()
                                        Text(tr("\(project.tasks.count) 项", "Tasks: \(project.tasks.count)")).foregroundStyle(.secondary)
                                    }
                                }
                                if preview.book.projects.count > 8 { Text(tr("仅列出前 8 个项目", "Showing the first 8 projects")).font(.caption) }
                            } else if let failure {
                                Label(tr("无法恢复这份备份", "Cannot restore this backup"),systemImage:"exclamationmark.triangle").foregroundStyle(.red)
                                Text(failure)
                            } else { ProgressView(tr("正在检查备份…", "Checking backup…")) }
                        } else {
                            Empty(icon:"externaldrive",title:tr("暂无备份", "No backups"),text:tr("立即创建备份，或选择已有的 JSON 文件进行检查。", "Create a backup or choose an existing JSON file to check."))
                        }
                        Divider()
                        if store.locked { Text(tr("当前资料已保护，恢复时会保留原文件（如有）。", "Current data is protected. Restore keeps the original file if present.")) }
                        else {
                            Text(tr("当前资料", "Current data")).font(.headline)
                            BackupFacts(book:store.book)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
                }
            }.frame(height:330).background(Color(nsColor:.textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(.quaternary))
            if let error = store.saveError { Text(error).foregroundStyle(.red).lineLimit(3) }
            else if store.book.timer != nil { Text(TimeIssue.active.localizedDescription).foregroundStyle(.orange) }
            else { Text(tr("恢复将替换全部资料。备份只包含附件路径，请另行保存原文件。", "Restore replaces all data. Back up attachments separately. Only paths are saved.")).foregroundStyle(.secondary) }
            HStack {
                Button(tr("在访达中显示", "Show in Finder")) {
                    if let selected { NSWorkspace.shared.activateFileViewerSelecting([selected]) }
                }.disabled(selected == nil)
                Spacer()
                Button(tr("关闭", "Close")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(tr("恢复所选备份…", "Restore selection…")) { confirm = true }
                    .disabled(preview == nil || preview?.source != selected || store.book.timer != nil)
            }
        }.padding(22).frame(width:685)
            .onAppear { refresh(initial) }
            .task(id:"\(generation)-\(selected?.path ?? "")") {
                preview = nil
                failure = nil
                guard let source = selected else { return }
                let result = await Task.detached(priority:.userInitiated) { Result { try BackupPreview(source) } }.value
                guard !Task.isCancelled, selected == source else { return }
                switch result {
                case .success(let value): preview = value
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .alert(tr("用所选备份替换全部资料？", "Replace all data with this backup?"),isPresented:$confirm) {
                Button(tr("取消", "Cancel"),role:.cancel) {}
                Button(tr("确认恢复", "Restore"),role:.destructive) {
                    if let preview, preview.source == selected { store.applyBackup(preview) }
                }
            } message: {
                Text(tr("将恢复 \(preview?.book.projects.count ?? 0) 个项目和 \(preview?.book.projects.reduce(0) { $0 + $1.tasks.count } ?? 0) 项任务。替换前会保留当前文件。撤销历史和未提交的快速记录将清空。", "Projects: \(preview?.book.projects.count ?? 0). Tasks: \(preview?.book.projects.reduce(0) { $0 + $1.tasks.count } ?? 0). The current file will be saved first. Undo history and unsaved quick notes will be cleared."))
            }
    }
}
