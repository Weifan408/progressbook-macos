import SwiftUI

struct CapacitySettings: View {
    @AppStorage("dailyHours") var hours = 6
    var body: some View {
        Stepper(tr("每日可用 \(hours) 小时", "\(hours) h/day"),value:$hours,in:1...24)
        Text(tr("每天使用相同额度，含周末。今天扣除已保存的工时，剩余时间按自然日累计至周日。", "Same budget every day including weekends. Saved time is deducted today. The week ends on Sunday."))
            .fixedSize(horizontal:false,vertical:true).font(.callout).foregroundStyle(.secondary)
    }
}

struct DeskPanel<Content:View>: View {
    @Environment(\.colorScheme) var scheme
    @AppStorage("density") var density = 0
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment:.leading,spacing:13) { content() }
            .padding(CGFloat(18+4*density)).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(Color.primary.opacity(scheme == .dark ? 0.16 : 0.08)))
    }
}

extension Store {
    func openDeskTask(_ item:AgendaItem) {
        page = .project(item.p.id)
        selected = item.id
    }
}

struct DashboardPage: View {
    @AppStorage("hiddenPanels") var hidden = 0
    @AppStorage("foldedPanels") var folded = 0
    private let names = [tr("今日概览", "Today at a glance"),tr("今日重点", "Top priority"),tr("工作趋势", "Trends"),tr("需要关注", "Needs attention"),tr("工作负荷", "Workload"),tr("进行中的项目", "Active projects"),tr("最近进展", "Recent updates")]

    @ViewBuilder func panel<V:View>(_ index:Int,@ViewBuilder content:()->V) -> some View {
        let bit = 1 << index
        if hidden & bit == 0 {
            if folded & bit != 0 {
                Button { folded ^= bit } label: {
                    HStack {
                        Image(systemName:"chevron.right")
                        Text(names[index]).font(.headline)
                        Spacer()
                    }.padding(14).background(.background,in:RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain)
            } else {
                content().contextMenu {
                    Button(tr("折叠", "Collapse") + names[index]) { folded ^= bit }
                    Button(tr("隐藏", "Hide") + names[index]) { hidden |= bit }
                }
            }
        }
    }

    var customize: some View {
        Menu {
            ForEach(names.indices,id:\.self) { i in
                Toggle(names[i],isOn:Binding(get:{ hidden & (1 << i) == 0 },set:{ show in
                    if show { hidden &= ~(1 << i) } else { hidden |= 1 << i }
                }))
            }
            Divider()
            Button(tr("恢复默认布局", "Reset layout")) { hidden = 0; folded = 0 }
        } label: { Label(tr("自定义", "Customize"),systemImage:"slider.horizontal.3") }
            .fixedSize().help(tr("选择工作台内容，右键点击模块可折叠", "Choose sections. Right-click a section to collapse it."))
    }
    @EnvironmentObject var store: Store
    @AppStorage("dailyHours") var hours = 6
    var body: some View {
        let board = store.dashboard(hours:hours)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack(spacing:12) {
                        Text(tr("工作台", "Dashboard")).font(.largeTitle.bold())
                        if proxy.size.width >= 720 {
                            Text(board.today.shortDay + tr("  星期", "  ") + board.today.weekdayText).foregroundStyle(.secondary)
                        }
                        Spacer()
                        customize
                        Button { store.desktop.capture() } label: { Label(tr("快速记录", "Quick capture"),systemImage:"bolt") }
                        Button { store.sheet = .schedule(board.today) } label: {
                            Label(tr("安排今天", "Plan today"),systemImage:"calendar.badge.plus")
                        }.disabled(board.tasks.isEmpty)
                    }
                    panel(0) { DeskNumbers(board:board,clock:store.clock) }
                    if store.book.active.isEmpty {
                        DeskPanel {
                            Empty(icon:"folder.badge.plus",title:tr("开始规划第一个项目", "Plan your first project"),text:tr("创建项目、添加任务后，工作台会显示今天的安排和建议。", "Create a project and add tasks to see your schedule and suggestions."))
                            HStack {
                                Button(tr("新手引导", "Welcome")) { store.sheet = .welcome }
                                Button(tr("新建项目", "New project")) { store.newProject() }.buttonStyle(.borderedProminent)
                            }.frame(maxWidth:.infinity)
                        }
                    } else if hidden & 127 == 127 {
                        Button(tr("恢复工作台默认布局", "Reset dashboard layout")) { hidden = 0; folded = 0 }
                    } else if proxy.size.width >= 816 && hidden & 112 != 112 && hidden & 14 != 14 {
                        HStack(alignment:.top,spacing:16) {
                            VStack(spacing:16) {
                                panel(1) { DeskSuggestion(board:board) }
                                panel(2) { TrendPanel(day:board.today) }
                                panel(3) { DeskAttention(board:board) }
                            }
                            VStack(spacing:16) {
                                panel(4) { DeskLoad(board:board) }
                                panel(5) { DeskProjects(board:board) }
                                panel(6) { DeskRecent(board:board) }
                            }.frame(width:min(370,proxy.size.width*0.36))
                        }
                    } else {
                        panel(1) { DeskSuggestion(board:board) }
                        panel(4) { DeskLoad(board:board) }
                        panel(2) { TrendPanel(day:board.today) }
                        panel(5) { DeskProjects(board:board) }
                        panel(3) { DeskAttention(board:board) }
                        panel(6) { DeskRecent(board:board) }
                    }
                }.frame(maxWidth:1110).padding(24).frame(maxWidth:.infinity)
            }
        }.background(Color(nsColor:.windowBackgroundColor))
    }
}

