import SwiftUI

struct NotebookView: View {
    @EnvironmentObject var store: Store
    var ideas: Bool { store.showingIdeas }
    var entries: [NotebookEntry] {
        store.book.entries.filter { note in
            note.idea == ideas && (store.noteFilter == nil || note.projectID == store.noteFilter) &&
            (store.query.clean.isEmpty || [note.title,note.body].contains { $0.localizedCaseInsensitiveContains(store.query.clean) })
        }
    }
    var body: some View {
        PageBody {
            HStack {
                Text(tr("笔记与灵感", "Notes & ideas")).font(.largeTitle.bold())
                Spacer()
                Button {
                    store.sheet = .note(NotebookEntry(projectID:store.noteFilter,idea:ideas))
                } label: {
                    Label(ideas ? tr("记灵感", "Add idea") : tr("写笔记", "New note"),systemImage:"square.and.pencil")
                }.buttonStyle(.borderedProminent)
            }
            HStack {
                Picker(tr("类型", "Type"),selection:$store.showingIdeas) {
                    Text(tr("开发笔记", "Dev notes")).tag(false)
                    Text(tr("灵感箱", "Ideas")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:165)
                Spacer()
                ProjectFilter(choice:$store.noteFilter)
            }
            if entries.isEmpty {
                Empty(icon:ideas ? "lightbulb" : "note.text",title:store.query.isEmpty ? (ideas ? tr("灵感箱是空的", "No ideas yet") : tr("还没有笔记", "No notes yet")) : tr("没有匹配的内容", "No matches"),
                      text:ideas ? tr("在应用中按 ⇧⌘I 随时记下想法，稍后转成项目任务。", "Press ⇧⌘I in the app to capture an idea and turn it into a task later.") : tr("记录技术方案、设计决策和需要回看的细节。", "Record design decisions, technical plans and details to revisit."))
            }
            ForEach(entries) { note in
                NoteCard(note:note)
            }
        }
    }
}
struct NoteCard: View {
    @EnvironmentObject var store: Store
    let note: NotebookEntry
    var body: some View {
        let project = store.book.projects.first { $0.id == note.projectID }
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Image(systemName:note.idea ? "lightbulb.fill" : "doc.text")
                    .foregroundStyle(note.idea ? Color.orange : project?.tint.color ?? Color.accentColor)
                Text(note.title).font(.title3.bold()).lineLimit(2)
                Spacer()
                Button { store.sheet = .note(note) } label: { Image(systemName:"pencil") }.help(tr("编辑", "Edit "))
                Menu {
                    Button(tr("删除…", "Delete…"),role:.destructive) {
                        store.prompt = Prompt(title:tr("删除「", "Delete “") + note.title + tr("」？", "”?"),body:tr("可从回收站恢复这条记录。已创建的任务会保留。", "Restore this entry from Trash. Created tasks will remain."),action:tr("移到回收站", "Move to Trash")) {
                            var book = store.book
                            book.trashNote(note.id)
                            if store.commit(book) { store.message = tr("已移到回收站", "Moved to Trash") }
                        }
                    }
                } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
            }
            if !note.body.isEmpty {
                Text(note.body).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Text(project?.title ?? tr("未关联项目", "Unlinked")).foregroundStyle(project?.tint.color ?? .secondary).lineLimit(1)
                Text(note.edited.shortDay + " " + note.edited.clock).foregroundStyle(.secondary)
                Spacer()
                if note.idea {
                    Menu(tr("转为任务", "Make task")) {
                        ForEach(store.book.active) { p in
                            Button(p.title + " / " + p.stages[0].title) {
                                var book = store.book
                                if let id = book.turnIntoTask(note,in:p.id), store.commit(book) {
                                    store.page = .project(p.id)
                                    store.selected = id
                                }
                            }
                        }
                    }.fixedSize().disabled(store.book.active.isEmpty).help(tr("新建任务，同时将灵感保留为项目笔记", "Create a task and keep the idea as a project note"))
                }
            }.font(.callout)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.secondary.opacity(0.065),in:RoundedRectangle(cornerRadius:11))
    }
}

struct NoteEditor: View {
    @EnvironmentObject var store: Store
    @State var note: NotebookEntry
    var body: some View {
        SheetLayout(title:note.idea ? tr("记录灵感", "Capture idea") : tr("开发笔记", "Dev notes"),valid:!note.title.clean.isEmpty,action:{
            note.title = note.title.clean
            note.edited = .now
            var book = store.book
            book.put(note)
            if store.commit(book) && store.page == .notebook { store.noteFilter = note.projectID; store.showingIdeas = note.idea; store.query = "" }
        }) {
            TextField(tr("标题", "Title"),text:$note.title).controlSize(.large)
            Picker(tr("关联项目", "Link project"),selection:$note.projectID) {
                Text(tr("暂不关联", "None yet")).tag(nil as UUID?)
                ForEach(store.book.projects) { p in Text(p.title).tag(Optional(p.id)) }
            }
            TextEditor(text:$note.body).padding(8).frame(height:225)
                .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary))
        }
    }
}

