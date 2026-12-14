import SwiftUI

extension Store {
    var canOpenPalette: Bool { !locked && sheet == nil && prompt == nil && saveError == nil }
    var canUndoEdit: Bool { canOpenPalette && !undoBooks.isEmpty && book.timer == nil }

    func undoEdit() {
        guard canUndoEdit, var previous = undoBooks.last else { return }
        previous.keepingSyncIDs(from:book)
        guard commit(previous,mode:.undo) else { return }
        if case .project = page, current == nil { page = .overview }
        if current?.archived == true { page = .archive }
        if focused == nil { selected = nil }
        if !book.projects.contains(where:{ $0.id == noteFilter }) { noteFilter = nil }
        if !book.projects.contains(where:{ $0.id == journalFilter }) { journalFilter = nil }
        message = tr("已撤销上次资料更改", "Last change undone")
    }
    func refreshRepeats() {
        let today = Date().day
        if focusDay != today { focusDay = today }
        guard canOpenPalette else { return }
        var next = book
        let count = next.generateRepeats(through:today)
        if count > 0 && commit(next,mode:.reset) {
            message = tr("已生成 \(count) 项重复任务", "Recurring tasks created: \(count)")
        }
    }
    func recoverItem(_ item:TrashItem) {
        var next = book
        do {
            try next.recover(item.id)
            if commit(next) {
                message = tr("已恢复「", "Restored “") + item.title + tr("」", "”")
                refreshRepeats()
            }
        } catch {
            saveError = tr("恢复失败，原记录仍保留在回收站。\n", "Restore failed. The entry remains in Trash.\n") + error.localizedDescription
        }
    }
    func purgeItem(_ item:TrashItem) {
        prompt = Prompt(title:tr("彻底删除「", "Permanently delete “") + item.title + tr("」？", "”?"),
                        body:tr("将从回收站移除这条记录并清除本次撤销历史。此操作无法撤销。已有的备份文件不受影响。", "This removes the entry and clears undo history. This cannot be undone. Existing backups stay intact."),action:tr("彻底删除", "Delete forever")) {
            var next = self.book
            next.deleted?.removeAll { $0.id == item.id }
            if self.commit(next,mode:.reset) { self.message = tr("已从回收站移除", "Removed from Trash") }
        }
    }
    func run(_ target:FindTarget) {
        switch target {
        case .action(let action):
            switch action {
            case .project: newProject()
            case .task:
                if let p = current ?? book.active.first {
                    page = .project(p.id)
                    newTask(p)
                }
            case .note, .idea: sheet = .note(NotebookEntry(projectID:current?.id,idea:action == .idea))
            case .day: sheet = .schedule(focusDay)
            case .focus: page = .focus
            case .tags: tagFilter = nil; page = .tags
            case .trash: page = .trash
            case .reports: page = .reports
            case .sync: page = .sync
            case .dashboard: page = .dashboard
            }
        case .project(let p):
            selected = nil; query = ""; hidden = []
            page = p.archived ? .archive : .project(p.id)
            if p.archived { query = p.title }
        case .task(let p,let w):
            page = p.archived ? .archive : .project(p.id)
            query = p.archived ? p.title : ""
            hidden = []
            selected = w.id
        case .note(let note):
            page = .notebook; query = ""; showingIdeas = note.idea; noteFilter = note.projectID
            sheet = .note(note)
        case .log(let log): sheet = .history(log)
        }
    }
}

struct QuickFind: View {
    @EnvironmentObject var store: Store
    @FocusState private var active: Bool
    @State private var text = ""
    @State private var index = 0
    @State private var results = [FindResult]()
    @State private var finished: String?
    func choose(_ hit:FindResult) {
        store.afterPalette = { [weak store] in store?.run(hit.target) }
        store.sheet = nil
    }
    var body: some View {
        let pending = !text.clean.isEmpty && finished != text
        let hits = text.clean.isEmpty ? store.book.find("") : pending ? [] : results
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("搜索项目、任务、标签、笔记或工作进展", "Search projects, tasks, tags, notes or updates"),text:$text)
                    .font(.title3).textFieldStyle(.plain).focused($active)
                    .onSubmit { if hits.indices.contains(index) { choose(hits[index]) } }
                Button(tr("取消", "Cancel")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            Divider()
            if pending {
                ProgressView(tr("正在搜索…", "Searching…")).frame(maxWidth:.infinity,minHeight:340)
            } else if hits.isEmpty {
                Empty(icon:"magnifyingglass",title:tr("没有匹配结果", "No results"),text:tr("试试其他关键词，或用 # 搜索标签。", "Try different terms or use # to search tags.")).frame(height:340)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:3) {
                            ForEach(hits.indices,id:\.self) { offset in
                                let hit = hits[offset]
                                Button { choose(hit) } label: {
                                    HStack(spacing:12) {
                                        Image(systemName:hit.icon).frame(width:22).foregroundStyle(Color.accentColor)
                                        VStack(alignment:.leading,spacing:3) {
                                            Text(hit.title).font(.headline).lineLimit(1)
                                            if !hit.summary.isEmpty { Text(hit.summary).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                                        }
                                        Spacer()
                                        Text(hit.kind).font(.caption).foregroundStyle(.secondary)
                                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                        .background(Color.accentColor.opacity(offset == index ? 0.12 : 0),in:RoundedRectangle(cornerRadius:8))
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).id(offset)
                            }
                        }
                    }.frame(height:340)
                    .onChange(of:index) { proxy.scrollTo($0) }
                    .onChange(of:text) { _ in proxy.scrollTo(0,anchor:.top) }
                }
            }
            Divider()
            HStack {
                Text(text.clean.isEmpty ? tr("快捷操作", "Quick actions") : tr("\(hits.count) 个结果", "Results: \(hits.count)"))
                Spacer()
                Text(tr("↑ ↓ 选择     ↩ 打开     Esc 取消", "↑ ↓ Select     ↩ Open     Esc Cancel"))
            }.font(.callout).foregroundStyle(.secondary)
        }.padding(18).frame(width:570)
        .onAppear { active = true }
        .onChange(of:text) { _ in index = 0 }
        .task(id:text) {
            let query = text
            guard !query.clean.isEmpty else { results = []; finished = nil; return }
            do { try await Task.sleep(nanoseconds:120_000_000) } catch { return }
            let snapshot = store.book
            let job = Task.detached(priority:.userInitiated) { snapshot.find(query) }
            let matches = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            guard !Task.isCancelled, text == query else { return }
            results = matches
            finished = query
        }
        .background {
            Button("") { index = min(max(0,hits.count-1),index+1) }.keyboardShortcut(.downArrow,modifiers:[]).hidden()
            Button("") { index = max(0,index-1) }.keyboardShortcut(.upArrow,modifiers:[]).hidden()
        }
    }
}

struct HistoryHit: View {
    @EnvironmentObject var store: Store
    let log: LogItem
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(log.task.title).font(.title2.bold())
            Text(log.project.title + " · " + log.entry.time.shortDay).foregroundStyle(.secondary)
            ScrollView {
                UpdateView(entry:log.entry,color:log.project.tint.color)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.frame(height:210)
            HStack {
                Spacer()
                Button(tr("关闭", "Close")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(tr("打开任务", "Open task")) {
                    store.sheet = nil
                    store.run(.task(log.project,log.task))
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:480)
    }
}
