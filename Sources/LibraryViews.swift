import SwiftUI

struct TemplateEditor: View {
    @EnvironmentObject var store: Store
    let project: Project
    @State private var name = ""
    var body: some View {
        SheetLayout(title:tr("存为项目模板", "Save as project template"),valid:!name.clean.isEmpty,action:{
            var copy = store.book
            do {
                try copy.saveTemplate(project,name:name)
                if store.commit(copy) { store.message = tr("已存为模板，新建项目时可直接使用", "Template saved for new projects") }
            } catch { store.saveError = error.localizedDescription }
        }) {
            TextField(tr("模板名称", "Template name"),text:$name).controlSize(.large)
            Text(tr("\(project.stages.count) 个阶段 · \(project.tasks.count) 项任务 · \(project.versions.count) 个版本", "Stages: \(project.stages.count) · Tasks: \(project.tasks.count) · Releases: \(project.versions.count)"))
            Text(tr("保留任务说明、标签、估时、层级和前置关系。清除进度、工时、排期和重复规则。里程碑日期设为新项目创建当天。", "Keeps descriptions, tags, estimates, hierarchy and prerequisites. Clears progress, time, schedules and recurrence. Milestones default to the creation date."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.onAppear { name = project.title + tr(" 模板", " Templates") }
    }
}

struct LabelField: View {
    @EnvironmentObject var store: Store
    @Binding var text: String
    var body: some View {
        let choices = store.book.tagNames
        HStack {
            Text(tr("标签", "Tags"))
            TextField(tr("如 程序开发，Bug，待验证", "e.g. Code, Bug, Review"),text:$text)
            if !choices.isEmpty {
                Menu(tr("已有标签", "Existing tags")) {
                    ForEach(choices,id:\.self) { tag in
                        let selected = Work.parsedTags(text).contains { $0.lowercased() == tag.lowercased() }
                        Button {
                            var list = Work.parsedTags(text)
                            if selected { list.removeAll { $0.lowercased() == tag.lowercased() } }
                            else { list.append(tag) }
                            text = list.joined(separator:"，")
                        } label: {
                            if selected { Label(tag,systemImage:"checkmark") } else { Text(tag) }
                        }
                    }
                }.fixedSize()
            }
        }
    }
}

struct RepeatField: View {
    @Binding var task: Work
    var choice: Binding<RepeatKind?> {
        Binding(get:{ task.recurrence?.kind },set:{ value in
            let date = max(Date().day,task.start?.day ?? .distantPast,task.due?.day ?? .distantPast)
            task.recurrence = value.map { RepeatRule(kind:$0,start:date,weekdays:[date.weekdayIndex]) }
        })
    }
    var body: some View {
        Picker(tr("重复", "Repeat"),selection:choice) {
            Text(tr("不重复", "Never")).tag(nil as RepeatKind?)
            ForEach(RepeatKind.allCases,id:\.self) { kind in Text(localizedLabel(kind.rawValue)).tag(Optional(kind)) }
        }
        if let rule = task.recurrence {
            DatePicker(tr("本次计划和截止日", "Plan and due date"),selection:Binding(get:{ rule.last },set:{ date in
                var days = rule.weekdays
                if rule.kind == .weekdays && !days.contains(date.weekdayIndex) {
                    days.append(date.weekdayIndex)
                }
                task.recurrence = RepeatRule(kind:rule.kind,start:date,weekdays:days)
            }),displayedComponents:.date).environment(\.locale,AppLanguage.locale)
            if rule.kind == .weekdays {
                HStack {
                    Text(tr("后续每周", "Repeat on"))
                    ForEach(0..<7,id:\.self) { index in
                        Toggle([tr("一", "Mon"),tr("二", "Tue"),tr("三", "Wed"),tr("四", "Thu"),tr("五", "Fri"),tr("六", "Sat"),tr("日", "Sun")][index],isOn:Binding(get:{
                            rule.weekdays.contains(index)
                        },set:{ on in
                            var copy = rule
                            if on { copy.weekdays.append(index) }
                            else { copy.weekdays.removeAll { $0 == index } }
                            task.recurrence = copy
                        })).toggleStyle(.button)
                    }
                }
            }
            if rule.valid {
                let count = rule.dueDates(through:Date()).count
                if count > 0 {
                    Label(tr("保存时将额外补建 \(count) 项任务，最多回补近 365 天。", "Saving adds \(count) tasks for up to 365 past days."),systemImage:"exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.callout).fixedSize(horizontal:false,vertical:true)
                } else {
                    Text(tr("下次 ", "Next ") + rule.next.shortDay + tr(" · 到期自动新建任务，每次单独记录进度。", " · Each occurrence gets its own task and progress."))
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
}

struct TagPage: View {
    @EnvironmentObject var store: Store
    @State private var tab = 0
    @State private var query = ""
    @State private var onlyOpen = false
    var body: some View {
        let tags = store.book.tagNames
        let selected = tags.first(where:{ $0.lowercased() == store.tagFilter?.lowercased() })
        let matches = store.book.active.flatMap { p -> [AgendaItem] in
            let plan = p.plan
            return p.tasks.compactMap { task -> AgendaItem? in
                if tab == 0 {
                    if let selected {
                        guard task.tags.contains(where:{ $0.lowercased() == selected.lowercased() }) else { return nil }
                    } else if task.tags.isEmpty { return nil }
                    if onlyOpen && plan.percent(task) == 100 { return nil }
                } else if task.recurrence == nil { return nil }
                let item = AgendaItem(p:p,plan:plan,task:task)
                return item.matches(query) ? item : nil
            }
        }.sorted { ($0.task.recurrence?.next ?? .distantFuture) < ($1.task.recurrence?.next ?? .distantFuture) }
        PageBody {
            HStack {
                Text(tr("标签与重复", "Tags & repeats")).font(.largeTitle.bold())
                Spacer()
                Picker(tr("内容", "Content"),selection:$tab) {
                    Text(tr("标签", "Tags")).tag(0)
                    Text(tr("重复任务", "Recurring tasks")).tag(1)
                    Text(tr("项目模板", "Template")).tag(2)
                }.pickerStyle(.segmented).labelsHidden().frame(width:245)
            }
            if tab == 2 { TemplateList() }
            else {
                HStack {
                    if tab == 0 {
                        Picker(tr("筛选标签", "Filter tags"),selection:Binding(get:{selected},set:{store.tagFilter = $0})) {
                            Text(tr("全部标签", "All tags")).tag(nil as String?)
                            ForEach(tags,id:\.self) { name in Text("#"+name).tag(Optional(name)) }
                        }.labelsHidden().frame(maxWidth:165)
                        Toggle(tr("只看未完成", "Open only"),isOn:$onlyOpen)
                    }
                    Spacer()
                    TextField(tr("搜索任务或项目", "Search tasks or projects"),text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:190)
                }
                if tab == 0 && !tags.isEmpty {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack {
                            ForEach(tags,id:\.self) { tag in
                                Button("#" + tag) { store.tagFilter = selected == tag ? nil : tag }
                                    .buttonStyle(.bordered).tint(selected == tag ? Color.accentColor : .secondary)
                            }
                        }.padding(.bottom,3)
                    }
                }
                if tab == 1 {
                    Text(tr("只显示每组最新的任务。点编辑可更改规则或选择「不重复」，此前生成的记录会保留。", "Only the latest occurrence is shown. Edit the rule or select Never to stop. Earlier tasks remain."))
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                if matches.isEmpty {
                    Empty(icon:tab == 0 ? "tag" : "repeat",title:tr("暂无匹配任务", "No matching tasks"),text:tr("新建或编辑任务时，可以添加标签和设置重复。", "Add tags and recurrence when creating or editing tasks."))
                } else {
                    Text(tr("共 \(matches.count) 项", "Total: \(matches.count)")).foregroundStyle(.secondary)
                    LazyVStack(spacing:12) {
                        ForEach(matches) { item in
                            HStack(spacing:12) {
                                Button { store.openDeskTask(item) } label: {
                                    HStack(spacing:12) {
                                        ProjectMark(p:item.p,size:32)
                                        VStack(alignment:.leading,spacing:6) {
                                            Text(item.task.title).font(.headline).lineLimit(2)
                                            Text(item.p.title + " / " + item.p.stage(item.task.stageID)).foregroundStyle(.secondary).lineLimit(1)
                                            if tab == 1, let rule = item.task.recurrence {
                                                Label(rule.label + tr(" · 下次 ", " · Next ") + rule.next.shortDay,systemImage:"repeat").foregroundStyle(.secondary)
                                            } else {
                                                Text(item.task.tags.map { "#"+$0 }.joined(separator:"   ")).foregroundStyle(item.p.tint.color)
                                            }
                                        }
                                        Spacer()
                                        Text("\(item.plan.percent(item.task))%").monospacedDigit().foregroundStyle(.secondary)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Button(tr("编辑", "Edit ")) { store.sheet = .task(item.p,item.task) }
                            }
                            Divider()
                        }
                    }
                }
            }
        }
    }
}

private struct TemplateList: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Text(tr("通过项目菜单「存为项目模板」保存自己的流程。新项目保留任务结构，从零进度开始。", "Choose Save as project template in the project menu to reuse the structure with progress reset."))
            .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        ForEach(Project.presets + store.book.templates) { model in
            HStack(alignment:.top,spacing:14) {
                ProjectMark(p:model,size:38)
                VStack(alignment:.leading,spacing:7) {
                    Text(model.title).font(.headline)
                    Text(tr("\(model.stages.count) 个阶段 · \(model.tasks.count) 项任务", "Stages: \(model.stages.count) · Tasks: \(model.tasks.count)")).foregroundStyle(.secondary)
                    Text(model.stages.map(\.title).joined(separator:" → ")).font(.callout).lineLimit(4)
                }
                Spacer()
                if store.book.templates.contains(where:{ $0.id == model.id }) {
                    Button {
                        store.prompt = Prompt(title:tr("删除模板「", "Delete template “")+model.title+tr("」？", "”?"),body:tr("已创建的项目不受影响。", "Existing projects are unaffected."),action:tr("删除模板", "Delete template")) {
                            var next = store.book
                            next.userTemplates?.removeAll { $0.id == model.id }
                            store.commit(next)
                        }
                    } label: { Image(systemName:"trash") }.help(tr("删除模板", "Delete template"))
                }
                Button(tr("使用模板", "Use template")) { store.sheet = .instantiate(model) }
            }.padding(.vertical,6)
            Divider()
        }
    }
}

struct TrashPage: View {
    @EnvironmentObject var store: Store
    @State private var query = ""
    var body: some View {
        let list = store.book.trash.filter { query.clean.isEmpty || ($0.title+" "+$0.detail+" "+$0.kind).localizedCaseInsensitiveContains(query.clean) }
        PageBody {
            HStack {
                Text(tr("回收站", "Trash")).font(.largeTitle.bold())
                Spacer()
                TextField(tr("搜索已删除的内容", "Search deleted items"),text:$query).textFieldStyle(.roundedBorder).frame(width:205)
            }
            Text(tr("删除的项目、任务、笔记和灵感保存在本机，随备份导出，不会自动清空。", "Deleted projects, tasks, notes and ideas stay on this Mac and in backups until removed manually.")).foregroundStyle(.secondary)
            if list.isEmpty {
                Empty(icon:"trash",title:query.clean.isEmpty ? tr("回收站为空", "Trash is empty") : tr("没有匹配的内容", "No matches"),text:"")
            }
            LazyVStack(alignment:.leading,spacing:14) {
                ForEach(list) { item in
                    HStack(spacing:12) {
                        VStack(alignment:.leading,spacing:5) {
                            Text(item.title).font(.headline).lineLimit(2)
                            Text(item.kind + " · " + item.date.shortDay + " " + item.date.clock).font(.callout).foregroundStyle(.secondary)
                            if !item.detail.clean.isEmpty { Text(item.detail).lineLimit(2).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Button(tr("恢复", "Restore")) { store.recoverItem(item) }
                        Button(tr("彻底删除", "Delete forever"),role:.destructive) { store.purgeItem(item) }
                    }.padding(.vertical,5)
                    Divider()
                }
            }
        }
    }
}
