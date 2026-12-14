import SwiftUI
import Carbon.HIToolbox

enum HotKeyChoice: String, CaseIterable {
    case n = "⌃⌥N", space = "⌃⌥空格", j = "⌃⌥J", off = "关闭"
    var equivalent: KeyboardShortcut? {
        if self == .off { return nil }
        let character: KeyEquivalent = self == .n ? "n" : self == .j ? "j" : .space
        return KeyboardShortcut(character,modifiers:[.control,.option])
    }
    var key: Int {
        switch self {
        case .n: return kVK_ANSI_N
        case .j: return kVK_ANSI_J
        case .space: return kVK_Space
        case .off: return 0
        }
    }
}
enum HomePage: String, CaseIterable {
    case resume = "上次打开的页面或项目", dashboard = "工作台", project = "首个项目", overview = "项目总览", today = "今天", calendar = "日历与周计划"
}
enum Appearance: String, CaseIterable {
    case system = "跟随系统", light = "浅色", dark = "深色"
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named:.aqua)
        case .dark: NSApp.appearance = NSAppearance(named:.darkAqua)
        }
    }
}

// Register only the chosen shortcut. No keyboard monitoring or accessibility access.
@MainActor final class DesktopTools: ObservableObject {
    @Published var warning: String?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var panel: NSPanel?
    private weak var store: Store?
    func start(_ store: Store) {
        self.store = store
        let defaults = UserDefaults.standard
        (Appearance(rawValue:defaults.string(forKey:"appearance") ?? "") ?? .system).apply()
        configure(HotKeyChoice(rawValue:defaults.string(forKey:"shortcut") ?? "") ?? .n)
    }
    func configure(_ choice: HotKeyChoice) {
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        warning = nil
        guard choice != .off else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                        nil,MemoryLayout<EventHotKeyID>.size,nil,&id) == noErr,
                      id.signature == 0x5052424B && id.id == 1 else { return OSStatus(eventNotHandledErr) }
                let tools = Unmanaged<DesktopTools>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { tools.capture() }
                return noErr
            },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
            if status != noErr { warning = tr("无法启用快捷键，请从菜单栏打开快速记录。", "Shortcut unavailable. Use the menu bar for quick capture."); return }
        }
        let id = EventHotKeyID(signature:0x5052424B,id:1)
        let result = RegisterEventHotKey(UInt32(choice.key),UInt32(controlKey | optionKey),id,GetApplicationEventTarget(),0,&hotKey)
        if result != noErr { warning = tr("快捷键不可用，请更换组合或使用菜单栏。", "Choose another shortcut or use the menu bar.") }
    }
    func capture() {
        guard let store else { return }
        if let panel, panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        if store.locked || store.sheet != nil || store.prompt != nil || NSApp.modalWindow != nil {
            NSApp.activate(ignoringOtherApps:true)
            NSApp.windows.first { $0.identifier?.rawValue == "main" }?.makeKeyAndOrderFront(nil)
            NSSound.beep()
            return
        }
        let previousWindow = NSApp.keyWindow ?? NSApp.mainWindow
        var style: NSWindow.StyleMask = [.titled,.fullSizeContentView]
        if !NSApp.isActive { style.insert(.nonactivatingPanel) }
        let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:480,height:220),
                            styleMask:style,backing:.buffered,defer:false)
        panel.title = tr("快速记录", "Quick capture")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView:QuickEntry(store:store) { [weak self, weak previousWindow] in
            self?.panel?.close()
            self?.panel = nil
            if NSApp.isActive, let previousWindow, previousWindow.isVisible {
                previousWindow.makeKeyAndOrderFront(nil)
            }
        })
        self.panel = panel
        panel.setContentSize(panel.contentView!.fittingSize)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }
}

