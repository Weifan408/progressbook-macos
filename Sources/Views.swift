import SwiftUI

struct Inspector: View {
    @EnvironmentObject var store: Store
    let p: Project
    let task: Work
    var plan: Plan { p.plan }
    var summary: Bool { plan.summary(task) }
    var percent: Int { plan.percent(task) }
    var state: String {
        if percent == 100 { return tr("已完成", "Completed") }
        if !plan.waiting(task).isEmpty { return tr("等待前置任务", "Waiting on prerequisites") }
        return summary ? tr("子任务汇总", "Subtask total") : task.status
    }
    var body: some View {
        VStack(alignment: .leading,spacing: 0) {
            HStack {
                Text(task.milestone ? tr("里程碑详情", "Milestone details") : tr("任务详情", "Task details")).font(.headline)
                Spacer()
                if !p.archived {
                    Button { store.sheet = .task(p,task) } label: { Image(systemName: "pencil") }
                        .buttonStyle(.plain).help(tr("编辑任务", "Edit task"))
                    Menu {
                        Button(tr("删除任务…", "Delete task…"),role: .destructive) { store.remove(p,task: task) }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                Button { store.selected = nil } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.title3)
                }.buttonStyle(.plain).help(tr("关闭详情", "Close details")).keyboardShortcut("i",modifiers:[.command,.option])
            }.padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading,spacing: 15) {
                    Text(p.title + "  /  " + p.stage(task.stageID)).foregroundStyle(.secondary).font(.callout)
                    Text(task.title).font(.system(size: 20,weight: .bold)).textSelection(.enabled)
                    if !task.tags.isEmpty {
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack {
                                ForEach(task.tags,id:\.self) { tag in
                                    Button("#"+tag) {
                                        store.tagFilter = tag
                                        store.page = .tags
                                    }.buttonStyle(.link).disabled(p.archived)
                                }
                            }
                        }
                    }
                    if let rule = task.recurrence {
                        Label(rule.label + tr(" · 下次 ", " · Next ") + rule.next.shortDay,systemImage:"repeat").foregroundStyle(.secondary)
                    }
                    if !task.detail.isEmpty {
                        DisclosureGroup(tr("任务说明", "Description")) {
                            Text(task.detail).lineSpacing(4).foregroundStyle(.secondary).textSelection(.enabled)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                    HStack {
                        Text(state).foregroundStyle(plan.blocked(task) ? Color.orange : p.tint.color)
                        Spacer()
                        Text("\(percent)%").font(.headline.monospacedDigit())
                    }
                    Meter(percent: percent,color: p.tint.color)
                    HStack {
                        Label(localizedLabel(task.priority.rawValue),systemImage: "flag")
                        Spacer()
                        Text(tr("\(plan.weight(task)) 点", "\(plan.weight(task)) pts")).help(tr("工作量", "Effort"))
                    }.foregroundStyle(.secondary)
                    Divider()
                    Label(tr("时间安排", "Schedule"),systemImage:"calendar").font(.headline)
                    if task.start != nil || task.due != nil {
                        Label((task.start.map { $0.shortDay + " – " } ?? "") + (task.due?.shortDay ?? tr("未定", "TBD")),systemImage: "calendar")
                            .foregroundStyle(percent < 100 && (task.due ?? .distantFuture) < Date().day ? Color.red : Color.secondary)
                    }
                    if !summary {
                        if let v = p.versions.first(where: { $0.id == task.releaseID }) {
                            Label(v.name,systemImage:"tag").foregroundStyle(p.tint.color)
                        }
                        if !p.archived {
                            Button {
                                store.schedule(task,in:p,day:store.focusDay)
                            } label: {
                                Label(task.planned(store.focusDay) ? tr("移出今日计划", "Remove from today") : tr("加入今日计划", "Add to today"),systemImage:"sun.max")
                            }.buttonStyle(.link)
                        }
                    }
                    if !summary || task.spent > 0 {
                        VStack(alignment:.leading,spacing:8) {
                            Label(task.comparison,systemImage:"clock")
                                .font(.callout).foregroundStyle(task.spent > (task.estimateMinutes ?? 999999) * 60 ? Color.orange : .secondary)
                            if !p.archived && !summary {
                                HStack {
                                    if let active = store.book.timer {
                                        Button(active.taskID == task.id ? tr("查看计时", "View timer") : tr("查看当前专注", "View current session")) { store.page = .focus }
                                    } else {
                                        if !task.done {
                                            Button(tr("开始专注", "Start focus")) { store.chooseFocus(task.id); store.beginFocus(task.id,minutes:nil) }
                                            Button(tr("番茄钟", "Pomodoro")) { store.chooseFocus(task.id, tomato:true) }
                                        }
                                        Button(tr("补录工时", "Add time")) { store.sheet = .manual(task.id) }
                                    }
                                }.controlSize(.small)
                            }
                        }
                    }
                    Divider()
                    TaskLinks(p:p,plan:plan,task:task)
                    if !p.archived || !(task.files ?? []).isEmpty {
                        TaskFiles(project:p,task:task)
                    }
                    Divider()
                    if !summary && task.blocked { note(tr("当前阻碍", "Blocker"),task.history.last?.block ?? "",.orange) }
                    if !summary && !task.next.isEmpty { note(tr("下一步", "Next step"),task.next,p.tint.color) }
                    if !p.archived && !summary {
                        QuickLog(project:p,task:task)
                        Button { store.sheet = .update(p,task) } label: {
                            Label(tr("记录进展", "Log progress"),systemImage: "square.and.pencil").frame(maxWidth: .infinity)
                        }.controlSize(.large).buttonStyle(.borderedProminent).tint(p.tint.color)
                    }
                    Divider()
                    Text(tr("进度历史", "History")).font(.headline)
                    if task.history.isEmpty { Text(summary ? tr("在子任务中记录进展，可在工作日志查看。", "Log progress on subtasks and review it in the journal.") : tr("记录进展后，会在这里生成时间线。", "Log progress to start the timeline.")).foregroundStyle(.secondary) }
                    ForEach(task.history.reversed()) { update in
                        UpdateView(entry: update, color: p.tint.color)
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.background(Color(nsColor: .windowBackgroundColor))
    }
    func note(_ title: String,_ text: String,_ color: Color) -> some View {
        VStack(alignment: .leading,spacing: 5) {
            Text(title).font(.callout.bold()).foregroundStyle(color)
            Text(text).lineSpacing(3).textSelection(.enabled)
        }.padding(11).frame(maxWidth: .infinity,alignment: .leading)
            .background(color.opacity(0.08),in: RoundedRectangle(cornerRadius: 9))
    }
}
struct UpdateView: View {
    let entry: Update
    let color: Color
    var journal = false
    var body: some View {
        HStack(alignment: .top,spacing: 10) {
            Circle().fill(color).frame(width: 7,height: 7).padding(.top,4)
            VStack(alignment: .leading,spacing: 6) {
                HStack {
                    Text((journal ? "" : entry.time.shortDay + "  ") + entry.time.clock)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(entry.from)% → \(entry.to)%").foregroundStyle(color)
                }.font(.caption.monospacedDigit())
                FileLinks(files:entry.files ?? [])
                if !entry.note.isEmpty { Text(entry.note).lineSpacing(3).textSelection(.enabled) }
                if !entry.block.isEmpty { Text(tr("受阻 · ", "Blocked · ") + entry.block).foregroundStyle(.orange).textSelection(.enabled) }
                if !entry.next.isEmpty { Text(tr("下一步 · ", "Next · ") + entry.next).foregroundStyle(.secondary).textSelection(.enabled) }
            }
        }.frame(maxWidth: .infinity,alignment: .leading)
    }
}
struct NextView: View {
    @EnvironmentObject var store: Store
    var tasks: [DeskTask] {
        DeskTask.ranked(Activity(store.book).items,day:store.focusDay).filter { $0.item.matches(store.query) }
    }
    var body: some View {
        let items = tasks
        ScrollView {
            VStack(alignment: .leading,spacing: 13) {
                Text(tr("下一步", "Next step")).font(.largeTitle.bold())
                Text(tr("优先处理逾期、今天到期和已安排的任务，再考虑优先级、截止日期、依赖、进度和剩余用时。", "Overdue, due today and scheduled tasks come first, then priority, deadline, dependencies, progress and remaining time."))
                    .foregroundStyle(.secondary).lineSpacing(3)
                if items.isEmpty { Empty(icon: "checkmark.circle",title: tr("没有待处理的任务", "No tasks pending"),text: "") }
                ForEach(0..<3) { index in
                    let group = items.filter { $0.group == index }
                    if !group.isEmpty {
                        Text([tr("可推进", "Ready"),tr("尚未开始", "Not started"),tr("受阻或等待前置任务", "Blocked or waiting")][index]).font(.headline).padding(.top,12)
                        Divider()
                        ForEach(group) { candidate in
                            let item = candidate.item
                            TaskRow(p:item.p,plan:item.plan,task:item.task,crossProject:true)
                        }
                    }
                }
            }.frame(maxWidth: 820,alignment: .leading).padding(30).frame(maxWidth: .infinity)
        }
    }
}
struct Journal: View {
    @EnvironmentObject var store: Store
    struct Event: Identifiable {
        let id: UUID
        let date: Date
        let name: String
        let note: NotebookEntry?
    }
    var timeline: [Date:[Event]] {
        guard let id = store.journalFilter, let p = store.book.projects.first(where:{ $0.id == id }) else { return [:] }
        var events = [Event]()
        for v in p.versions {
            if let day = v.shipped { events.append(Event(id:v.id,date:day,name:v.name,note:nil)) }
        }
        for n in store.book.entries where n.projectID == id && !n.idea {
            events.append(Event(id:n.id,date:n.edited,name:n.title,note:n))
        }
        let rows = events.filter { store.query.clean.isEmpty || $0.name.localizedCaseInsensitiveContains(store.query.clean)
            || ($0.note?.body ?? "").localizedCaseInsensitiveContains(store.query.clean) }
        return Dictionary(grouping:rows.sorted { $0.date > $1.date },by:{ $0.date.day })
    }
    var groups: [Date:[LogItem]] {
        let query = store.query.clean
        var entries = [LogItem]()
        for p in store.book.projects where store.journalFilter == nil || store.journalFilter == p.id {
            for w in p.tasks {
                for e in w.history {
                    if query.isEmpty || [p.title,w.title,e.note,e.block,e.next].contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                        entries.append(LogItem(project:p,task:w,entry:e))
                    }
                }
            }
        }
        return Dictionary(grouping: entries.sorted { $0.entry.time > $1.entry.time },by: { $0.entry.time.day })
    }
    var body: some View {
        let dates = groups
        let extras = timeline
        let days = Set(dates.keys).union(extras.keys).sorted(by: >)
        ScrollView {
            LazyVStack(alignment: .leading,spacing: 18) {
                Text(store.journalFilter == nil ? tr("工作日志", "Journal") : tr("项目历程", "Project history")).font(.largeTitle.bold())
                ProjectFilter(choice:$store.journalFilter)
                if days.isEmpty { Empty(icon: "clock",title: tr("暂无记录", "No entries"),text: tr("在任务中记录进展，日志将按天汇总。", "Task updates are grouped by day.")) }
                ForEach(days,id: \.self) { day in
                    Text(day.shortDay).font(.title2.bold()).padding(.top,9)
                    ForEach(extras[day] ?? []) { event in
                        if let note = event.note {
                            Button { store.sheet = .note(note) } label: {
                                Label(tr("笔记 · ", "Note · ") + note.title,systemImage:"note.text")
                            }.buttonStyle(.link)
                        } else {
                            Label(tr("发布 · ", "Release · ") + event.name,systemImage:"tag.fill").foregroundStyle(.green)
                        }
                    }
                    ForEach(dates[day] ?? []) { item in
                        VStack(alignment: .leading,spacing: 9) {
                            Button {
                                if !item.project.archived { store.page = .project(item.project.id) }
                                store.selected = item.task.id
                            } label: {
                                HStack {
                                    Text(item.project.title).foregroundStyle(item.project.tint.color)
                                    Text(item.task.title).font(.headline)
                                    Image(systemName: "arrow.up.right").foregroundStyle(.secondary).font(.caption)
                                }
                            }.buttonStyle(.plain)
                            UpdateView(entry: item.entry,color: item.project.tint.color,journal: true)
                        }
                        Divider()
                    }
                }
            }.frame(maxWidth: 760,alignment: .leading).padding(30).frame(maxWidth: .infinity)
        }
    }
}

struct TaskLinks: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    let task: Work
    var body: some View {
        let links = task.links.compactMap { plan.items[$0] } + plan.waiting(task).filter { !task.links.contains($0.id) }
        if let parent = task.parentID.flatMap({ plan.items[$0] }) {
            link(parent, icon: "arrow.turn.left.up")
        }
        if !links.isEmpty {
            VStack(alignment: .leading,spacing: 8) {
                Text(tr("前置任务", "Prerequisites")).font(.headline)
                ForEach(links) { w in link(w, icon: plan.percent(w) == 100 ? "checkmark.circle" : "lock") }
            }
        }
        if !task.milestone {
            VStack(alignment: .leading,spacing: 8) {
                if let children = plan.children[task.id] {
                    Text(tr("子任务", "Subtask")).font(.headline)
                    ForEach(children) { w in link(w,icon: "arrow.turn.down.right") }
                }
                if !p.archived {
                    Button { store.newTask(p,parent: task) } label: {
                        Label(tr("添加子任务", "Add subtask"),systemImage: "plus")
                    }.buttonStyle(.link).help(tr("添加后，本任务进度由所有底层子任务加权计算", "Leaf task effort will determine this task’s progress."))
                }
            }
        }
    }
    func link(_ w: Work,icon: String) -> some View {
        Button {
            if !p.archived { store.page = .project(p.id); store.hidden = []; store.query = "" }
            store.selected = w.id
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(plan.percent(w) == 100 ? Color.green : .secondary)
                Text(w.title).lineLimit(1)
                Spacer()
                Text("\(plan.percent(w))%").foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
