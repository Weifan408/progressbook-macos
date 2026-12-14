import SwiftUI

struct PageBody<Content:View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) { content() }
                .frame(maxWidth:860,alignment:.leading).padding(26).frame(maxWidth:.infinity)
        }
    }
}
struct ProjectFilter: View {
    @EnvironmentObject var store: Store
    @Binding var choice: UUID?
    var body: some View {
        Picker(tr("筛选项目", "Filter projects"),selection:$choice) {
            Text(tr("全部项目", "All projects")).tag(nil as UUID?)
            ForEach(store.book.projects) { p in Text(p.title + (p.archived ? tr("（归档）", " (archived)") : "")).tag(Optional(p.id)) }
        }.labelsHidden().frame(maxWidth:210)
    }
}

struct TodayView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let day = store.focusDay
        let activity = Activity(store.book)
        let items = activity.items.filter { $0.matches(store.query) }
        let scheduled = items.filter { $0.task.planned(day) }
        let pending = items.filter { !$0.task.planned(day) && !$0.task.done }
        let urgent = pending.filter { ($0.task.due ?? .distantFuture).day <= day }
        let underway = pending.filter {
            let w = $0.task
            return (w.due ?? .distantFuture) > day && ((w.start ?? .distantFuture) <= day || w.started)
        }
        PageBody {
            HStack {
                Image(systemName:"sun.max.fill").font(.system(size:26)).foregroundStyle(.orange)
                Text(tr("今天", "Today")).font(.largeTitle.bold())
                Spacer()
                Text(day.shortDay + tr("  星期", "  ") + day.weekdayText).foregroundStyle(.secondary)
            }
            HStack(spacing:16) {
                metric(tr("安排", "Schedule"),scheduled.count,.blue)
                metric(tr("到期与逾期", "Due & overdue"),items.filter { !$0.task.done && ($0.task.due ?? .distantFuture) <= day }.count,.orange)
                metric(tr("今日记录", "Today’s entries"),activity.logs[day]?.count ?? 0,.green)
            }
            HStack {
                Text(tr("今日计划", "Today’s plan")).font(.title3.bold())
                Spacer()
                Button { store.sheet = .schedule(day) } label: {
                    Label(tr("安排任务", "Schedule tasks"),systemImage:"plus")
                }.buttonStyle(.borderedProminent).disabled(store.locked || store.book.active.isEmpty)
            }
            if scheduled.isEmpty {
                Text(tr("从现有任务中选择今天要推进的工作。", "Choose existing tasks to work on today.")).foregroundStyle(.secondary)
            } else { AgendaRows(items:scheduled,day:day) }
            if !urgent.isEmpty {
                Text(tr("到期与逾期", "Due & overdue")).font(.title3.bold())
                AgendaRows(items:urgent,day:day)
            }
            if !underway.isEmpty {
                Text(tr("已开始的任务", "Started tasks")).font(.title3.bold())
                AgendaRows(items:underway,day:day)
            }
            if !store.book.active.isEmpty {
                Button(tr("查看本周安排", "View this week")) { store.viewDay(day) }.buttonStyle(.link)
            } else { Button(tr("新建项目", "New project")) { store.newProject() } }
        }
    }
    func metric(_ name: String,_ value:Int,_ color: Color) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(name).font(.callout).foregroundStyle(.secondary)
            Text("\(value)").font(.system(size:25,weight:.semibold,design:.rounded)).foregroundStyle(color)
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            .background(color.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
    }
}

struct AgendaRows: View {
    @EnvironmentObject var store: Store
    let items: [AgendaItem]
    let day: Date
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            ForEach(items) { item in
                let planned = item.task.planned(day)
                HStack(spacing:6) {
                    TaskRow(p:item.p,plan:item.plan,task:item.task,crossProject:true)
                    Button { store.schedule(item.task,in:item.p,day:day) } label: {
                        Image(systemName:planned ? "calendar.badge.minus" : "calendar.badge.plus")
                            .font(.title3).foregroundStyle(planned ? Color.secondary : Color.accentColor)
                    }.buttonStyle(.plain).help(planned ? tr("移出当日计划，保留原始排期", "Remove from day plan and keep original dates") : tr("加入当日计划", "Add to day plan"))
                }
            }
        }
    }
}