struct QuickEntry: View {
    @ObservedObject var store: Store
    let close: () -> Void
    @State var title = ""
    @State var idea: Bool
    @State var project: UUID?
    @State var stage: UUID?
    @State var today = false
    @FocusState private var focused: Bool
    init(store:Store,close:@escaping () -> Void) {
        self.store = store
        self.close = close
        let p = store.current ?? store.book.active.first
        _project = State(initialValue:p?.id)
        _stage = State(initialValue:p?.plan.next?.stageID ?? p?.stages.first?.id)
        _idea = State(initialValue:p == nil)
    }
    var selected: Project? { store.book.active.first { $0.id == project } }
    var canSave: Bool {
        !title.clean.isEmpty && store.sheet == nil && store.prompt == nil && !store.locked &&
        (idea || selected?.stages.contains(where: { $0.id == stage }) == true)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label(tr("快速记录", "Quick capture"),systemImage:"square.and.pencil").font(.headline)
                Spacer()
                Picker(tr("类型", "Type"),selection:$idea) {
                    Text(tr("任务", "Task")).tag(false)
                    Text(tr("灵感", "Idea")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:132).disabled(store.book.active.isEmpty)
            }
            TextField(idea ? tr("记下一个想法", "Capture an idea") : tr("接下来要做什么？", "What’s next?"),text:$title)
                .font(.system(size:18,weight:.medium)).textFieldStyle(.plain).focused($focused)
                .onSubmit { if canSave { save() } }
            Divider()
            HStack {
                Picker(tr("项目", "Project"),selection:$project) {
                    if idea { Text(tr("不关联项目", "No project")).tag(nil as UUID?) }
                    ForEach(store.book.active) { p in Text(p.title).tag(Optional(p.id)) }
                }.labelsHidden().onChange(of:project) { _ in stage = selected?.stages.first?.id }
                if !idea, let p = selected {
                    Picker(tr("阶段", "Stage"),selection:$stage) {
                        ForEach(p.stages) { s in Text(s.title).tag(Optional(s.id)) }
                    }.labelsHidden()
                }
            }
            HStack {
                if !idea { Toggle(tr("加入今日计划", "Add to today"),isOn:$today) }
                Spacer()
                Button(tr("取消", "Cancel"),action:close).keyboardShortcut(.cancelAction)
                Button(tr("保存", "Save"),action:save).disabled(!canSave).keyboardShortcut(.defaultAction)
            }
            if store.sheet != nil || store.prompt != nil {
                Text(tr("请先完成主窗口中的编辑。", "Finish editing in the main window first.")).foregroundStyle(.orange)
            }
        }.padding(21).frame(width:480).onAppear { focused = true }
            .onChange(of:idea) { flag in
                if !flag && selected == nil { project = store.book.active.first?.id }
                focused = true
            }
    }
    func save() {
        guard canSave else { return }
        var result = store.book
        if idea {
            result.put(NotebookEntry(title:title.clean,projectID:selected?.id,idea:true))
        } else if let index = result.projects.firstIndex(where:{ $0.id == project }), let stage {
            var work = Work(title:title.clean,stageID:stage)
            if today { work.schedule(Date(),included:true) }
            result.projects[index].put(work)
        } else { return }
        if store.commit(result) {
            if idea && store.page == .notebook { store.showingIdeas = true; store.noteFilter = nil; store.query = "" }
            close()
            store.message = idea ? tr("已保存到灵感箱", "Added to Ideas") : tr("已创建任务", "Task created")
        }
    }
}

struct DesktopMenu: View {
    @ObservedObject var store: Store
    @Environment(\.openWindow) var openWindow
    var body: some View {
        let list = Activity(store.book).items.filter {
            !$0.task.done && ($0.task.planned(store.focusDay) || ($0.task.due ?? .distantFuture) <= store.focusDay)
        }
        Button(tr("快速记录…", "Quick capture…")) { store.desktop.capture() }.disabled(store.locked)
        Divider()
        Button(tr("工作台", "Dashboard")) { show(.dashboard) }
        Button(tr("专注与工时", "Focus & time")) { show(.focus) }
        if let timer = store.book.timer, let (_,work) = store.book.target(timer.taskID) {
            Text(work.title)
            Group {
                if !timer.complete(Date()) {
                    Button(timer.since == nil ? tr("继续计时", "Resume timer") : tr("暂停计时", "Pause timer")) { store.pauseOrResume() }
                }
                Button(tr("结束并记录进展…", "Finish & log progress…")) { show(.focus); store.finishFocus() }
            }.disabled(store.sheet != nil || store.prompt != nil || store.locked)
        }
        Divider()
        Text(tr("今日计划与到期 · \(list.count) 项待办", "Today & due · \(list.count) open"))
        ForEach(list.prefix(8)) { item in
            Button {
                show(.project(item.p.id),task:item.task.id)
            } label: {
                Label(item.task.title + "  ·  " + item.p.title,systemImage:item.plan.blocked(item.task) ? "pause.circle" : "circle")
            }
        }
        Button(tr("查看今天", "View today")) { show(.today) }
        Divider()
        Button(tr("打开进度簿", "Open ProgressBook")) { show(nil) }
        Button(tr("设置…", "Settings…")) { openWindow(id:"preferences"); NSApp.activate(ignoringOtherApps:true) }
        Button(tr("退出进度簿", "Quit ProgressBook")) { NSApp.terminate(nil) }
    }
    func show(_ page: Page?,task: UUID? = nil) {
        if let page, store.sheet == nil && store.prompt == nil && !store.locked {
            store.page = page; store.query = ""; store.hidden = []; store.selected = task
        }
        openWindow(id:"main")
        NSApp.activate(ignoringOtherApps:true)
    }
}

