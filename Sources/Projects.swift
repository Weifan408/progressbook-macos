import SwiftUI

struct ProjectMark: View {
    let p: Project
    var size: CGFloat = 44
    var body: some View {
        Image(systemName:p.symbol.rawValue)
            .font(.system(size:size * 0.47,weight:.semibold))
            .foregroundStyle(.white)
            .frame(width:size,height:size)
            .background(p.tint.color.gradient,in:RoundedRectangle(cornerRadius:size * 0.245,style:.continuous))
            .shadow(color:p.tint.color.opacity(0.15),radius:4,y:2)
    }
}
struct ProgressRing: View {
    let p: Project
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        let value = p.tasks.progress
        ZStack {
            Circle().stroke(p.tint.color.opacity(0.12),lineWidth:5)
            Circle().trim(from:0,to:CGFloat(value)/100)
                .stroke(p.tint.color,style:StrokeStyle(lineWidth:5,lineCap:.round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeInOut(duration:0.32),value:value)
            Text("\(value)%").font(.system(size:14,weight:.bold,design:.rounded)).monospacedDigit()
        }.frame(width:58,height:58).help(tr("按底层任务工作量加权汇总", "Weighted by leaf task effort"))
    }
}
struct ProjectHeader: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:14) {
                Button { store.sheet = .project(p) } label: { ProjectMark(p:p,size:48) }
                    .buttonStyle(.plain).help(tr("编辑项目、图标和颜色", "Edit project, icon and color"))
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Text(p.title).font(.system(size:24,weight:.bold)).lineLimit(2)
                        if p.demo { Text(tr("示例", "Sample")).font(.caption).foregroundStyle(.secondary)
                            .padding(.horizontal,7).padding(.vertical,3).background(.quaternary,in:Capsule()) }
                    }
                    if !p.goal.isEmpty { Text(p.goal).foregroundStyle(.secondary).lineSpacing(2).textSelection(.enabled) }
                }
                Spacer(minLength:1)
                ProgressRing(p:p)
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:15) { projectNumbers; Spacer(minLength:0); addTask }
                VStack(alignment:.leading,spacing:10) {
                    HStack(spacing:12) { projectNumbers }
                    addTask
                }
            }.font(.callout).foregroundStyle(.secondary)
        }.padding(.vertical,4)
    }
    var addTask: some View {
        Button { store.newTask(p) } label: {
            Label(tr("新建任务", "New task"),systemImage:"plus")
        }.buttonStyle(.borderedProminent).tint(p.tint.color).fixedSize()
    }
    @ViewBuilder var projectNumbers: some View {
        let waiting = plan.leaves.filter { plan.blocked($0) }.count
        Label(tr("\(plan.leaves.completed)/\(plan.leaves.count) 项", "\(plan.leaves.completed)/\(plan.leaves.count)"),systemImage:"checkmark.circle")
        if waiting > 0 {
            Label(tr("\(waiting) 受阻", "\(waiting) blocked"),systemImage:"pause.circle").foregroundStyle(.orange)
        }
        if let due = p.due {
            Label(due.shortDay,systemImage:"flag")
                .foregroundStyle(due.day < store.focusDay && p.tasks.progress < 100 ? Color.red : .secondary)
                .help(tr("项目目标日期", "Project target"))
        }
    }
}