struct ReleaseList: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            if p.versions.isEmpty {
                Empty(icon:"tag",title:tr("规划第一个版本", "Plan your first release"),text:tr("设置版本目标，勾选要交付的任务。进度会随任务自动更新。", "Set a goal and select tasks. Progress updates automatically."))
                Button(tr("新建版本", "New release")) { store.sheet = .release(p,Release()) }.buttonStyle(.borderedProminent)
            }
            ForEach(p.versions) { v in
                let scope = p.scope(v,plan:plan)
                let textMatch = store.query.clean.isEmpty || [v.name,v.goal].contains { $0.localizedCaseInsensitiveContains(store.query.clean) }
                let matches = scope.filter { textMatch || $0.matches(store.query) }
                if textMatch || !matches.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        HStack {
                            Label(v.name,systemImage:"tag.fill").font(.title3.bold()).foregroundStyle(p.tint.color)
                            Spacer()
                            if let date = v.shipped { Text(date.shortDay + tr(" 已发布", " Released")).foregroundStyle(.green) }
                            else if let date = v.due { Text(date.shortDay + tr(" 计划发布", " Planned release")).foregroundStyle(.secondary) }
                            Button(tr("编辑", "Edit ")) { store.sheet = .release(p,v) }
                            Menu {
                                Button(tr("删除版本…", "Delete release…"),role:.destructive) {
                                    store.prompt = Prompt(title:tr("删除版本「", "Delete release “") + v.name + tr("」？", "”?"),body:tr("解除版本归属，任务和日志都会保留。", "Tasks and logs stay when the release is removed."),action:tr("删除", "Delete")) {
                                        var copy = p
                                        copy.removeVersion(v.id)
                                        store.save(copy)
                                    }
                                }
                            } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                        }
                        if !v.goal.isEmpty { Text(v.goal).foregroundStyle(.secondary).textSelection(.enabled) }
                        HStack {
                            Text(tr("完成 \(scope.completed)/\(scope.count) 项", "Done \(scope.completed)/\(scope.count)"))
                            Meter(percent:scope.progress,color:p.tint.color)
                            Text("\(scope.progress)%").monospacedDigit()
                        }.font(.callout)
                        ForEach(matches) { w in TaskRow(p:p,plan:plan,task:w,crossProject:true) }
                    }.padding(14).background(Color.secondary.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                }
            }
            let pending = plan.leaves.filter { $0.releaseID == nil && $0.matches(store.query) }
            if !pending.isEmpty {
                Text(tr("未分配版本 · \(pending.count)", "Unassigned · \(pending.count)")).font(.headline)
                ForEach(pending) { task in TaskRow(p:p,plan:plan,task:task,crossProject:true) }
            }
        }
    }
}

struct ReleaseEditor: View {
    @EnvironmentObject var store: Store
    let p: Project
    @State var version: Release
    @State private var included: Set<UUID>
    init(p: Project,version: Release) {
        self.p = p
        _version = State(initialValue:version)
        _included = State(initialValue:Set(p.plan.leaves.filter { $0.releaseID == version.id }.map(\.id)))
    }
    var duplicate: Bool { p.versions.contains { $0.id != version.id && $0.name.clean.lowercased() == version.name.clean.lowercased() } }
    var body: some View {
        SheetLayout(title:tr("版本规划", "Release plan"),valid:!version.name.clean.isEmpty && !duplicate,action:save) {
            TextField(tr("版本名称，如 v0.3", "Release name, e.g. v0.3"),text:$version.name).controlSize(.large)
            if duplicate { Text(tr("项目中已有同名版本", "Release name already in use")).foregroundStyle(.red) }
            TextField(tr("发布目标", "Release goal"),text:$version.goal,axis:.vertical).lineLimit(1...3)
            DueField(label:tr("计划发布", "Planned release"),due:$version.due)
            DueField(label:tr("已发布", "Released"),due:$version.shipped)
            Text(tr("版本范围 · \(included.count) 项", "Scope · \(included.count) tasks")).font(.headline)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:9) {
                    ForEach(p.plan.leaves) { w in
                        Toggle(isOn:Binding(get:{ included.contains(w.id) },set:{ enabled in
                            if enabled { included.insert(w.id) } else { included.remove(w.id) }
                        })) {
                            HStack {
                                Text(w.title)
                                Spacer()
                                if let other = p.versions.first(where: { $0.id == w.releaseID && $0.id != version.id }) {
                                    Text(tr("移自 ", "From ") + other.name).foregroundStyle(.secondary).font(.caption)
                                }
                            }
                        }
                    }
                    if p.tasks.isEmpty { Text(tr("可先创建版本，再编辑任务指定归属。", "Create a release now and assign tasks later.")).foregroundStyle(.secondary) }
                }.padding(6)
            }.frame(height:175)
            Text(tr("每项底层任务只属于一个版本，勾选后将从原版本移入。", "Each leaf task belongs to one release. Selecting it here moves it from its previous release.")).font(.caption).foregroundStyle(.secondary)
        }
    }
    func save() {
        var copy = p
        version.name = version.name.clean
        var list = p.versions
        if let i = list.firstIndex(where:{ $0.id == version.id }) { list[i] = version }
        else { list.insert(version,at:0) }
        copy.releases = list
        let leaves = Set(p.plan.leaves.map(\.id))
        for i in copy.tasks.indices where leaves.contains(copy.tasks[i].id) {
            if included.contains(copy.tasks[i].id) { copy.tasks[i].releaseID = version.id }
            else if copy.tasks[i].releaseID == version.id { copy.tasks[i].releaseID = nil }
        }
        if store.save(copy) { store.query = "" }
    }
}