private struct DeskNumbers: View {
    @EnvironmentObject var store: Store
    let board: Dashboard
    @ObservedObject var clock: FocusClock
    @State private var pending = false
    @State private var completed = false
    func live(_ period:TimePeriod) -> Int {
        guard let session = store.book.timer else { return 0 }
        let interval = period.range(board.today)
        return session.segments.reduce(0) { $0 + $1.seconds(in:interval) } + (session.current(clock.now)?.seconds(in:interval) ?? 0)
    }
    var body: some View {
        DeskPanel {
            HStack(spacing:14) {
                Button { pending.toggle() } label: {
                    metric(tr("今日待办", "Today’s tasks"),tr("\(board.daily.tasks.count) 项", "\(board.daily.tasks.count)"),"checklist",.blue)
                }.popover(isPresented:$pending) {
                    DeskTaskList(title:tr("今日计划及已到期", "Scheduled today or due"),items:board.daily.tasks.map(\.item))
                }
                Divider()
                Button { completed.toggle() } label: {
                    metric(tr("今日完成", "Done today"),tr("\(board.completed.count) 项", "\(board.completed.count)"),"checkmark.circle",.green)
                }.popover(isPresented:$completed) {
                    DeskTaskList(title:tr("今天完成且未重开的任务", "Finished today and still complete"),items:board.completed)
                }
                Divider()
                Button { store.page = .focus } label: {
                    metric(tr("今日专注", "Focus today"),durationText(board.focused+live(.day)),"timer",.orange)
                }.help(tr("计入当前计时，排除手动补录", "Includes active timer, excludes manual entries"))
                Divider()
                Button { store.page = .focus } label: {
                    metric(tr("本周工时", "Time this week"),durationText(board.weekHours+live(.week)),"clock",.indigo)
                }.help(tr("计入当前计时和手动补录", "Includes active timer and manual entries"))
            }.buttonStyle(.plain).fixedSize(horizontal:false,vertical:true)
        }
    }
    func metric(_ name:String,_ number:String,_ icon:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:6) {
                Image(systemName:icon).foregroundStyle(color)
                Text(name).foregroundStyle(.secondary)
            }
            Text(number).font(.system(size:21,weight:.semibold,design:.rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.58)
        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }
}

struct DeskTaskList: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let title: String
    let items: [AgendaItem]
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.headline)
            if items.isEmpty { Text(tr("暂无任务", "No tasks")).foregroundStyle(.secondary) }
            else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:10) {
                        ForEach(items) { item in
                            Button {
                                dismiss()
                                store.openDeskTask(item)
                            } label: {
                                HStack {
                                    ProjectMark(p:item.p,size:26)
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(item.task.title).lineLimit(2)
                                        Text(item.p.title + " · " + (item.plan.blocked(item.task) ? tr("受阻", "Blocked") : item.task.status))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(item.task.percent)%").monospacedDigit()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height:CGFloat(min(items.count,6))*52)
            }
        }.padding(16).frame(width:330)
    }
}

