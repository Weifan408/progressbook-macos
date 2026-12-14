import SwiftUI

extension Tint {
    var color: Color {
        switch self {
        case .blue: return .blue
        case .teal: return .teal
        case .green: return .green
        case .purple: return .purple
        case .orange: return .orange
        case .pink: return .pink
        case .indigo: return .indigo
        case .mint: return .mint
        case .red: return .red
        case .brown: return .brown
        }
    }
    var name: String {
        switch self {
        case .blue: return tr("蓝色", "Blue")
        case .teal: return tr("青色", "Teal")
        case .green: return tr("绿色", "Green")
        case .purple: return tr("紫色", "Purple")
        case .orange: return tr("橙色", "Orange")
        case .pink: return tr("粉色", "Pink")
        case .indigo: return tr("靛蓝", "Indigo")
        case .mint: return tr("薄荷", "Mint")
        case .red: return tr("红色", "Red")
        case .brown: return tr("棕色", "Brown")
        }
    }
}
struct Meter: View {
    let percent: Int
    let color: Color
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Color.secondary.opacity(0.14))
                .overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: g.size.width * Double(percent) / 100)
                }
        }.frame(height: 5).animation(reduceMotion ? nil : .easeOut(duration:0.24),value:percent).accessibilityLabel(tr("进度 \(percent)%", "Progress \(percent)%"))
    }
}
struct Empty: View {
    let icon: String
    let title: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 32)).foregroundStyle(.secondary)
            Text(title).font(.title3.bold())
            if !text.isEmpty { Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }.padding(30).frame(maxWidth: .infinity)
    }
}
struct Workspace: View {
    @EnvironmentObject var store: Store
    @AppStorage("pinned") var pinned = ""
    @FocusState var searching: Bool
    @Environment(\.openWindow) var openWindow
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 168, ideal: 207, max: 280)
        } detail: {
            HStack(spacing: 0) {
                ZStack {
                    Color(nsColor: .textBackgroundColor)
                    if store.locked {
                        VStack {
                            Empty(icon: "lock", title: tr("资料已保护", "Data protected"), text: tr("请通过备份恢复工作记录。", "Restore your work from a backup."))
                            Button(tr("打开备份中心", "Open Backup Center")) { store.sheet = .backups(nil) }.buttonStyle(.borderedProminent)
                            Button(tr("恢复上一次保存", "Restore previous save")) { store.restore(true) }
                            Button(tr("选择备份文件…", "Choose backup…")) { store.restore() }
                        }
                    } else {
                        content.id(store.page)
                    }
                }
                if let p = store.owner, let w = store.focused {
                    Divider()
                    Inspector(p: p, task: w).id(w.id).frame(width: 298)
                }
            }
            .overlay(alignment:.bottom) {
                if let text = store.message {
                    Label(text,systemImage:"checkmark.circle.fill").font(.callout.bold())
                        .padding(.horizontal,16).padding(.vertical,9).background(.regularMaterial,in:Capsule())
                        .shadow(color:.black.opacity(0.08),radius:7).padding(.bottom,16)
                        .transition(.opacity).allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration:0.17),value:store.message)
            .task(id:store.message) {
                guard store.message != nil else { return }
                try? await Task.sleep(nanoseconds:1_600_000_000)
                if !Task.isCancelled { store.message = nil }
            }
            .navigationTitle(store.current?.title ?? tr("进度簿", "ProgressBook"))
            .toolbar {
                if !store.locked {
                    if store.page != .sync && store.page != .reports && store.page != .tags && store.page != .trash && store.page != .dashboard && store.page != .focus && store.page != .archive && store.page != .review && store.page != .calendar {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField(searchHint, text: $store.query)
                                .textFieldStyle(.plain).focused($searching)
                                .onChange(of: store.query) { _ in store.hidden = [] }
                            if !store.query.isEmpty {
                                Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.plain)
                            }
                        }.padding(.horizontal,9).padding(.vertical,6).frame(width: 182)
                            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
                    }
                    Button { store.sheet = .palette } label: { Label(tr("全局搜索", "Search"),systemImage:"magnifyingglass.circle") }
                        .help(tr("全局搜索与操作  ⌘K", "Search & actions  ⌘K")).disabled(!store.canOpenPalette)
                    Button { store.undoEdit() } label: { Label(tr("撤销资料更改", "Undo change"),systemImage:"arrow.uturn.backward") }
                        .help(tr("撤销上次资料更改  ⌥⌘Z", "Undo last change  ⌥⌘Z")).disabled(!store.canUndoEdit)
                    if let p = store.current {
                        Button { store.newTask(p) } label: { Label(tr("新建任务", "New task"), systemImage: "plus") }.help(tr("新建任务  ⌘N", "New task  ⌘N"))
                        ProjectMenu(p: p)
                    } else {
                        Button { store.newProject() } label: { Label(tr("新建项目", "New project"), systemImage: "folder.badge.plus") }
                    }
                }
            }
            .background(Button("") { searching = true }.keyboardShortcut("f").hidden())
        }
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)) { _ in
            store.refreshRepeats()
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshRepeats()
        }
        .onChange(of:store.book.active.map(\.id)) { _ in store.refreshRepeats() }
        .onChange(of:store.prompt?.id) { value in
            if value == nil { DispatchQueue.main.async { store.refreshRepeats() } }
        }
        .sheet(item:$store.sheet,onDismiss:{
            store.saveError = nil
            let action = store.afterPalette
            store.afterPalette = nil
            if let action { DispatchQueue.main.async { action() } }
            else { store.refreshRepeats() }
        }) { editor in
            EditorView(editor: editor).environmentObject(store)
        }
        .alert(item: $store.prompt) { prompt in
            Alert(title: Text(prompt.title), message: Text(prompt.body),
                  primaryButton: .destructive(Text(prompt.action ?? tr("确定", "OK")), action: prompt.perform),
                  secondaryButton: .cancel(Text(tr("取消", "Cancel"))))
        }
        .alert(tr("进度簿", "ProgressBook"), isPresented: Binding(get: { store.sheet == nil && store.saveError != nil },
                                         set: { if !$0 { store.saveError = nil } })) {
            Button(tr("好", "OK")) { store.saveError = nil }
        } message: { Text(store.saveError ?? "") }
    }
    var searchHint: String {
        switch store.page {
        case .journal: return tr("搜索工作日志", "Search journal")
        case .notebook: return tr("搜索标题和正文", "Search title and body")
        case .overview: return tr("搜索项目", "Search projects")
        default: return tr("搜索任务", "Search tasks")
        }
    }
    @ViewBuilder var content: some View {
        switch store.page {
        case .project:
            if let p = store.current { ProjectView(p: p) }
        case .tags: TagPage()
        case .reports: ReportPage()
        case .trash: TrashPage()
        case .dashboard: DashboardPage()
        case .sync: SyncPage(monitor:store.sync)
        case .focus: FocusPage()
        case .today: TodayView()
        case .calendar: PlannerView()
        case .notebook: NotebookView()
        case .review: ReviewView()
        case .overview: Portfolio(archive: false)
        case .archive: Portfolio(archive: true)
        case .next: NextView()
        case .journal: Journal()
        }
    }
    var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: Binding<Page?>(get: { store.page }, set: { if let page = $0 { store.page = page } })) {
                Section(tr("工作空间", "Workspace")) {
                    Label(tr("工作台", "Dashboard"),systemImage:"rectangle.3.group").tag(Page.dashboard)
                    Label(tr("今天", "Today"),systemImage:"sun.max").tag(Page.today)
                    FocusSidebarLabel(clock:store.clock,session:store.book.timer).tag(Page.focus)
                    Label(tr("日历与周计划", "Calendar & Week"),systemImage:"calendar").tag(Page.calendar)
                }
                Section(tr("项目管理", "Manage")) {
                    Label(tr("项目总览", "Projects"), systemImage: "square.grid.2x2").tag(Page.overview)
                    Label(tr("下一步", "Next step"), systemImage: "arrow.right.circle").tag(Page.next)
                    SyncSidebar(monitor:store.sync).tag(Page.sync)
                    Label(tr("标签与重复", "Tags & repeats"),systemImage:"tag").tag(Page.tags)
                }
                Section(tr("记录与复盘", "Review")) {
                    Label(tr("笔记与灵感", "Notes & ideas"),systemImage:"note.text").tag(Page.notebook)
                    Label(tr("报告中心", "Reports"),systemImage:"doc.richtext").tag(Page.reports)
                    Label(tr("工作回顾", "Review"),systemImage:"chart.bar").tag(Page.review)
                    Label(tr("工作日志", "Journal"), systemImage: "clock.arrow.circlepath").tag(Page.journal)
                }
                Section(tr("我的项目", "My projects")) {
                    ForEach(store.book.active.sorted { pinned.contains($0.id.uuidString) && !pinned.contains($1.id.uuidString) }) { p in
                        HStack(spacing: 9) {
                            Image(systemName:p.symbol.rawValue).frame(width:18).foregroundStyle(store.page == .project(p.id) ? Color.white : p.tint.color)
                            Text(p.title).lineLimit(1)
                            if pinned.contains(p.id.uuidString) { Image(systemName:"pin.fill").font(.caption2) }
                            Spacer()
                            Text("\(p.tasks.progress)%").font(.caption.monospacedDigit()).opacity(0.78)
                        }.tag(Page.project(p.id)).contextMenu { ProjectActions(p: p) }
                    }
                    Button { store.newProject() } label: { Label(tr("新建项目", "New project"), systemImage: "plus") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).disabled(store.locked)
                }
                Section(tr("其他", "Other")) {
                    Label(tr("已归档", "Archived"), systemImage: "archivebox").tag(Page.archive)
                    HStack {
                        Label(tr("回收站", "Trash"),systemImage:"trash")
                        Spacer()
                        if !store.book.trash.isEmpty {
                            Text("\(store.book.trash.count)").font(.caption.monospacedDigit())
                                .padding(.horizontal,6).padding(.vertical,2).background(.quaternary,in:Capsule())
                        }
                    }.contentShape(Rectangle()).tag(Page.trash)
                }
            }.listStyle(.sidebar)
            Divider()
            HStack {
                Menu {
                    Button(tr("备份中心…", "Backup Center…")) { store.sheet = .backups(nil) }
                    Divider()
                    Button(tr("导出全部数据…", "Export all data…")) { store.export() }.disabled(store.locked)
                    Button(tr("从备份恢复…", "Restore backup…")) { store.restore() }
                    Button(tr("恢复上一次保存…", "Restore previous save…")) { store.restore(true) }
                    ForEach(store.legacySuffixes,id: \.self) { suffix in
                        Button(tr("恢复升级前的资料（格式 ", "Restore before upgrade (format ") + suffix.dropFirst() + "）…") { store.restore(legacy:suffix) }
                    }
                } label: { Label(tr("备份与恢复", "Backups"), systemImage: "externaldrive") }
                    .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                Button { openWindow(id:"preferences") } label: { Image(systemName:"gearshape") }
                    .buttonStyle(.plain).help(tr("设置  ⌘,", "Settings  ⌘,"))
            }.padding(14).foregroundStyle(.secondary)
        }
    }
}
struct ProjectMenu: View {
    let p: Project
    var body: some View {
        Menu { ProjectActions(p: p) } label: { Label(tr("项目选项", "Project options"),systemImage: "ellipsis.circle") }
            .menuIndicator(.hidden).help(tr("项目选项", "Project options"))
    }
}
struct ProjectActions: View {
    @EnvironmentObject var store: Store
    let p: Project
    var body: some View {
        if !p.archived { PinAction(id:p.id) }
        Button(tr("存为项目模板…", "Save as template…")) { store.sheet = .template(p) }
        Button(tr("项目复盘", "Project review")) { store.reportProject = p.id; store.page = .reports }
        Button(tr("项目历程", "Project history")) { store.journalFilter = p.id; store.page = .journal }
        Button(tr("项目笔记", "Project notes")) { store.noteFilter = p.id; store.showingIdeas = false; store.page = .notebook }
        if !p.archived {
            Button(tr("Codex 自动同步", "Codex sync")) { store.syncSelection = p.id; store.page = .sync }
            Button(tr("编辑项目…", "Edit project…")) { store.sheet = .project(p) }
            Button(tr("新建里程碑…", "New milestone…")) { store.newTask(p,milestone: true) }
            Button(tr("添加阶段…", "Add stage…")) { store.sheet = .stage(p,Stage(title: "")) }
        }
        Button(p.archived ? tr("取消归档", "Unarchive") : tr("归档项目", "Archive project")) {
            var copy = p; copy.archived.toggle()
            if store.save(copy) { store.page = copy.archived ? .archive : .project(copy.id) }
        }
        Divider()
        Button(p.demo ? tr("删除示例项目…", "Delete sample…") : tr("删除项目…", "Delete project…"), role: .destructive) { store.remove(p) }
    }
}
struct ProjectView: View {
    @EnvironmentObject var store: Store
    let p: Project
    @State private var tab = UserDefaults.standard.integer(forKey:"projectTab")
    @State private var selecting = false
    @State private var selection = Set<UUID>()
    @StateObject private var drag = Reorder()
    var viewPicker: some View {
        Picker(tr("视图", "View"),selection:$tab) {
            Text(tr("任务列表", "Tasks")).tag(0)
            Text(tr("看板", "Board")).tag(3)
            Text(tr("甘特图", "Gantt")).tag(1)
            Text(tr("版本", "Release")).tag(2)
        }.labelsHidden()
    }
    var body: some View {
        let plan = p.plan
        ScrollView {
            VStack(alignment: .leading,spacing: 20) {
                ProjectHeader(p:p,plan:plan).padding(.horizontal,9)
                HStack {
                    ViewThatFits(in:.horizontal) {
                        viewPicker.pickerStyle(.segmented).frame(width:262)
                        viewPicker.pickerStyle(.menu).fixedSize()
                    }.onChange(of:tab) { selecting = false; selection.removeAll(); if $0 == 3 { store.selected = nil } }
                    Spacer()
                    if tab == 0 && !selecting {
                        Button(tr("多选", "Select")) { store.selected = nil; selecting = true }
                    }
                    if tab == 2 {
                        Button { store.sheet = .release(p,Release()) } label: { Label(tr("版本", "Release"),systemImage:"plus") }
                    } else {
                    Button { store.newTask(p,milestone: true) } label: {
                        Label(tr("里程碑", "Milestone"),systemImage: "plus.diamond")
                    }.help(tr("新建里程碑", "New milestone"))
                    }
                }.padding(.horizontal,7)
                if selecting {
                    BatchPlan(project:p,ids:$selection,active:$selecting)
                }
                if tab == 3 {
                    BoardView(p:p,plan:plan)
                } else if tab == 2 {
                    ReleaseList(p:p,plan:plan)
                } else if !store.query.clean.isEmpty && !p.tasks.contains(where: { $0.matches(store.query) }) {
                    Empty(icon: "magnifyingglass", title: tr("没有匹配的任务", "No matching tasks"), text: tr("换个关键词试试", "Try another search"))
                } else {
                    if tab == 1 {
                        GanttView(p: p, plan: plan)
                    } else {
                        LazyVStack(spacing:20) {
                            ForEach(p.stages) { stage in
                                let matches = plan.rows(in: stage.id,hidden:store.hidden,query:store.query)
                                if store.query.clean.isEmpty || !matches.isEmpty {
                                    StageGroup(p: p, plan: plan, stage: stage, matches: matches, selecting:selecting, selection:$selection)
                                }
                            }
                        }
                    }
                    Button { store.sheet = .stage(p,Stage(title: "")) } label: {
                        Label(tr("添加阶段", "Add stage"), systemImage: "plus")
                    }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.leading,9)
                }
            }.padding(.horizontal,21).padding(.vertical,24)
                .coordinateSpace(name:"project-list").environmentObject(drag)
        }
    }
}
struct StageGroup: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    let stage: Stage
    let matches: [Work]
    let selecting: Bool
    @Binding var selection: Set<UUID>
    var collapsed: Bool { store.hidden.contains(stage.id) }
    var body: some View {
        let tasks = plan.leaves.filter { $0.stageID == stage.id }
        LazyVStack(alignment: .leading,spacing: 3) {
            HStack {
                Button {
                    if collapsed { store.hidden.remove(stage.id) } else { store.hidden.insert(stage.id) }
                } label: {
                    HStack {
                        Image(systemName: collapsed ? "chevron.right" : "chevron.down").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 11)
                        Text(stage.title).font(.system(size: 15,weight: .semibold)).lineLimit(1)
                        Text("\(tasks.completed)/\(tasks.count)").font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
                Spacer()
                if let due = stage.due {
                    Button { store.sheet = .stage(p,stage) } label: {
                        Label(due.shortDay,systemImage: "flag").font(.caption)
                    }.buttonStyle(.plain).foregroundStyle(due < Date().day && tasks.progress < 100 ? Color.red : .secondary)
                }
                Button { store.newTask(p,stage: stage.id) } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain).help(tr("在此阶段添加任务", "Add a task here"))
                Menu {
                    Button(tr("编辑阶段…", "Edit stage…")) { store.sheet = .stage(p,stage) }
                    Button(tr("添加里程碑…", "Add milestone…")) { store.newTask(p,stage: stage.id,milestone: true) }
                    Button(tr("删除空阶段", "Delete empty stage"),role: .destructive) {
                        var copy = p
                        copy.stages.removeAll { $0.id == stage.id }
                        store.save(copy)
                    }.disabled(!tasks.isEmpty || p.stages.count < 2)
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.padding(.horizontal,8).padding(.bottom,5)
            .contentShape(Rectangle())
            .modifier(SortTarget(id:stage.id,stage:true))
            Divider().padding(.horizontal,8)
            if !collapsed {
                ForEach(matches) { task in
                    if selecting {
                        let disabled = task.done || plan.summary(task)
                        Toggle(isOn:Binding(get:{ selection.contains(task.id) },set:{ checked in
                            if checked { selection.insert(task.id) } else { selection.remove(task.id) }
                        })) {
                            Text(task.title).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
                        }.toggleStyle(.checkbox).disabled(disabled)
                            .padding(.leading,CGFloat(plan.depth(task))*14).padding(9)
                            .background(selection.contains(task.id) ? Color.accentColor.opacity(0.09) : .clear,in:RoundedRectangle(cornerRadius:7))
                    } else {
                        SortableRow(p: p, plan: plan, task: task)
                    }
                }
                if tasks.isEmpty {
                    Button { store.newTask(p,stage: stage.id) } label: { Label(tr("添加任务", "Add task"),systemImage: "plus.circle") }
                        .buttonStyle(.plain).padding(10).foregroundStyle(.secondary)
                }
            }
        }
    }
}
// Track local row positions, including variable heights for progress notes.
@MainActor final class Reorder: ObservableObject {
    var frames: [UUID:CGRect] = [:]
    @Published var destination: UUID?
    @Published var below = false
    func track(_ point: CGPoint, excluding source: UUID) {
        let hit = frames.first { $0.key != source && $0.value.contains(point) }
        destination = hit?.key
        below = point.y > (hit?.value.midY ?? 0)
    }
    func finish() { destination = nil }
}
struct SortTarget: ViewModifier {
    @EnvironmentObject var drag: Reorder
    let id: UUID
    var stage = false
    func body(content: Content) -> some View {
        content.background(GeometryReader { geo in
            let rect = geo.frame(in:.named("project-list"))
            Color.clear.onAppear { drag.frames[id] = rect }
                .onChange(of:rect) { drag.frames[id] = $0 }
                .onDisappear { drag.frames.removeValue(forKey:id) }
        }).overlay(alignment: drag.below || stage ? .bottom : .top) {
            if id == drag.destination { Capsule().fill(Color.accentColor).frame(height:2).allowsHitTesting(false) }
        }
    }
}
struct SortableRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var drag: Reorder
    let p: Project
    let plan: Plan
    let task: Work
    @GestureState private var moving = false
    var body: some View {
        HStack(spacing:0) {
            Image(systemName:"line.3.horizontal")
                .font(.system(size:10,weight:.medium)).foregroundStyle(.secondary.opacity(0.75))
                .frame(width:19,height:32).contentShape(Rectangle())
                .help(tr("拖到目标行的上方或下方排序，拖到阶段标题移入该阶段", "Drop above or below a row to reorder, or on a stage to move there"))
                .gesture(DragGesture(minimumDistance:3,coordinateSpace:.named("project-list"))
                    .updating($moving) { _,active,_ in active = true }
                    .onChanged { drag.track($0.location,excluding:task.id) }
                    .onEnded { value in
                        drag.track(value.location,excluding:task.id)
                        defer { drag.finish() }
                        guard let target = drag.destination else { return }
                        if p.stages.contains(where: { $0.id == target }) {
                            var copy = p
                            var w = task; w.stageID = target; w.parentID = nil
                            copy.put(w)
                            copy.tasks.removeAll { $0.id == task.id }
                            copy.tasks.append(w)
                            if store.save(copy) { store.hidden.remove(target) }
                        } else {
                            _ = store.move(p,id:task.id,beside:target,after:drag.below)
                        }
                    })
                .onChange(of:moving) { if !$0 { drag.finish() } }
            TaskRow(p: p,plan: plan,task: task)
        }
        .opacity(moving ? 0.45 : 1)
        .modifier(SortTarget(id:task.id))
    }
}
struct TaskRow: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    let task: Work
    @AppStorage("density") var density = 0
    @AppStorage("bodySize") var size = 13
    var crossProject = false
    @Environment(\.colorScheme) var scheme
    @State private var hover = false
    var percent: Int { plan.percent(task) }
    var done: Bool { percent == 100 }
    var parent: Bool { plan.summary(task) }
    var waiting: Bool { !done && !plan.waiting(task).isEmpty }
    var color: Color { done ? .green : plan.blocked(task) ? .orange : p.tint.color }
    var subtitle: String {
        let prefix = crossProject ? p.title + "  ·  " : ""
        if waiting { return prefix + tr("等待 ", "Waiting for ") + plan.waiting(task).map(\.title).joined(separator: tr("、", ", ")) }
        if parent || done { return "" }
        if task.blocked { return prefix + (task.history.last?.block ?? "") }
        return prefix + (crossProject && task.next.isEmpty ? p.stage(task.stageID) : task.next)
    }
    var body: some View {
        HStack(spacing: 9) {
            if parent {
                Button {
                    if store.hidden.contains(task.id) { store.hidden.remove(task.id) } else { store.hidden.insert(task.id) }
                } label: {
                    Image(systemName: store.hidden.contains(task.id) ? "chevron.right" : "chevron.down")
                        .font(.caption.bold()).frame(width: 17)
                }.buttonStyle(.plain).help(tr("展开或折叠子任务", "Toggle subtasks"))
            } else {
                Button {
                    var edited = task; edited.toggle(); store.saveTask(edited, in: p)
                } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : waiting ? "lock.circle" : "circle")
                        .font(.system(size: 17)).foregroundStyle(done ? Color.green : .secondary)
                }.buttonStyle(.plain).disabled(waiting).help(done ? tr("重新打开", "Reopen") : waiting ? tr("等待前置任务完成", "Waiting for prerequisites") : tr("标为完成", "Mark done"))
            }
            Button { store.selected = task.id } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading,spacing: 4) {
                        HStack(spacing: 5) {
                            if task.recurrence != nil { Image(systemName:"repeat").font(.caption).foregroundStyle(.secondary).help(tr("重复任务", "Recurring tasks")) }
                            if task.milestone { Image(systemName:"diamond.fill").foregroundStyle(.purple).font(.caption).help(tr("里程碑", "Milestone")) }
                            Text(task.title).font(.system(size: CGFloat(size+1),weight: parent ? .semibold : .regular)).lineLimit(1)
                                .strikethrough(done).foregroundStyle(done ? Color.secondary : .primary)
                            if task.priority == .high && !done {
                                Image(systemName: "flag.fill").font(.caption2).foregroundStyle(.red).help(tr("高优先级", "High priority"))
                            }
                        }
                        if !subtitle.isEmpty {
                            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 2)
                    if plan.blocked(task) { Text(waiting ? tr("等待中", "Waiting") : tr("受阻", "Blocked")).font(.caption).foregroundStyle(.orange) }
                    else if (!done && percent > 0) || parent {
                        Meter(percent: percent,color: color).frame(width: 40)
                        Text("\(percent)%").font(.caption).foregroundStyle(color)
                    }
                    if let due = task.due, !done {
                        Text(due.day == Date().day ? tr("今天", "Today") : due.shortDay)
                            .foregroundStyle(due < Date().day ? Color.red : due.day == Date().day ? color : Color.secondary)
                            .font(.caption).frame(minWidth: 55, alignment: .trailing)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal,9).padding(.vertical,CGFloat(8+3*density))
        .padding(.leading,crossProject ? 0 : CGFloat(min(6,plan.depth(task))) * 16)
        .background(store.selected == task.id ? p.tint.color.opacity(scheme == .dark ? 0.25 : 0.12) : hover ? Color.secondary.opacity(scheme == .dark ? 0.15 : 0.07) : .clear,
                    in: RoundedRectangle(cornerRadius: 7))
        .onHover { hover = $0 }
        .contextMenu {
            if !crossProject {
                let peers = p.tasks.filter { $0.parentID == task.parentID && $0.stageID == task.stageID }
                if let i = peers.firstIndex(where: { $0.id == task.id }) {
                    if i > 0 {
                        Button(tr("上移", "Move up")) { _ = store.move(p,id:task.id,beside:peers[i-1].id,after:false) }
                    }
                    if i+1 < peers.count {
                        Button(tr("下移", "Move down")) { _ = store.move(p,id:task.id,beside:peers[i+1].id,after:true) }
                    }
                }
                Divider()
            }
            if !parent {
                Button(task.planned(store.focusDay) ? tr("移出今日计划", "Remove from today") : tr("加入今日计划", "Add to today")) {
                    store.schedule(task,in:p,day:store.focusDay)
                }
            }
            if !parent && !task.done {
                Button(tr("前往专注", "Go to Focus")) { store.chooseFocus(task.id) }
            }
            if !parent { Button(tr("记录进展…", "Log progress…")) { store.sheet = .update(p,task) } }
            if !task.milestone { Button(tr("添加子任务…", "Add subtask…")) { store.newTask(p,parent: task) } }
            Button(tr("编辑任务…", "Edit task…")) { store.sheet = .task(p,task) }
            Button(tr("删除任务…", "Delete task…"),role: .destructive) { store.remove(p,task: task) }
        }
    }
}