struct PreferenceView: View {
    @ObservedObject var store: Store
    @ObservedObject var tools: DesktopTools
    @AppStorage("appearance") var appearance = Appearance.system
    @AppStorage("home") var home = HomePage.dashboard
    @AppStorage("shortcut") var shortcut = HotKeyChoice.n
    @AppStorage("menuEnabled") var menu = true
    @AppStorage("restSound") var restSound = false
    @AppStorage("cadence") var cadence = BackupCadence.off
    var body: some View {
        Form {
            Section(tr("通用", "General")) {
                LabeledContent(tr("进度簿", "ProgressBook"),value:tr("版本 ", "Version ") + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                Picker(tr("外观", "Appearance"),selection:$appearance) {
                    ForEach(Appearance.allCases,id:\.self) { Text(localizedLabel($0.rawValue)).tag($0) }
                }.pickerStyle(.segmented).onChange(of:appearance) { $0.apply() }
                Picker(tr("启动时打开", "Open at launch"),selection:$home) {
                    ForEach(HomePage.allCases,id:\.self) { Text(localizedLabel($0.rawValue)).tag($0) }
                }
                Toggle(tr("在菜单栏显示进度簿", "Show in menu bar"),isOn:$menu)
            }
            DisplayOptions()
            Section(tr("快速记录", "Quick capture")) {
                Picker(tr("全局快捷键", "Global shortcut"),selection:$shortcut) {
                    ForEach(HotKeyChoice.allCases,id:\.self) { Text(localizedLabel($0.rawValue)).tag($0) }
                }.onChange(of:shortcut) { tools.configure($0) }
                if let warning = tools.warning { Text(warning).foregroundStyle(.orange) }
                Text(tr("进度簿运行时，可在其他应用中记录任务或灵感。", "Capture tasks or ideas from any app while ProgressBook runs.")).font(.callout).foregroundStyle(.secondary)
            }
            Section(tr("工作台", "Dashboard")) { CapacitySettings() }
            Section(tr("专注", "Focus")) {
                Toggle(tr("休息时播放提示音", "Play break sound"),isOn:$restSound)
                Text(tr("番茄钟结束或正计时每满 50 分钟提醒一次。", "After a Pomodoro or every 50 minutes in stopwatch mode.")).font(.callout).foregroundStyle(.secondary)
            }
            Section(tr("数据保护", "Data protection")) {
                Picker(tr("额外本地备份", "Extra local backups"),selection:$cadence) {
                    ForEach(BackupCadence.allCases,id:\.self) { Text(localizedLabel($0.rawValue)).tag($0) }
                }
                Text(tr("每个周期第一次修改前备份现有数据，历史副本由你管理。关闭后仍保留上一次保存的副本。", "Save before the first change each period. Manage older copies manually. The previous save is always kept."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Button(tr("在访达中查看数据与备份", "Show data and backups in Finder")) {
                    NSWorkspace.shared.open(store.url.deletingLastPathComponent())
                }
            }
        }.formStyle(.grouped).frame(width:460,height:565)
    }
}
struct PreferencesCommands: Commands {
    @Environment(\.openWindow) var openWindow
    var body: some Commands {
        CommandGroup(replacing:.appSettings) {
            Button(tr("设置…", "Settings…")) { openWindow(id:"preferences") }.keyboardShortcut(",")
        }
    }
}
