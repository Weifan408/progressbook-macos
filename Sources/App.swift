import SwiftUI
import UniformTypeIdentifiers

enum Editor: Identifiable {
    case backups(URL?), welcome, syncRules(SyncLink)
    case project(Project), stage(Project,Stage), task(Project,Work), update(Project,Work)
    case hold(Project,Work)
    case manual(UUID?)
    case report(Report)
    case template(Project), instantiate(Project), palette, history(LogItem)
    case note(NotebookEntry), release(Project,Release), schedule(Date)
    var id: String {
        switch self {
        case .project(let p): return p.id.uuidString
        case .stage(_,let s): return s.id.uuidString
        case .task(_,let w), .update(_,let w), .hold(_,let w): return w.id.uuidString
        case .note(let n): return n.id.uuidString
        case .release(_,let v): return v.id.uuidString
        case .schedule: return "schedule"
        case .report: return "report"
        case .manual: return "manual"
        case .backups: return "backups"
        case .syncRules: return "syncRules"
        case .welcome: return "welcome"
        case .palette: return "palette"
        case .history(let log): return log.id.uuidString
        case .instantiate: return "instantiate"
        case .template: return "template"
        }
    }
}
struct Prompt: Identifiable {
    let id = UUID()
    var title: String
    var body: String
    var action: String?
    var perform: () -> Void = {}
}
enum SaveMode { case edit, undo, reset }
@MainActor final class Store: ObservableObject {
    let sync = SyncMonitor()
    @Published var syncSelection:UUID?
    @Published private(set) var book = Book() {
        didSet { cachedBoard = nil; cachedTrend = nil; sync.revision += 1 }
    }
    private var cachedBoard: (hours:Int, model:Dashboard)?
    private var cachedTrend: (project:UUID?, day:Date, count:Int, model:TrendSeries)?
    func dashboard(hours:Int) -> Dashboard {
        if let cachedBoard, cachedBoard.hours == hours, cachedBoard.model.today == focusDay {
            return cachedBoard.model
        }
        let result = Dashboard(book,day:focusDay,hours:hours)
        cachedBoard = (hours,result)
        return result
    }
    func trend(project:UUID?,day:Date,count:Int) -> TrendSeries {
        if let cachedTrend, cachedTrend.project == project, cachedTrend.day == day, cachedTrend.count == count {
            return cachedTrend.model
        }
        let result = TrendSeries(book.active.filter { project == nil || $0.id == project },day:day,count:count)
        cachedTrend = (project,day,count,result)
        return result
    }
    @Published var page: Page = .overview {
        didSet {
            if let data = try? JSONEncoder().encode(page) { UserDefaults.standard.set(data,forKey:"lastPage") }
            if oldValue != page { query = ""; selected = nil; hidden = [] }
        }
    }
    var logDrafts = [UUID:String]()
    @Published var selected: UUID?
    @Published var date = Date().day
    @Published var journalFilter: UUID?
    @Published var noteFilter: UUID?
    @Published var showingIdeas = false
    @Published var focusDay = Date().day
    @Published var query = ""
    @Published var hidden = Set<UUID>()
    @Published var sheet: Editor?
    @Published var prompt: Prompt?
    @Published var saveError: String?
    @Published var locked = false
    @Published var message: String?
    @Published var reportProject: UUID?
    @Published var tagFilter: String?
    @Published private(set) var undoBooks = [Book]()
    var afterPalette: (() -> Void)?
    let desktop = DesktopTools()
    let clock = FocusClock()
    @Published var recovered = false
    @Published var focusChoice: UUID?
    @Published var tomato = false
    let url: URL
    private var lastData: Data?
    var current: Project? {
        guard case .project(let id) = page else { return nil }
        return book.projects.first { $0.id == id }
    }
    var owner: Project? {
        guard let id = selected else { return nil }
        return book.projects.first { $0.tasks.contains { $0.id == id } }
    }
    var focused: Work? { owner?.tasks.first { $0.id == selected } }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = support.appendingPathComponent("ProgressBook/book.json")
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                let raw = try Data(contentsOf:url)
                lastData = raw
                book = try Book.decode(raw)
            } else {
                guard try backups.history().isEmpty else { throw BackupIssue.missing }
                lastData = try backups.persist(book,expected:nil,restoring:false,locked:false,cadence:.off)
                sheet = .welcome
            }
            start()
            if let key = book.timer?.checkpointKey {
                book.timer?.recover(checkpoint:UserDefaults.standard.object(forKey:key) as? Date,now:Date())
                recovered = true
            }
            if let timer = book.timer {
                page = .focus
                focusChoice = timer.taskID
                tomato = timer.limit != nil
            }
        } catch {
            locked = true
            saveError = tr("无法读取或初始化资料，已暂停写入。\n", "Could not read or initialize the library. Writes paused.\n") + error.localizedDescription
        }
    }
    func start() {
        query = ""; hidden = []; selected = nil; noteFilter = nil; journalFilter = nil
        let home = HomePage(rawValue:UserDefaults.standard.string(forKey:"home") ?? "") ?? .dashboard
        switch home {
        case .resume: page = Page.restored(UserDefaults.standard.data(forKey:"lastPage"),in:book); return
        case .dashboard: page = .dashboard; return
        case .today: page = .today; return
        case .calendar: page = .calendar; return
        case .overview: page = .overview; return
        case .project: break
        }
        if let p = book.active.first {
            page = .project(p.id)
            selected = p.plan.next?.id
        } else { page = .overview }
    }
    @discardableResult func commit(_ next: Book, restoring: Bool = false, mode:SaveMode = .edit) -> Bool {
        guard !locked || restoring else { return false }
        do {
            let cadence = BackupCadence(rawValue:UserDefaults.standard.string(forKey:"cadence") ?? "") ?? .off
            lastData = try backups.persist(next,expected:lastData,restoring:restoring,locked:locked,cadence:cadence)
            if restoring {
                sync.restored()
                logDrafts.removeAll()
                reportProject = nil
                focusChoice = next.timer?.taskID
                tomato = next.timer?.limit != nil
            }
            if restoring || mode == .reset || book.timer != nil || next.timer != nil {
                undoBooks.removeAll()
            } else if mode == .undo {
                _ = undoBooks.popLast()
            } else {
                if undoBooks.count >= 20 { undoBooks.removeFirst() }
                undoBooks.append(book)
            }
            let oldKey = book.timer?.checkpointKey
            locked = false; saveError = nil; book = next; sheet = nil
            if oldKey != next.timer?.checkpointKey {
                if let oldKey { UserDefaults.standard.removeObject(forKey:oldKey) }
                clock.track(self)
            }
            if restoring || next.timer == nil || next.timer?.since != nil { recovered = false }
            return true
        } catch { saveError = tr("保存失败，改动尚未写入。\n", "Save failed. Changes are unsaved.\n") + error.localizedDescription; return false }
    }
    @discardableResult func save(_ p: Project) -> Bool {
        var next = book
        if let i = next.projects.firstIndex(where: { $0.id == p.id }) {
            next.projects[i] = p
        } else { next.projects.insert(p, at: 0) }
        return commit(next)
    }
    func saveTask(_ work: Work, in p: Project) {
        var project = p
        project.put(work)
        let generated = work.recurrence == nil ? 0 : project.generateRepeats(through:Date())
        if save(project) {
            if generated > 0 { message = tr("已补建 \(generated) 项重复任务", "Recurring tasks added: \(generated)") }
            hidden.remove(work.stageID)
            var parent = work.parentID
            while let id = parent {
                hidden.remove(id)
                parent = project.tasks.first { $0.id == id }?.parentID
            }
            if page == .tags || page == .dashboard || page == .focus || (page == .next && work.done) { selected = nil } else { selected = work.id }
            if !work.matches(query) { query = "" }
        }
    }
    func move(_ p: Project, id: UUID, beside target: UUID, after: Bool) -> Bool {
        var copy = p
        do {
            try copy.move(id, beside: target, after: after)
            return save(copy)
        } catch { saveError = error.localizedDescription; return false }
    }
    func newTask(_ p: Project, stage: UUID? = nil, parent: Work? = nil, milestone: Bool = false) {
        let target = parent?.stageID ?? stage ?? p.plan.next?.stageID ?? p.stages.last!.id
        var w = Work(title: "",stageID: target, parentID: parent?.id)
        w.releaseID = parent?.releaseID
        if milestone {
            w.isMilestone = true
            w.due = p.stages.first { $0.id == target }?.due ?? p.due ?? Date().day
        }
        sheet = .task(p,w)
    }
    func schedule(_ w: Work, in p: Project, day: Date) {
        var copy = p
        var task = w
        task.schedule(day,included:!w.planned(day))
        copy.put(task)
        save(copy)
    }
    func viewDay(_ day: Date) { date = day.day; page = .calendar }
    func newProject() { sheet = .project(Project(title: "")) }
    func remove(_ p: Project, task: Work? = nil) {
        prompt = Prompt(title:tr("将「\(task?.title ?? p.title)」移到回收站？", "Move “\(task?.title ?? p.title)” to Trash?"),
                        body:task == nil ? tr("任务和工时随项目保留，笔记暂时解除关联。可在回收站恢复。", "Tasks and time stay with the project. Notes are unlinked temporarily. Restore from Trash.") : tr("进度和工时会保留，子任务上移一级，相关前置关系解除。删除重复任务会停止后续生成。", "Progress and time are kept. Subtasks move up one level and dependencies are removed. Recurrence stops."),
                        action:tr("移到回收站", "Move to Trash")) {
            var next = self.book
            if let task { next.trashTask(task.id,in:p.id) }
            else { next.trashProject(p.id) }
            if self.commit(next) {
                if task == nil { self.start() }
                else if self.selected == task?.id { self.selected = nil }
                self.message = tr("已移到回收站", "Moved to Trash")
            }
        }
    }
    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = tr("进度簿-\(Date().localFileDate).json", "ProgressBook-\(Date().localFileDate).json")
        guard panel.runModal() == .OK, let target = panel.url else { return }
        var snapshot = book
        snapshot.timer?.pause(Date())
        guard target.resolvingSymlinksInPath() != url.resolvingSymlinksInPath(),
              target.deletingLastPathComponent().resolvingSymlinksInPath().path != backups.folder.resolvingSymlinksInPath().path else {
            saveError = tr("请选择资料库和自动备份目录以外的位置。", "Choose a location outside the library and automatic backup folders.")
            return
        }
        do { try snapshot.data().write(to: target, options: .atomic) }
        catch { saveError = error.localizedDescription }
    }
    var legacySuffixes: [String] {
        ["v6","v5","v4","v3","v2","v1"].filter { FileManager.default.fileExists(atPath:url.appendingPathExtension($0).path) }
    }
    func restore(_ previous: Bool = false, legacy: String? = nil) {
        guard book.timer == nil else { saveError = TimeIssue.active.localizedDescription; return }
        var source = url.appendingPathExtension(legacy ?? "bak")
        if !previous && legacy == nil {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let target = panel.url else { return }
            source = target
        }
        sheet = .backups(source)
    }
    var backups: BackupStore { BackupStore(main:url) }
    func applyBackup(_ preview:BackupPreview) {
        guard book.timer == nil else { saveError = TimeIssue.active.localizedDescription; return }
        do {
            try preview.checkSource()
            var incoming = preview.book
            if let key = incoming.timer?.checkpointKey {
                incoming.timer?.recover(checkpoint:UserDefaults.standard.object(forKey:key) as? Date,now:Date())
            }
            if commit(incoming, restoring:true) {
                start()
                if incoming.timer != nil { page = .focus; recovered = true }
                message = tr("已恢复备份", "Backup restored")
            }
        } catch { saveError = error.localizedDescription }
    }
}