struct ProjectSummary: Identifiable {
    let p: Project
    let plan: Plan
    let overdue: Int
    let blocked: Int
    let target: (String,Date)?
    var id: UUID { p.id }
    init(_ p:Project) {
        self.p = p
        let plan = p.plan
        self.plan = plan
        overdue = plan.leaves.filter(\.overdue).count
        blocked = plan.leaves.filter { plan.blocked($0) }.count
        var dates = [(String,Date)]()
        for w in plan.leaves where !w.done && w.milestone {
            if let due = w.due { dates.append((w.title,due)) }
        }
        for v in p.versions where v.shipped == nil {
            if let date = v.due { dates.append((v.name,date)) }
        }
        for stage in p.stages {
            let items = plan.leaves.filter { $0.stageID == stage.id }
            if let date = stage.due, items.isEmpty || items.completed < items.count { dates.append((stage.title,date)) }
        }
        if let date = p.due, p.tasks.progress != 100 { dates.append((tr("项目目标", "Project goal"),date)) }
        target = dates.min { $0.1 < $1.1 }
    }
    var needsAttention: Bool { overdue > 0 || blocked > 0 || (target?.1 ?? .distantFuture) < Date().day }
}
struct Portfolio: View {
    @EnvironmentObject var store: Store
    let archive: Bool
    @State private var filter = 0
    var body: some View {
        let projects = store.book.projects.filter { $0.archived == archive }.map(ProjectSummary.init)
        let matches = projects.filter { item in
            let search = store.query.clean
            let relevant = search.isEmpty || item.p.title.localizedCaseInsensitiveContains(search) || item.p.goal.localizedCaseInsensitiveContains(search)
            return relevant && (filter == 0 || (filter == 1 && item.needsAttention) || (filter == 2 && item.p.tasks.progress == 100))
        }
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                HStack {
                    Text(archive ? tr("已归档", "Archived") : tr("项目总览", "Projects")).font(.largeTitle.bold())
                    Spacer()
                    if !archive {
                        Button { store.newProject() } label: { Label(tr("新建项目", "New project"),systemImage:"plus") }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
                if !archive && !projects.isEmpty {
                    HStack(spacing:14) {
                        metric(tr("全部项目", "All projects"),"square.grid.2x2",projects.count,.blue,0)
                        metric(tr("需要关注", "Needs attention"),"exclamationmark.circle",projects.filter(\.needsAttention).count,.orange,1)
                        metric(tr("已完成", "Completed"),"checkmark.circle",projects.filter { $0.p.tasks.progress == 100 }.count,.green,2)
                    }
                }
                if matches.isEmpty {
                    Empty(icon:archive ? "archivebox" : "folder",title:projects.isEmpty ? (archive ? tr("暂无归档项目", "No archived projects") : tr("创建第一个项目", "Create first project")) : tr("没有符合条件的项目", "No matching projects"),
                          text:archive ? tr("归档后仍可查看历史记录。", "Archived projects retain their history.") : filter == 1 ? tr("没有逾期目标、逾期任务或受阻任务。", "No overdue goals, overdue tasks or blockers.") : "")
                }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:matches.count == 1 ? 620 : 365),spacing:16,alignment:.top)],spacing:16) {
                    ForEach(matches) { item in ProjectTile(item:item) }
                }
                if !archive && !matches.isEmpty { Upcoming(items:matches) }
            }.frame(maxWidth:1060,alignment:.leading).padding(30).frame(maxWidth:.infinity)
        }
    }
    func metric(_ title:String,_ icon:String,_ count:Int,_ color:Color,_ index:Int) -> some View {
        Button { filter = index } label: {
            HStack(spacing:9) {
                Image(systemName:icon).foregroundStyle(color).font(.title2)
                Text(title).font(.headline)
                Spacer()
                Text(String(count)).font(.system(size:23,weight:.semibold,design:.rounded))
            }.padding(16).background(color.opacity(filter == index ? 0.11 : 0.055),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(filter == index ? color.opacity(0.5) : .clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct ProjectTile: View {
    @EnvironmentObject var store: Store
    let item: ProjectSummary
    var p: Project { item.p }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:12) {
                ProjectMark(p:p)
                VStack(alignment:.leading,spacing:5) {
                    Text(p.title + (p.demo ? tr(" · 示例", " · Sample") : "")).font(.title2.bold()).lineLimit(1)
                    HStack(spacing:8) {
                        Text(tr("完成 \(item.plan.leaves.completed)/\(item.plan.leaves.count) 项", "Done \(item.plan.leaves.completed)/\(item.plan.leaves.count)"))
                        if item.overdue > 0 { Text(tr("\(item.overdue) 逾期", "\(item.overdue) overdue")).foregroundStyle(.red) }
                        if item.blocked > 0 { Text(tr("\(item.blocked) 受阻", "\(item.blocked) blocked")).foregroundStyle(.orange) }
                    }.font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                ProgressRing(p:p)
            }
            if !p.goal.isEmpty { Text(p.goal).foregroundStyle(.secondary).lineLimit(2) }
            Divider()
            if !p.archived {
                if let (label,date) = item.target {
                    HStack {
                        Label(label,systemImage:"flag").lineLimit(1)
                        Spacer()
                        Text(date.shortDay).foregroundStyle(date.day < store.focusDay ? Color.red : Color.secondary)
                    }
                }
                if let next = item.plan.next {
                    Button {
                        store.page = .project(p.id); store.selected = next.id
                    } label: {
                        Label(tr("下一步 · ", "Next · ") + next.title,systemImage:"arrow.right.circle").lineLimit(1)
                    }.buttonStyle(.link)
                }
            }
            HStack {
                if p.archived {
                    Button(tr("取消归档", "Unarchive")) {
                        var copy = p; copy.archived = false
                        if store.save(copy) { store.page = .project(p.id) }
                    }
                } else {
                    Button(tr("打开项目", "Open project")) { store.page = .project(p.id) }
                    Button(tr("新建任务", "New task")) { store.page = .project(p.id); store.newTask(p) }
                }
                Spacer()
                ProjectMenu(p:p).menuStyle(.borderlessButton).fixedSize()
            }
        }.padding(19).frame(maxWidth:.infinity,alignment:.leading)
            .background(LinearGradient(colors:[p.tint.color.opacity(0.065),Color.secondary.opacity(0.02)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(Color.secondary.opacity(0.17)))
            .contextMenu { ProjectActions(p:p) }
    }
}

struct Upcoming: View {
    @EnvironmentObject var store: Store
    let items:[ProjectSummary]
    struct Deadline: Identifiable {
        let task: Work
        let p: Project
        var id:UUID { task.id }
    }
    var deadlines:[Deadline] {
        var rows = [Deadline]()
        for item in items {
            for w in item.plan.leaves where !w.done && w.due != nil {
                rows.append(Deadline(task:w,p:item.p))
            }
        }
        return rows.sorted { ($0.task.due ?? .distantFuture) < ($1.task.due ?? .distantFuture) }
    }
    var body: some View {
        let rows = deadlines
        if !rows.isEmpty {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(tr("近期截止", "Due soon")).font(.title3.bold())
                    Spacer()
                    Button(tr("查看日历", "View calendar")) { store.viewDay(store.focusDay) }.buttonStyle(.link)
                }
                ForEach(rows.prefix(5)) { row in
                    Divider()
                    Button {
                        store.page = .project(row.p.id)
                        store.selected = row.task.id
                    } label: {
                        HStack(spacing:12) {
                            Image(systemName:row.task.milestone ? "diamond.fill" : row.p.symbol.rawValue)
                                .foregroundStyle(row.p.tint.color).frame(width:20)
                            Text(row.task.title).lineLimit(1)
                            Text(row.p.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Meter(percent:row.task.percent,color:row.p.tint.color).frame(width:70)
                            Text("\(row.task.percent)%").monospacedDigit().frame(width:40,alignment:.trailing)
                            if let due = row.task.due {
                                Text(due.day == store.focusDay ? tr("今天", "Today") : due.shortDay)
                                    .foregroundStyle(row.task.overdue ? Color.red : due.day == store.focusDay ? .orange : .secondary)
                                    .frame(minWidth:74,alignment:.trailing)
                            }
                            Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }.padding(.top,6)
        }
    }
}
