import SwiftUI

struct DeskLoad: View {
    @AppStorage("dailyHours") var dailyHours = 6
    @State private var editing = false
    let board: Dashboard
    var body: some View {
        DeskPanel {
            HStack {
                Text(tr("工作负荷", "Workload")).font(.title3.bold())
                Spacer()
                Button { editing.toggle() } label: {
                    Label(tr("每天 \(dailyHours) 小时", "\(dailyHours) h/day"),systemImage:"slider.horizontal.3")
                }.buttonStyle(.link).popover(isPresented:$editing) {
                    VStack(alignment:.leading,spacing:12) {
                        CapacitySettings()
                        Divider()
                        Text(tr("统计今日或本周剩余日期内已安排、到期和逾期的任务。重复安排只计一次，每项按预计分钟数减去已保存工时。未估时和已用完预计时间的任务单列。", "Counts scheduled, due and overdue tasks once for today or the rest of the week. Saved time reduces estimates. Missing and exhausted estimates appear separately."))
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }.padding(16).frame(width:310)
                }
            }
            LoadGauge(title:tr("今天", "Today"),load:board.daily)
            LoadGauge(title:tr("本周剩余", "Rest of week"),load:board.weekly)
            Text(tr("已知剩余用时 / 可用时间，按已保存工时计算。", "Known remaining time / capacity, based on saved time.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct LoadGauge: View {
    let title: String
    let load: Workload
    @State private var show = false
    var body: some View {
        let ratio = load.available == 0 ? (load.needed > 0 ? 100 : 0) : min(100,load.needed*100/load.available)
        Button { show = true } label: {
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Text(title).font(.headline)
                    Text(tr("\(load.tasks.count) 项", "\(load.tasks.count)")).foregroundStyle(.secondary)
                    Spacer()
                    Text((load.missing + load.exhausted > 0 && load.needed == 0 ? tr("待估", "Unestimated") : durationText(load.needed)) + " / " + durationText(load.available))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                }
                Meter(percent:ratio,color:load.excess > 0 ? .orange : .teal).accessibilityHidden(true)
                if !load.note.isEmpty {
                    Label(load.note,systemImage:load.excess > 0 ? "exclamationmark.triangle" : "info.circle")
                        .font(.callout).foregroundStyle(load.excess > 0 ? Color.orange : .secondary)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr("查看相关任务", "View tasks"))
            .popover(isPresented:$show) { DeskTaskList(title:title,items:load.tasks.map(\.item)) }
    }
}

struct DeskProjects: View {
    @EnvironmentObject var store: Store
    let board: Dashboard
    @State private var more = false
    @State private var info = false
    var body: some View {
        DeskPanel {
            HStack {
                Text(tr("进行中的项目", "Active projects")).font(.title3.bold())
                Button { info.toggle() } label: { Image(systemName:"info.circle") }
                    .buttonStyle(.borderless).help(tr("预测依据", "Forecast method")).popover(isPresented:$info) {
                        Text(tr("按当前底层任务及其工作量，使用近 14 天的净进度推算完工日。至少有 3 天进度变化且净增长为正，才显示 10 年内的预测。项目可用时间按独占每日额度估算，未考虑多个项目争用时间或阻碍持续时长。", "Forecasts use weighted leaf task progress over 14 days. They require positive net progress across at least 3 days of changes and a result within 10 years. Each project assumes the full daily budget without competing projects or delays."))
                            .fixedSize(horizontal:false,vertical:true).frame(width:280).padding()
                    }
                Spacer()
                Button(tr("总览", "Overview")) { store.page = .overview }.buttonStyle(.link)
            }
            if board.projects.isEmpty { Text(tr("暂无进行中的项目", "No active projects")).foregroundStyle(.secondary) }
            ForEach(board.projects.prefix(more ? board.projects.count : 4)) { row in
                let p = row.project
                Button { store.page = .project(p.id) } label: {
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            ProjectMark(p:p,size:25)
                            Text(p.title).font(.headline).lineLimit(1)
                            Spacer()
                            Text("\(p.tasks.progress)%").monospacedDigit().foregroundStyle(p.tint.color)
                        }
                        Meter(percent:p.tasks.progress,color:p.tint.color)
                        let leaves = p.plan.leaves
                        Text(tr("已完成 \(leaves.completed) / \(leaves.count) 项任务", "Done: \(leaves.completed) / \(leaves.count)")).font(.caption).foregroundStyle(.secondary)
                        if row.risk {
                            Label(row.status,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        HStack {
                            Text(row.forecast.map { tr("预计 ", "ETA ") + $0.shortDay } ?? tr("预测数据不足", "Insufficient data"))
                            Spacer()
                            if let due = p.due { Text(tr("目标 ", "Target ") + due.shortDay) }
                        }.font(.callout).foregroundStyle(.secondary)
                        if row.missing > 0 || row.remaining > 0 {
                            Text((row.remaining > 0 ? tr("已知剩余 ", "Known remaining ") + durationText(row.remaining) : "") +
                                 (row.missing > 0 ? (row.remaining > 0 ? " · " : "") + tr("\(row.missing) 项待估", "To estimate: \(row.missing)") : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if board.projects.count > 4 {
                Button(more ? tr("收起", "Collapse all") : tr("展开全部 \(board.projects.count) 个项目", "Show all \(board.projects.count) projects")) { more.toggle() }.buttonStyle(.link)
            }
        }
    }
}

struct DeskAttention: View {
    @EnvironmentObject var store: Store
    let board: Dashboard
    @State private var tab = 0
    @State private var expanded = false
    var body: some View {
        let due = board.tasks.filter { ($0.due ?? .distantFuture) < board.today.offset(7) }.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        let blocked = board.tasks.filter(\.waiting)
        let count = [due.count,blocked.count,board.overruns.count][tab]
        DeskPanel {
            Text(tr("需要关注", "Needs attention")).font(.title3.bold())
            Picker(tr("关注类型", "Category"),selection:$tab) {
                Text(tr("临近截止 \(due.count)", "Due soon \(due.count)")).tag(0)
                Text(tr("受阻 \(blocked.count)", "Blocked \(blocked.count)")).tag(1)
                Text(tr("超时 \(board.overruns.count)", "Over time \(board.overruns.count)")).tag(2)
            }.labelsHidden().pickerStyle(.segmented).onChange(of:tab) { _ in expanded = false }
            if count == 0 { Text([tr("未来 7 天内没有待截止或逾期任务", "Nothing overdue or due within 7 days"),tr("没有受阻或等待中的任务", "No blocked or waiting tasks"),tr("没有超出预计用时的任务", "No tasks over estimate")][tab]).foregroundStyle(.secondary) }
            if tab == 2 {
                ForEach(board.overruns.prefix(expanded ? count : 4)) { item in
                    row(item,item.task.comparison,.orange)
                }
            } else {
                ForEach((tab == 0 ? due : blocked).prefix(expanded ? count : 4)) { task in
                    row(task.item,tab == 0 ? task.deadline : task.blocker,tab == 1 || task.dueNow ? .orange : .secondary)
                }
            }
            if count > 4 { Button(expanded ? tr("收起", "Collapse all") : tr("展开全部", "Show all")) { expanded.toggle() }.buttonStyle(.link) }
        }
    }
    func row(_ item:AgendaItem,_ detail:String,_ color:Color) -> some View {
        Button { store.openDeskTask(item) } label: {
            HStack(spacing:11) {
                ProjectMark(p:item.p,size:28)
                VStack(alignment:.leading,spacing:3) {
                    Text(item.task.title).font(.headline).lineLimit(1)
                    Text(item.p.title + " · " + detail).font(.callout).lineLimit(2).foregroundStyle(color)
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(.tertiary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(detail)
    }
}

struct DeskRecent: View {
    @EnvironmentObject var store: Store
    let board: Dashboard
    var body: some View {
        DeskPanel {
            HStack {
                Text(tr("最近进展", "Recent updates")).font(.title3.bold())
                Spacer()
                Button(tr("工作日志", "Journal")) { store.journalFilter = nil; store.page = .journal }.buttonStyle(.link)
            }
            if board.recent.isEmpty { Text(tr("记录进展后会在这里显示。", "Progress entries appear here.")).foregroundStyle(.secondary) }
            ForEach(board.recent) { log in
                Button {
                    store.page = .project(log.project.id)
                    store.selected = log.task.id
                } label: {
                    VStack(alignment:.leading,spacing:5) {
                        HStack {
                            Text(log.task.title).lineLimit(1).font(.headline)
                            Spacer()
                            Text("\(log.entry.from)% → \(log.entry.to)%").font(.caption.monospacedDigit()).foregroundStyle(log.project.tint.color)
                        }
                        if !log.entry.note.isEmpty { Text(log.entry.note).lineLimit(2).font(.callout) }
                        Text(log.project.title + " · " + log.entry.time.shortDay + " " + log.entry.time.clock)
                            .font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
