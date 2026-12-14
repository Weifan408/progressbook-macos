import SwiftUI

struct DisplayOptions: View {
    @AppStorage("accent") var accent = ""
    @AppStorage("density") var density = 0
    @AppStorage("bodySize") var size = 13
    @AppStorage("projectTab") var tab = 0

    var body: some View {
        Section(tr("显示与布局", "Display & layout")) {
            Picker(tr("强调色", "Accent"),selection:$accent) {
                Text(tr("跟随系统", "System")).tag("")
                ForEach(Tint.allCases,id:\.self) { tint in
                    Text(tint.name).tag(tint.rawValue)
                }
            }
            Picker(tr("显示密度", "Density"),selection:$density) {
                Text(tr("紧凑", "Compact")).tag(-1)
                Text(tr("标准", "Standard")).tag(0)
                Text(tr("宽松", "Roomy")).tag(1)
            }.pickerStyle(.segmented)
            Stepper(tr("正文字号  \(size) 磅", "Body text  \(size) pt"),value:$size,in:12...16)
            Picker(tr("默认项目视图", "Default view"),selection:$tab) {
                Text(tr("任务列表", "Tasks")).tag(0)
                Text(tr("看板", "Board")).tag(3)
                Text(tr("甘特图", "Gantt")).tag(1)
                Text(tr("版本", "Release")).tag(2)
            }
        }
    }
}

struct WorkspaceStyle: ViewModifier {
    @AppStorage("accent") var accent = ""
    @AppStorage("bodySize") var size = 13
    @AppStorage("density") var density = 0
    func body(content:Content) -> some View {
        content.font(.system(size:CGFloat(size)))
            .accentColor(Tint(rawValue:accent)?.color)
            .environment(\.defaultMinListRowHeight,CGFloat(26 + density*4))
    }
}

struct PinAction: View {
    @AppStorage("pinned") var pinned = ""
    let id: UUID
    var body: some View {
        let saved = pinned.split(separator:",").map(String.init)
        let key = id.uuidString
        Button(saved.contains(key) ? tr("取消置顶", "Unpin") : tr("置顶项目", "Pin project")) {
            pinned = (saved.contains(key) ? saved.filter { $0 != key } : saved + [key]).joined(separator:",")
        }
    }
}

struct BatchPlan: View {
    @EnvironmentObject var store: Store
    let project: Project
    @Binding var ids: Set<UUID>
    @Binding var active: Bool
    @State private var date = Date().day

    var body: some View {
        let plan = project.plan
        let visible = project.stages.filter { !store.hidden.contains($0.id) }
            .flatMap { plan.rows(in:$0.id,hidden:store.hidden,query:store.query) }
        let options = Set(visible.filter { !$0.done && !plan.summary($0) }.map(\.id))
        let chosen = ids.intersection(options)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(tr("已选 \(chosen.count) 项", "Selected: \(chosen.count)")).font(.headline)
                Button(tr("全选可见", "Select visible")) { ids = options }
                Button(tr("清空", "Clear")) { ids.removeAll() }
                Spacer()
                Button(tr("退出多选", "Exit selection")) { active = false; ids.removeAll() }
            }
            HStack {
                DatePicker(tr("计划日", "Plan date"),selection:$date,displayedComponents:.date)
                Spacer()
                Button(tr("移出计划", "Remove")) { apply(chosen,false) }.disabled(chosen.isEmpty)
                Button(tr("加入计划", "Schedule")) { apply(chosen,true) }.disabled(chosen.isEmpty).buttonStyle(.borderedProminent)
            }
        }.padding(12).background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
            .onChange(of:options) { ids.formIntersection($0) }
    }

    func apply(_ selection:Set<UUID>, _ included:Bool) {
        guard var copy = store.current, copy.id == project.id else { return }
        let count = copy.scheduleSelection(selection,on:date,included:included)
        guard count > 0 else { store.message = tr("所选任务无需调整", "No changes needed"); return }
        if store.save(copy) {
            store.message = tr("\(count) 项任务已", "\(count) tasks ") + (included ? tr("加入", "added to ") : tr("移出", "removed from ")) + date.shortDay + tr("计划", " plan")
            active = false
            ids.removeAll()
        }
    }
}

struct WindowLayout: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.frameAutosaveName.isEmpty else { return }
            window.setFrameAutosaveName("ProgressBookMain")
        }
    }
    func makeNSView(context:Context) -> Anchor { Anchor() }
    func updateNSView(_ view:Anchor,context:Context) {}
}

struct TaskFiles: View {
    @EnvironmentObject var store: Store
    let project: Project
    let task: Work
    @State private var targeted = false
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            FileLinks(files:task.files ?? [])
            if !project.archived {
                Label(tr("拖入文件或文件夹以关联", "Drop files or folders to link"),systemImage:"paperclip")
                    .font(.callout).frame(maxWidth:.infinity).padding(.vertical,10)
                    .background(Color.accentColor.opacity(targeted ? 0.18 : 0.04))
                    .overlay(RoundedRectangle(cornerRadius:7).stroke(Color.accentColor.opacity(0.55),style:StrokeStyle(lineWidth:1,dash:[4])))
                    .dropDestination(for:URL.self) { urls,_ in
                        guard store.sheet == nil, let current = store.owner, current.id == project.id,
                              !current.archived, var work = store.focused, work.id == task.id else { return false }
                        var paths = work.files ?? []
                        let count = paths.count
                        for url in urls where url.isFileURL && !paths.contains(url.path) { paths.append(url.path) }
                        guard paths.count > count else { return false }
                        work.files = paths
                        store.saveTask(work,in:current)
                        return store.saveError == nil
                    } isTargeted: { targeted = $0 }
            }
        }
    }
}

struct QuickLog: View {
    @EnvironmentObject var store: Store
    let project: Project
    let task: Work
    @State private var note = ""
    var body: some View {
        HStack {
            TextField(tr("写一条进展，保留当前进度", "Add a note without changing progress"),text:Binding(get:{ note },set:{ value in
                note = value
                store.logDrafts[task.id] = value.isEmpty ? nil : value
            })).onSubmit { submit() }
                .onAppear { note = store.logDrafts[task.id] ?? "" }
            Button(tr("记下", "Log")) { submit() }.disabled(note.clean.isEmpty)
        }
    }
    func submit() {
        guard !note.clean.isEmpty, var work = store.focused, work.id == task.id,
              let current = store.owner, current.id == project.id, !current.archived,
              !current.plan.summary(work) else { return }
        work.record(work.percent,note,next:work.next,block:work.history.last?.block ?? "")
        store.saveTask(work,in:current)
        if store.saveError == nil { note = ""; store.logDrafts[task.id] = nil; store.message = tr("已写入工作日志", "Added to journal") }
    }
}