private struct DeskSuggestion: View {
    @EnvironmentObject var store: Store
    let board: Dashboard
    @State private var index = 0
    var body: some View {
        let choices = board.ready
        let current = min(index,max(0,choices.count-1))
        if let session = store.book.timer, let (p,w) = store.book.target(session.taskID) {
            DeskPanel {
                Label(tr("当前专注", "Current session"),systemImage:"timer").font(.headline).foregroundStyle(p.tint.color)
                Text(w.title).font(.title2.bold()).lineLimit(2)
                Text(p.title + " / " + p.stage(w.stageID)).foregroundStyle(.secondary)
                HStack {
                    FocusMenuLabel(clock:store.clock,session:session).font(.title2)
                    Spacer()
                    Button(tr("查看计时", "View timer")) { store.page = .focus }.buttonStyle(.borderedProminent)
                }
            }
        } else if !choices.isEmpty {
            let task = choices[current]
            let w = task.work
            let p = task.item.p
            DeskPanel {
                HStack {
                    Label(tr("今日重点", "Top priority"),systemImage:"arrow.right.circle.fill").font(.headline).foregroundStyle(p.tint.color)
                    Spacer()
                    if choices.count > 1 {
                        Button { index = current-1 } label: { Image(systemName:"chevron.left") }.disabled(current == 0).help(tr("上一项建议", "Previous suggestion"))
                        Text("\(current+1) / \(choices.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Button { index = current+1 } label: { Image(systemName:"chevron.right") }.disabled(current+1 == choices.count).help(tr("下一项建议", "Next suggestion"))
                    }
                }.buttonStyle(.borderless)
                Button { store.openDeskTask(task.item) } label: {
                    HStack(spacing:12) {
                        ProjectMark(p:p,size:42)
                        VStack(alignment:.leading,spacing:4) {
                            Text(w.title).font(.title2.bold()).lineLimit(2)
                            Text(p.title + " / " + p.stage(w.stageID)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text("\(w.percent)%").font(.title3.monospacedDigit()).foregroundStyle(p.tint.color)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(tr("查看任务详情", "View task"))
                Meter(percent:w.percent,color:p.tint.color)
                Text(task.reason).foregroundStyle(task.dueNow ? Color.orange : .secondary).lineLimit(2)
                if !w.next.clean.isEmpty { Text(tr("下一步  ", "Next: ") + w.next).lineLimit(2).help(w.next) }
                HStack {
                    Button { store.sheet = .task(p,w) } label: {
                        Label(task.remaining == nil ? tr("填写预计用时", "Add estimate") : task.budget,systemImage:"clock")
                            .lineLimit(1).truncationMode(.tail)
                    }.buttonStyle(.link).help(tr("编辑任务和预计用时", "Edit task and estimate"))
                    Spacer()
                    Button {
                        store.chooseFocus(w.id)
                        store.beginFocus(w.id,minutes:nil)
                    } label: {
                        Label(tr("开始专注", "Start focus"),systemImage:"play.fill")
                    }.buttonStyle(.borderedProminent).controlSize(.large).tint(p.tint.color)
                }
            }.overlay(RoundedRectangle(cornerRadius:14).stroke(p.tint.color.opacity(0.42),lineWidth:1.5).allowsHitTesting(false))
            .onChange(of:choices.map(\.id)) { _ in index = 0 }
        } else {
            DeskPanel {
                Text(tr("下一步", "Next step")).font(.title3.bold())
                Text(board.tasks.isEmpty ? tr("暂无待办任务", "No open tasks") : tr("当前待办尚未到开始日期，或有阻碍需要处理。", "Tasks are blocked or scheduled to start later.")).foregroundStyle(.secondary)
                Button(board.tasks.isEmpty ? tr("查看项目", "View projects") : tr("检查待办", "Review tasks")) { store.page = board.tasks.isEmpty ? .overview : .next }
            }
        }
    }
}
