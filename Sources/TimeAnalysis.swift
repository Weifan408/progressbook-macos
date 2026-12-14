import SwiftUI

struct TimeAnalysis: View {
    @EnvironmentObject var store: Store
    @State private var period = TimePeriod.week
    @State private var anchor: Date?
    @State private var project: UUID?
    @State private var tab = 0

    var body: some View {
        let date = anchor ?? store.focusDay
        let range = period.range(date)
        let stats = TimeStats(store.book,range:range,project:project)
        let previous = TimeStats(store.book,range:period.range(date,offset:-1),project:project)
        let delta = stats.total - previous.total
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(tr("工时分析", "Time analysis")).font(.title2.bold())
                Picker(tr("范围", "Range"),selection:$period) {
                    ForEach(TimePeriod.allCases,id:\.self) { Text(localizedLabel($0.rawValue)).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:126)
                Spacer()
                ProjectFilter(choice:$project)
            }
            HStack {
                Button { anchor = period.range(date,offset:-1).lowerBound } label: { Image(systemName:"chevron.left") }
                Text(period == .month ? date.monthText : period == .day ? date.shortDay :
                        range.lowerBound.shortDay + " – " + range.upperBound.offset(-1).shortDay)
                    .font(.headline)
                Button { anchor = range.upperBound } label: { Image(systemName:"chevron.right") }
                    .disabled(range.contains(store.focusDay))
                Button(tr("回到今天", "Today")) { anchor = nil }.disabled(anchor == nil)
                Spacer()
                Text(tr("仅统计已保存工时", "Saved time only")).font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment:.top,spacing:12) {
                metric(tr("总工时", "Total time"),durationText(stats.total))
                metric(tr("比上", "vs last ") + localizedLabel(period.rawValue),delta == 0 ? tr("持平", "Unchanged") : (delta > 0 ? tr("多 ", "More by ") : tr("少 ", "Less by ")) + durationText(abs(delta)))
                metric(tr("最长连续专注", "Longest focus"),durationText(stats.longest))
                metric(tr("手动补录", "Manual"),durationText(stats.manual))
            }.padding(.vertical,5)
            Picker(tr("分析维度", "Group by"),selection:$tab) {
                Text(tr("项目与阶段", "Project & stage")).tag(0)
                Text(tr("任务用时", "Task time")).tag(1)
                Text(tr("工时明细", "Time entries")).tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            if stats.rows.isEmpty {
                Empty(icon:"clock",title:tr("这段时间还没有工时", "No time in this period"),text:tr("结束一次专注，或补录已经完成的工作。", "Finish a session or add time manually."))
            } else if tab == 0 {
                ForEach(store.book.projects.filter { stats.byProject[$0.id] != nil }) { p in
                    let seconds = stats.byProject[p.id] ?? 0
                    share(p.title,seconds,stats.total,p.tint.color)
                    ForEach(p.stages.filter { stats.byStage[$0.id] != nil }) { stage in
                        share(stage.title,stats.byStage[stage.id] ?? 0,seconds,p.tint.color.opacity(0.65))
                            .padding(.leading,24)
                    }
                }
                Text(tr("项目占本期总工时的比例，阶段占所属项目工时的比例。", "Projects show their share of total time. Stages show their share of project time.")).font(.callout).foregroundStyle(.secondary)
            } else if tab == 1 {
                Text(tr("右侧为本期用时，下方比较任务预计用时和累计实际用时。", "Period time on the right. Estimate and total actual time below.")).font(.callout).foregroundStyle(.secondary)
                ForEach(store.book.projects) { p in
                    ForEach(p.tasks.filter { stats.byTask[$0.id] != nil }) { w in
                        VStack(alignment:.leading,spacing:5) {
                            HStack {
                                Button(p.title + " / " + w.title) { store.page = .project(p.id); store.selected = w.id }
                                    .buttonStyle(.link).lineLimit(1)
                                Spacer()
                                Text(durationText(stats.byTask[w.id] ?? 0)).monospacedDigit()
                            }
                            Text(w.comparison).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                LazyVStack(spacing:12) {
                    ForEach(stats.rows) { row in
                        TimeDetail(row:row)
                        Divider()
                    }
                }
            }
        }.onChange(of:store.focusDay) { day in
            if let anchor, anchor > day { self.anchor = nil }
        }
    }

    func metric(_ name:String,_ number:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(name).foregroundStyle(.secondary)
            Text(number).font(.title3.bold().monospacedDigit()).lineLimit(2).minimumScaleFactor(0.8)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    func share(_ title:String,_ seconds:Int,_ total:Int,_ color:Color) -> some View {
        let percent = Int((Double(seconds)*100/Double(max(1,total))).rounded())
        return HStack(spacing:16) {
            Text(title).lineLimit(1).frame(width:145,alignment:.leading).help(title)
            Meter(percent:percent,color:color)
            Text("\(percent)%").monospacedDigit().foregroundStyle(.secondary).frame(width:44,alignment:.trailing)
            Text(durationText(seconds)).monospacedDigit().frame(width:145,alignment:.trailing)
        }
    }
}

private struct TimeDetail: View {
    @EnvironmentObject var store: Store
    let row: TimeRow
    func preciseTime(_ date:Date) -> String {
        date.clock + String(format:":%02d",Calendar.current.component(.second,from:date))
    }
    var body: some View {
        let entry = row.entry
        let label = entry.source == .manual ? tr("补录", "Manual") : entry.source == .timer ? tr("正计时", "Stopwatch") : tr("番茄钟", "Pomodoro")
        let endDay = entry.start.day == entry.end.day ? "" : entry.end.shortDay + " "
        let timeLabel = "\(entry.start.shortDay) \(preciseTime(entry.start)) – \(endDay)\(preciseTime(entry.end)) · \(label)"
        let amount = (entry.seconds == row.seconds ? "" : tr("本期 ", "This period ")) + durationText(row.seconds)
        HStack {
            VStack(alignment:.leading,spacing:5) {
                Text(row.project.title + " / " + row.work.title).font(.headline).lineLimit(1)
                Text(timeLabel)
                    .foregroundStyle(.secondary)
                if !entry.note.isEmpty { Text(entry.note).textSelection(.enabled) }
            }
            Spacer()
            Text(amount).monospacedDigit()
            if !row.project.archived {
                Button { store.removeTime(row) } label: { Image(systemName:"trash") }
                    .buttonStyle(.borderless).help(tr("删除整段工时", "Delete full entry"))
            }
        }
    }
}