struct ScheduleEditor: View {
    @EnvironmentObject var store: Store
    let date: Date
    @State private var query = ""
    @State private var changes = Set<UUID>()
    var body: some View {
        let items = Activity(store.book).items.filter { (!$0.task.done || $0.task.planned(date)) && $0.matches(query) }
        SheetLayout(title:date.shortDay + tr(" · 安排任务", " · Schedule tasks"),valid:!changes.isEmpty,action:save) {
            TextField(tr("搜索项目或任务", "Search projects or tasks"),text:$query)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(items) { item in
                        let w = item.task
                        Toggle(isOn:Binding(get:{ w.planned(date) != changes.contains(w.id) },set:{ _ in
                            if !changes.insert(w.id).inserted { changes.remove(w.id) }
                        })) {
                            VStack(alignment:.leading,spacing:4) {
                                Text(w.title)
                                Text(item.p.title + " · " + item.p.stage(w.stageID) + (item.plan.blocked(w) ? tr(" · 受阻", " · Blocked") : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if items.isEmpty { Text(tr("暂无匹配的待办任务", "No matching open tasks")).foregroundStyle(.secondary) }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(6)
            }.frame(height:258)
            Text(tr("仅调整当日计划，原有开始和截止日期保持不变。", "Only the day plan changes. Start and due dates stay the same.")).font(.callout).foregroundStyle(.secondary)
        }
    }
    func save() {
        var book = store.book
        for pi in book.projects.indices {
            for ti in book.projects[pi].tasks.indices {
                let w = book.projects[pi].tasks[ti]
                if changes.contains(w.id) { book.projects[pi].tasks[ti].schedule(date,included:!w.planned(date)) }
            }
        }
        if store.commit(book) { store.query = "" }
    }
}

struct PlannerView: View {
    @EnvironmentObject var store: Store
    @State private var monthly = false
    var day: Date { store.date }
    var body: some View {
        let activity = Activity(store.book)
        let first = monthly ? day.monthStart.monday : day.monday
        let length = monthly ? (day.nextMonth(1).offset(-1).monday == first.offset(35) ? 42 : 35) : 7
        PageBody {
            HStack {
                Text(monthly ? tr("开发日历", "Calendar") : tr("周计划", "Weekly plan")).font(.largeTitle.bold())
                Spacer()
                Picker(tr("日历视图", "Calendar view"),selection:$monthly) {
                    Text(tr("周", "Week")).tag(false); Text(tr("月", "Month")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:110)
            }
            HStack {
                Text(monthly ? day.monthText : first.shortDay + " – " + first.offset(6).shortDay)
                    .font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                Button { move(-1) } label: { Image(systemName:"chevron.left") }.help(tr("上一周期", "Previous period"))
                Button(tr("今天", "Today")) { store.date = store.focusDay; store.selected = nil }
                Button { move(1) } label: { Image(systemName:"chevron.right") }.help(tr("下一周期", "Next period"))
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:12),spacing:5),count:7),spacing:5) {
                ForEach(0..<7) { i in
                    Text(first.offset(i).weekdayText).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(0..<length,id:\.self) { i in
                    let date = first.offset(i)
                    CalendarCell(date:date,selected:date == day,today:date == store.focusDay,
                                 muted:monthly && date.monthStart != day.monthStart,
                                 tasks:activity.agenda[date]?.count ?? 0,logs:activity.logs[date]?.count ?? 0,
                                 target:activity.targets[date] != nil) {
                        store.date = date; store.selected = nil
                    }
                }
            }
            HStack(spacing:14) {
                Label(tr("任务", "Task"),systemImage:"circle.fill").foregroundStyle(.blue)
                Label(tr("记录", "Log"),systemImage:"circle.fill").foregroundStyle(.green)
                Label(tr("目标", "Goal"),systemImage:"flag.fill").foregroundStyle(.orange)
            }.font(.caption)
            Divider()
            HStack {
                Text(day.shortDay + tr("  星期", "  ") + day.weekdayText).font(.title3.bold())
                Spacer()
                Button(tr("安排任务", "Schedule tasks")) { store.sheet = .schedule(day) }.buttonStyle(.borderedProminent)
                    .disabled(store.book.active.isEmpty)
            }
            ForEach(Array((activity.targets[day] ?? []).enumerated()),id:\.offset) { _,target in
                Label(target,systemImage:"flag.fill").foregroundStyle(.orange)
            }
            let items = activity.on(day)
            if items.isEmpty {
                Text(tr("这一天还没有安排、开始或到期的任务。", "Nothing scheduled, starting or due today.")).foregroundStyle(.secondary)
            } else { AgendaRows(items:items,day:day) }
            if let logs = activity.logs[day] {
                Text(tr("当天进展", "Progress that day")).font(.headline)
                ForEach(logs) { log in
                    VStack(alignment:.leading,spacing:7) {
                        Button(log.project.title + " · " + log.task.title) { store.selected = log.task.id }
                            .buttonStyle(.link)
                        UpdateView(entry:log.entry,color:log.project.tint.color,journal:true)
                    }
                }
            }
        }
    }
    func move(_ n:Int) {
        store.date = monthly ? day.nextMonth(n) : day.offset(n * 7)
        store.selected = nil
    }
}

struct CalendarCell: View {
    let date: Date
    let selected, today, muted: Bool
    let tasks, logs: Int
    let target: Bool
    let choose: () -> Void
    var body: some View {
        Button(action:choose) {
            VStack(spacing:6) {
                Text(String(date.dayNumber)).font(.system(size:15,weight:today || selected ? .bold : .regular,design:.rounded))
                    .foregroundStyle(selected ? Color.white : today ? Color.accentColor : .primary)
                HStack(spacing:4) {
                    if tasks > 0 { Circle().fill(selected ? Color.white : .blue).frame(width:5,height:5) }
                    if logs > 0 { Circle().fill(.green).frame(width:5,height:5) }
                    if target { Image(systemName:"flag.fill").font(.system(size:8)).foregroundStyle(.orange) }
                }.frame(height:8)
            }.frame(maxWidth:.infinity).frame(height:48)
                .background(selected ? Color.accentColor : Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:7))
                .overlay(RoundedRectangle(cornerRadius:7).stroke(today ? Color.accentColor : .clear))
                .opacity(muted ? 0.45 : 1).contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr("\(date.shortDay) · \(tasks) 项任务 · \(logs) 条记录", "\(date.shortDay) · Tasks: \(tasks) · Entries: \(logs)"))
    }
}