@main struct ProgressBookApp: App {
    @StateObject private var store = Store()
    @AppStorage("shortcut") private var shortcut = HotKeyChoice.n
    @AppStorage("menuEnabled") private var menuEnabled = true
    var body: some Scene {
        Window(tr("进度簿", "ProgressBook"), id: "main") {
            Workspace().environmentObject(store).modifier(WorkspaceStyle()).background(WindowLayout())
                .frame(minWidth: 920, minHeight: 610)
                .onAppear { store.desktop.start(store); store.refreshRepeats(); store.sync.start(store) }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in
                    store.clock.checkpoint(store)
                }
        }
        .defaultSize(width: 1180, height: 765)
        .commands {
            PreferencesCommands()
            SidebarCommands()
            CommandGroup(replacing:.help) {
                Button(tr("新手引导…", "Welcome…")) { store.sheet = .welcome }.disabled(!store.canOpenPalette)
                Button(tr("进度簿使用手册", "ProgressBook User Guide")) {
                    if let url = Bundle.main.url(forResource:AppLanguage.english ? "Guide.en" : "Guide",withExtension:"html") { NSWorkspace.shared.open(url) }
                }
            }
            CommandMenu(tr("导航", "Navigate")) {
                Button(tr("工作台", "Dashboard")) { store.page = .dashboard }.keyboardShortcut("1").disabled(store.sheet != nil || store.locked || store.prompt != nil)
                Button(tr("今天", "Today")) { store.page = .today }.keyboardShortcut("2").disabled(store.sheet != nil || store.locked || store.prompt != nil)
                Button(tr("专注", "Focus")) { store.page = .focus }.keyboardShortcut("3").disabled(store.sheet != nil || store.locked || store.prompt != nil)
                Button(tr("日历与周计划", "Calendar & Week")) { store.page = .calendar }.keyboardShortcut("4").disabled(store.sheet != nil || store.locked || store.prompt != nil)
                Button(tr("项目总览", "Projects")) { store.page = .overview }.keyboardShortcut("5").disabled(store.sheet != nil || store.locked || store.prompt != nil)
            }
            CommandGroup(after:.undoRedo) {
                Button(tr("撤销上次资料更改", "Undo last change")) { store.undoEdit() }
                    .keyboardShortcut("z",modifiers:[.command,.option]).disabled(!store.canUndoEdit)
                Button(tr("全局搜索与操作…", "Search & actions…")) { store.sheet = .palette }
                    .keyboardShortcut("k").disabled(!store.canOpenPalette)
            }
            CommandGroup(replacing: .newItem) {
                Button(tr("新建项目", "New project")) { store.newProject() }.keyboardShortcut("n", modifiers: [.command,.shift])
                    .disabled(store.sheet != nil || store.locked)
                Button(tr("新建任务", "New task")) { if let p = store.current { store.newTask(p) } }
                    .keyboardShortcut("n").disabled(store.current == nil || store.sheet != nil)
                Divider()
                Button(tr("快速记录…", "Quick capture…")) { store.desktop.capture() }.keyboardShortcut(shortcut.equivalent).disabled(store.locked || store.sheet != nil)
                Button(tr("记录灵感", "Capture idea")) { store.sheet = .note(NotebookEntry(projectID:store.current?.id,idea:true)) }
                    .keyboardShortcut("i",modifiers:[.command,.shift]).disabled(store.locked || store.sheet != nil)
                Button(tr("备份中心…", "Backup Center…")) { store.sheet = .backups(nil) }.disabled(store.sheet != nil)
                Button(tr("导出备份…", "Export backup…")) { store.export() }.disabled(store.locked || store.sheet != nil)
                Button(tr("从备份恢复…", "Restore backup…")) { store.restore() }.disabled(store.sheet != nil)
            }
        }
        Window(tr("进度簿设置", "ProgressBook Settings"),id:"preferences") {
            PreferenceView(store:store,tools:store.desktop)
        }.windowResizability(.contentSize)
        MenuBarExtra(isInserted:$menuEnabled) {
            DesktopMenu(store:store)
        } label: {
            FocusMenuLabel(clock:store.clock,session:store.book.timer)
        }
    }
}
