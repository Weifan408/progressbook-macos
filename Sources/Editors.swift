import SwiftUI

struct EditorView: View {
    @EnvironmentObject var store: Store
    let editor: Editor
    var body: some View {
        switch editor {
        case .welcome: WelcomeView()
        case .syncRules(let link): SyncRulesSheet(link:link)
        case .backups(let source): BackupCenter(initial:source)
        case .palette: QuickFind()
        case .history(let log): HistoryHit(log:log)
        case .instantiate(let p): ProjectEditor(p:p.blueprint(named:""),template:p.id)
        case .template(let p): TemplateEditor(project:p)
        case .report(let report): ReportEditor(report:report)
        case .manual(let id): ManualTimeEditor(choice:id)
        case .hold(let p,let w): HoldEditor(p:p,task:w)
        case .note(let n): NoteEditor(note:n)
        case .release(let p,let version): ReleaseEditor(p:p,version:version)
        case .schedule(let date): ScheduleEditor(date:date)
        case .project(let p): ProjectEditor(p: p)
        case .stage(let p,let s): StageEditor(p: p,stage: s)
        case .task(let p,let w): TaskEditor(p: p,task: w)
        case .update(let p,let w): UpdateEditor(p: p,task: w)
        }
    }
}
struct SheetLayout<Fields: View>: View {
    @EnvironmentObject var store: Store
    let title: String
    let valid: Bool
    let action: () -> Void
    @ViewBuilder var fields: () -> Fields
    var body: some View {
        VStack(alignment: .leading,spacing: 17) {
            Text(title).font(.title2.bold()).lineLimit(2)
            ViewThatFits(in:.vertical) {
                VStack(alignment:.leading,spacing:17) { fields() }.fixedSize(horizontal:false,vertical:true)
                ScrollView { VStack(alignment:.leading,spacing:17) { fields() }.padding(4) }.frame(height:360)
            }.frame(maxHeight: 510).fixedSize(horizontal:false,vertical:true)
            if let error = store.saveError {
                Text(error).foregroundStyle(.red).lineLimit(3)
            }
            HStack {
                Spacer()
                Button(tr("取消", "Cancel")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(tr("保存", "Save"),action: action).keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }.padding(24).frame(width: 470).textFieldStyle(.roundedBorder)
            .interactiveDismissDisabled()
    }
}
struct DueField: View {
    let label: String
    @Binding var due: Date?
    var body: some View {
        HStack {
            Toggle(label,isOn: Binding(get: { due != nil }, set: { due = $0 ? Date().day : nil }))
            Spacer()
            DatePicker(label,selection: Binding(get: { due ?? Date().day },set: { due = $0.day }),
                       displayedComponents: .date).labelsHidden().disabled(due == nil).environment(\.locale,AppLanguage.locale)
        }
    }
}
struct Memo: View {
    let label: String
    @Binding var text: String
    var body: some View {
        VStack(alignment: .leading,spacing: 7) {
            Text(label).font(.headline)
            TextEditor(text: $text).frame(height: 62).padding(5)
                .background(Color(nsColor: .textBackgroundColor),in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
        }
    }
}
struct ProjectEditor: View {
    @EnvironmentObject var store: Store
    @State var p: Project
    @State var template: UUID? = nil
    var adding: Bool { !store.book.projects.contains { $0.id == p.id } }
    var body: some View {
        SheetLayout(title: adding ? tr("新建项目", "New project") : tr("编辑项目", "Edit project"),valid: !p.title.clean.isEmpty && !p.stages[0].title.clean.isEmpty,action: {
            p.title = p.title.clean; p.stages[0].title = p.stages[0].title.clean
            if store.save(p) { store.page = .project(p.id) }
        }) {
            TextField(tr("项目名称", "Project name"),text: $p.title).controlSize(.large)
            if adding {
                Picker(tr("项目模板", "Template"),selection:$template) {
                    Text(tr("空白项目", "Blank project")).tag(nil as UUID?)
                    ForEach(Project.presets + store.book.templates) { model in
                        Text(model.title).tag(Optional(model.id))
                    }
                }.onChange(of:template) { choice in
                    let goal = p.goal, due = p.due, title = p.title
                    if let model = (Project.presets + store.book.templates).first(where:{ $0.id == choice }) {
                        p = model.blueprint(named:title)
                    } else { p = Project(title:title) }
                    p.goal = goal; p.due = due
                }
                if template != nil {
                    Text(tr("\(p.stages.count) 个阶段 · \(p.tasks.count) 项任务\n", "Stages: \(p.stages.count) · Tasks: \(p.tasks.count)\n") + p.stages.map(\.title).joined(separator:" → "))
                        .font(.callout).foregroundStyle(.secondary).lineLimit(4).fixedSize(horizontal:false,vertical:true)
                    if p.tasks.contains(where:{ $0.milestone }) {
                        Text(tr("里程碑暂设为今天，创建后可调整日期。", "Milestones default to today. Adjust dates after creation.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Memo(label: tr("项目目标", "Project goal"), text: $p.goal)
            if adding { LabeledContent(tr("首个阶段", "First stage")) { TextField(tr("阶段名称", "Stage name"),text: $p.stages[0].title) } }
            HStack(spacing:5) {
                Text(tr("项目图标", "Icon"))
                Spacer()
                ForEach(ProjectSymbol.allCases,id:\.self) { icon in
                    Button { p.icon = icon } label: {
                        Image(systemName:icon.rawValue).font(.system(size:14,weight:.medium))
                            .frame(width:25,height:28)
                            .foregroundStyle(p.symbol == icon ? Color.white : .secondary)
                            .background(p.symbol == icon ? p.tint.color : Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:6))
                    }.buttonStyle(.plain).help(icon.title).accessibilityLabel(icon.title)
                }
            }
            HStack {
                Text(tr("项目颜色", "Color"))
                Spacer()
                ForEach(Tint.allCases,id: \.self) { tint in
                    Button { p.tint = tint } label: {
                        Circle().fill(tint.color).frame(width: 24,height: 24).overlay {
                            if p.tint == tint { Image(systemName: "checkmark").foregroundStyle(.white).bold() }
                        }
                    }.buttonStyle(.plain).help(tint.name).accessibilityLabel(tint.name)
                }
            }
            DueField(label: tr("目标日期", "Target date"),due: $p.due)
        }
    }
}
struct StageEditor: View {
    @EnvironmentObject var store: Store
    let p: Project
    @State var stage: Stage
    var index: Int? { p.stages.firstIndex { $0.id == stage.id } }
    var body: some View {
        SheetLayout(title: index == nil ? tr("添加阶段", "Add stage") : tr("编辑阶段", "Edit stage"),valid: !stage.title.clean.isEmpty,action: {
            var copy = p
            stage.title = stage.title.clean
            if let index { copy.stages[index] = stage } else { copy.stages.append(stage) }
            if store.save(copy) { store.query = "" }
        }) {
            TextField(tr("阶段名称", "Stage name"),text: $stage.title).controlSize(.large)
            DueField(label: tr("阶段目标日期", "Stage target"),due: $stage.due)
        }
    }
}
struct TaskEditor: View {
    @EnvironmentObject var store: Store
    let p: Project
    @State var task: Work
    @State private var estimate: String
    @State private var labels: String
    init(p:Project,task:Work) {
        self.p = p
        _task = State(initialValue:task)
        _estimate = State(initialValue:task.estimateMinutes.map(String.init) ?? "")
        _labels = State(initialValue:task.tags.joined(separator:"，"))
    }
    var adding: Bool { !p.tasks.contains { $0.id == task.id } }
    var summary: Bool { p.tasks.contains { $0.parentID == task.id } }
    var error: String? {
        if !estimate.clean.isEmpty && !(1...999999).contains(Int(estimate.clean) ?? 0) {
            return tr("预计用时请填写 1 至 999999 的整数分钟，或留空。", "Enter 1–999999 whole minutes or leave blank.")
        }
        if let rule = task.recurrence, !rule.valid { return tr("请至少选择一个重复日。", "Select at least one day.") }
        var copy = p
        copy.put(task)
        do { try copy.validatePlan(); return nil }
        catch { return error.localizedDescription }
    }
    var milestone: Binding<Bool> {
        Binding(get: { task.milestone }, set: { flag in
            task.isMilestone = flag
            if flag {
                task.due = task.due ?? task.start ?? Date().day
                task.start = nil
            }
        })
    }
    var parents: [Work] {
        let excluded = p.descendants(of: task.id)
        return p.tasks.filter { w in
            w.stageID == task.stageID && !w.milestone && w.recurrence == nil && w.id != task.id && !excluded.contains(w.id)
        }
    }
    var body: some View {
        SheetLayout(title: (adding ? tr("新建", "New ") : tr("编辑", "Edit ")) + (task.milestone ? tr("里程碑", "Milestone") : tr("任务", "Task")),
                    valid: !task.title.clean.isEmpty && error == nil,action: {
            task.title = task.title.clean
            task.estimateMinutes = Int(estimate.clean)
            task.labels = Work.parsedTags(labels)
            if let rule = task.recurrence, rule != p.tasks.first(where:{ $0.id == task.id })?.recurrence {
                if let old = p.tasks.first(where:{ $0.id == task.id })?.recurrence, old.last.day != rule.last.day {
                    task.schedule(old.last,included:false)
                }
                task.due = rule.last.day
                if let start = task.start, start > rule.last.day { task.start = rule.last.day }
                task.schedule(rule.last,included:true)
            }
            if adding { store.query = "" }
            store.saveTask(task,in: p)
        }) {
            TextField(task.milestone ? tr("里程碑名称", "Milestone name") : tr("任务名称", "Task name"),text: $task.title).controlSize(.large)
            VStack(spacing: 12) {
                LabelField(text:$labels)
                Picker(tr("所属阶段", "Stage"),selection: $task.stageID) {
                    ForEach(p.stages) { s in Text(s.title).tag(s.id) }
                }.onChange(of: task.stageID) { _ in task.parentID = nil }
                Picker(tr("上级任务", "Parent"),selection: $task.parentID) {
                    Text(tr("无（顶层任务）", "None (top level)")).tag(nil as UUID?)
                    ForEach(parents) { w in Text(w.title).tag(Optional(w.id)) }
                }
                if !summary && !p.versions.isEmpty {
                    Picker(tr("所属版本", "Release"),selection:$task.releaseID) {
                        Text(tr("未分配", "Unassigned")).tag(nil as UUID?)
                        ForEach(p.versions) { v in Text(v.name).tag(Optional(v.id)) }
                    }
                }
                Picker(tr("优先级", "Priority"),selection: $task.priority) {
                    ForEach(Priority.allCases,id: \.self) { v in Text(localizedLabel(v.rawValue)).tag(v) }
                }.pickerStyle(.segmented)
                if summary {
                    Text(tr("进度和工作量由子任务汇总。更换阶段会同时移动子任务。", "Subtasks determine progress and effort. They move with the parent."))
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    HStack {
                        Stepper(tr("工作量  \(task.points) 点", "Effort  \(task.points) pts"),value: Binding(get: { task.points },set: { task.effort = $0 }),in: 1...100)
                            .fixedSize().help(tr("点数越大，对项目总进度的影响越大", "More points give this task more weight."))
                        Spacer()
                        Toggle(tr("里程碑", "Milestone"),isOn: milestone).disabled(task.recurrence != nil)
                    }
                    HStack {
                        Text(tr("预计用时", "Estimate"))
                        TextField(tr("可留空", "Optional"),text:$estimate).frame(width:90)
                        Text(tr("分钟", "min"))
                        Spacer()
                        Text(tr("实际 ", "Actual ") + durationText(task.spent)).foregroundStyle(.secondary)
                    }
                }
                if task.milestone {
                    DatePicker(tr("里程碑日期", "Milestone date"),selection: Binding(get: { task.due ?? Date().day }, set: { task.due = $0.day }),
                               displayedComponents: .date).environment(\.locale,AppLanguage.locale)
                } else {
                    DueField(label: tr("计划开始", "Planned start"),due: $task.start)
                    if !summary { RepeatField(task:$task) }
                    if task.recurrence == nil { DueField(label: tr("截止日期", "Due date"),due: $task.due) }
                }
                HStack {
                    Text(tr("前置任务", "Prerequisites"))
                    Spacer()
                    Menu {
                        Button(tr("清空选择", "Clear selection")) { task.dependencies = [] }
                        Divider()
                        ForEach(p.tasks.filter { $0.id != task.id }) { w in
                            Button {
                                var links = task.links
                                if links.contains(w.id) { links.removeAll { $0 == w.id } }
                                else { links.append(w.id) }
                                task.dependencies = links
                            } label: {
                                let name = p.stage(w.stageID) + " / " + w.title
                                if task.links.contains(w.id) { Label(name,systemImage: "checkmark") }
                                else { Text(name) }
                            }
                        }
                    } label: {
                        let names = p.tasks.filter { task.links.contains($0.id) }.map(\.title)
                        Text(names.isEmpty ? tr("无", "None") : names.joined(separator: tr("、", ", "))).lineLimit(1)
                    }.frame(width: 300).disabled(p.tasks.allSatisfy { $0.id == task.id })
                }
            }
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
            else if let id = task.parentID, let parent = p.tasks.first(where: { $0.id == id }),
                    !p.tasks.contains(where: { $0.parentID == id }), parent.percent > 0 {
                Text(tr("上级任务原有的 \(parent.percent)% 进度会保留在历史中。保存后，进度改为按子任务汇总。", "The parent’s \(parent.percent)% progress stays in history. After saving, subtasks determine progress."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            FileField(files:$task.files)
            Memo(label: tr("任务说明", "Description"),text: $task.detail)
        }
    }
}
struct UpdateEditor: View {
    @EnvironmentObject var store: Store
    let p: Project
    let task: Work
    @State private var files: [String]?
    @State private var percent: Double
    @State private var note = ""
    @State private var next: String
    @State private var block: String
    init(p: Project,task: Work) {
        self.p = p; self.task = task
        _percent = State(initialValue: Double(task.percent))
        _next = State(initialValue: task.next)
        _block = State(initialValue: task.history.last?.block ?? "")
    }
    var waiting: Bool { !p.plan.waiting(task).isEmpty && !task.done }
    var changed: Bool {
        if waiting && Int(percent) > task.percent { return false }
        return !(files ?? []).isEmpty || Int(percent) != task.percent || !note.clean.isEmpty || next.clean != task.next || block.clean != (task.history.last?.block ?? "")
    }
    var body: some View {
        SheetLayout(title: tr("记录进展 · ", "Log progress · ") + task.title,valid: changed,action: {
            var copy = task
            copy.record(Int(percent),note,next: next,block: block)
            copy.history[copy.history.count-1].files = files
            store.saveTask(copy,in: p)
        }) {
            if store.page == .focus && task.spent > 0 {
                Label(tr("工时已保存，取消填写进展也会保留。", "Time saved. Canceling this update keeps the time entry."),systemImage:"checkmark.circle").foregroundStyle(.green)
            }
            HStack {
                Text(tr("完成进度", "Progress")).font(.headline)
                Spacer()
                Text("\(task.percent)% → \(Int(percent))%").font(.title3.monospacedDigit()).foregroundStyle(p.tint.color)
            }
            HStack {
                Slider(value: $percent,in: 0...100,step: 1).tint(p.tint.color)
                Stepper(tr("调整百分比", "Adjust percentage"),value: $percent,in: 0...100).labelsHidden()
                Button(tr("完成", "Done")) { percent = 100 }
            }
            .disabled(waiting)
            if waiting { Text(tr("等待前置任务完成，仍可填写工作记录。", "Waiting for prerequisites. You can still log work.")).foregroundStyle(.orange) }
            FileField(files:$files)
            Memo(label: tr("这次做了什么？", "What did you do?"),text: $note)
            if percent < 100 {
                TextField(tr("下一步要做什么？", "What’s next?"),text: $next,axis: .vertical).lineLimit(1...3)
                TextField(tr("遇到的阻碍（清空表示已解决）", "Blocker (clear when resolved)"),text: $block,axis: .vertical).lineLimit(1...3)
            }
            Text(tr("保存后会同步写入工作日志。", "Saving also updates the journal.")).foregroundStyle(.secondary).font(.callout)
        }
    }
}
