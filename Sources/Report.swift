import Foundation

enum ReportType: String, CaseIterable {
    case day = "日报", week = "周报", month = "月报", project = "项目复盘", year = "年度回顾"
    func range(_ date:Date,offset:Int = 0) -> Range<Date> {
        switch self {
        case .day: return TimePeriod.day.range(date,offset:offset)
        case .week: return TimePeriod.week.range(date,offset:offset)
        case .month: return TimePeriod.month.range(date,offset:offset)
        case .year:
            let cal = Calendar.current
            let start = cal.dateInterval(of:.year,for:date)!.start
            return cal.date(byAdding:.year,value:offset,to:start)!..<cal.date(byAdding:.year,value:offset+1,to:start)!
        case .project: return Date.distantPast..<Date.distantFuture
        }
    }
}

struct Report {
    let title: String
    let projectID: UUID?
    let kind: ReportType
    let period: String
    let stats: TimeStats
    let finished: Int
    let activeDays: Int
    let sections: [(String,[String])]
    let months: [Int]
    let taskRows: [[String]]
    var markdown: String {
        var lines = ["# " + title,period,"",tr("工时 \(durationText(stats.total)) · 完成 \(finished) 项 · 活跃 \(activeDays) 天", "Time \(durationText(stats.total)) · Completed \(finished) · Active days \(activeDays)")]
        for (heading,items) in sections {
            lines += ["","## " + heading] + items.map { "- " + $0 }
        }
        return lines.joined(separator:"\n")
    }
    static func date(_ d:Date,time:Bool = false) -> String {
        let c = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second],from:d)
        let day = String(format:"%04d-%02d-%02d",c.year!,c.month!,c.day!)
        return time ? day + String(format:" %02d:%02d:%02d",c.hour!,c.minute!,c.second!) : day
    }
    init(_ book:Book,kind:ReportType,date:Date,project:UUID?,today:Date = .now) {
        self.kind = kind
        let projects = book.projects.filter { project == nil || $0.id == project }
        projectID = project
        let range = kind.range(date)
        let full = kind == .project
        let year = kind == .year
        let prefix = project == nil ? tr("全部项目", "All projects") : projects.first?.title ?? tr("项目", "Project")
        title = prefix + " · " + localizedLabel(kind.rawValue)
        period = full ? tr("全部已记录时间", "All recorded time") : Self.date(range.lowerBound) + tr(" 至 ", " to ") + Self.date(range.upperBound.offset(-1))
        let data = TimeStats(book,range:range,project:project)
        stats = data
        let asOf = min(today.day,range.upperBound.offset(-1))
        var days = Set<Date>(), first:Date?, last:Date?
        var monthly = Array(repeating:0,count:12)
        var result = [(String,[String])]()
        var done = [String](), changed = [String](), stuck = [String](), late = [String](), plans = [String]()
        var resolved = [String](), categories = [String:Int]()
        var rows = [[String]](), stages = [(String,Int)](), costs = [(String,Int)]()
        var completedProjects = [String](), estimates = 0, actual = 0, estimatedCount = 0
        func mark(_ day:Date) {
            days.insert(day)
            first = min(first ?? day,day)
            last = max(last ?? day,day)
        }
        for row in data.rows {
            var start = max(row.entry.start,range.lowerBound)
            let end = min(row.entry.end,range.upperBound)
            while start < end {
                mark(start.day)
                let next = min(end,start.day.offset(1))
                guard next > start else { break }
                if year {
                    let m = Calendar.current.component(.month,from:start)
                    if (1...12).contains(m) { monthly[m-1] += Int(next.timeIntervalSince(start)) }
                }
                start = next
            }
        }
        for p in projects {
            let plan = p.plan
            for stage in p.stages {
                let spent = data.byStage[stage.id] ?? 0
                if full || spent > 0 { stages.append((p.title+" / "+stage.title,spent)) }
            }
            var projectEnd:Date?, allDone = !plan.leaves.isEmpty
            for w in p.tasks {
                let history = w.history.filter { $0.time < range.upperBound }
                let updates = history.filter { $0.time >= range.lowerBound }
                for entry in updates { mark(entry.time.day) }
                let seconds = data.byTask[w.id] ?? 0
                let name = (project == nil ? p.title+" / " : "") + w.title
                if full || year {
                    if seconds > 0 { categories[w.tags.first ?? tr("未分类", "Uncategorized"),default:0] += seconds }
                    var issue = ""
                    for entry in history {
                        if !issue.isEmpty && entry.block.clean.isEmpty && range.contains(entry.time) {
                            let solution = entry.note.clean.isEmpty ? tr("解除时未填写说明", "Resolved without notes") : entry.note.clean
                            resolved.append(name+" · "+issue+" · "+Self.date(entry.time)+tr(" 解除 · ", " Resolved · ")+solution)
                        }
                        issue = entry.block.clean
                    }
                }
                let leaf = !plan.summary(w)
                let percent = history.last?.to ?? 0
                let end = history.last { $0.to == 100 && $0.from < 100 }?.time
                if leaf {
                    if percent != 100 { allDone = false }
                    else if let end { projectEnd = max(projectEnd ?? end,end) }
                }
                let deadline = w.due?.day
                let scheduled = (w.days ?? []).contains { range.contains($0.day) }
                let inPeriod = full || !updates.isEmpty || seconds > 0 || scheduled || deadline.map(range.contains) == true
                let overdue = leaf && deadline.map { due in
                    due < (percent == 100 ? end?.day ?? asOf : asOf) && (percent != 100 || (end ?? .distantPast) >= range.lowerBound)
                } == true
                let block = history.last?.block.clean ?? ""
                let next = history.last?.next.clean ?? ""
                let pending = leaf && !p.archived && percent < 100
                if overdue && (!p.archived || inPeriod), let due = deadline {
                    late.append(name + " · " + Self.date(due) + (percent == 100 ? tr(" 到期，已延期完成", " due, completed late") : tr(" 到期，尚未完成", " due, still open")) + (block.isEmpty ? "" : " · "+block))
                }
                if pending && !block.isEmpty { stuck.append(name+" · "+block) }
                if pending && asOf == today.day && block.isEmpty {
                    let waits = plan.waiting(w)
                    if !waits.isEmpty { stuck.append(name+tr(" · 等待 ", " · Waiting for ")+waits.map(\.title).joined(separator:tr("、", ", "))) }
                }
                if pending && !next.isEmpty { plans.append(name+" · "+next) }
                if !full && pending && next.isEmpty {
                    let upcoming = kind.range(date,offset:1)
                    if (w.days ?? []).contains(where:{ upcoming.contains($0.day) }) || deadline.map(upcoming.contains) == true {
                        plans.append(name)
                    }
                }
                guard inPeriod || overdue else { continue }
                let from = updates.first?.from ?? percent
                let summary = updates.compactMap { $0.note.clean.isEmpty ? nil : $0.note.clean }.joined(separator:"；")
                let line = "\(name) · \(from)% → \(percent)%" + (summary.isEmpty ? "" : " · " + summary)
                if leaf && percent == 100 && end.map(range.contains) == true { done.append(line) }
                else if !updates.isEmpty { changed.append(line) }
                if full && leaf, let m = w.estimateMinutes {
                    estimates += m*60; actual += seconds; estimatedCount += 1
                }
                if seconds > 0 { costs.append((name,seconds)) }
                let estimate = w.estimateMinutes.map(String.init) ?? ""
                rows.append([p.title,p.stage(w.stageID),w.title,leaf ? tr("任务", "Task") : tr("父任务自身记录", "Parent task entries"),
                             String(from),String(percent),estimate,String(seconds),deadline.map { Self.date($0) } ?? "",
                             overdue ? tr("是", "Yes") : tr("否", "No"),block,next,summary,w.tags.joined(separator:tr("、", ", "))])
            }
            if allDone, let end = projectEnd, range.contains(end) { completedProjects.append(p.title+" · "+Self.date(end)) }
        }
        finished = done.count
        activeDays = days.count
        months = year ? monthly : []
        taskRows = rows
        func add(_ heading:String,_ entries:[String]) {
            result.append((heading,entries.isEmpty ? [tr("暂无记录", "No entries")] : entries))
        }
        func ranked(_ list:[(String,Int)]) -> [String] {
            list.sorted { $0.1 > $1.1 }.map { name,value in
                let share = data.total == 0 ? "" : " · \(Int((Double(value)*100/Double(data.total)).rounded()))%"
                return name + " · " + durationText(value) + share
            }
        }
        if full {
            var lines = [String]()
            if let p = projects.first {
                lines.append(tr("当前进度 \(p.tasks.progress)% · \(p.plan.leaves.count) 项底层任务", "Progress \(p.tasks.progress)% · Leaf tasks: \(p.plan.leaves.count)"))
                if !p.goal.isEmpty { lines.append(tr("项目目标 · ", "Goal · ")+p.goal) }
            }
            if let first, let last {
                let span = (Calendar.current.dateComponents([.day],from:first,to:last).day ?? 0) + 1
                lines.append(tr("首次至最近记录 · \(Self.date(first)) 至 \(Self.date(last))，跨度 \(span) 天", "First to latest · \(Self.date(first)) to \(Self.date(last)), \(span) days"))
                lines.append(tr("每个活跃日平均 ", "Average per active day ") + durationText(data.total/max(1,days.count)))
            }
            lines += completedProjects.isEmpty ? [tr("完成日期 · 尚未全部完成", "Completion date · Still open")] : [tr("全部完成 · ", "Completed · ")+completedProjects[0]]
            if estimatedCount > 0 {
                let gap = actual - estimates
                lines.append(tr("已估时的 \(estimatedCount) 项 · 预计 \(durationText(estimates))，实际 \(durationText(actual))，", "Estimated tasks: \(estimatedCount) · Planned \(durationText(estimates)), actual \(durationText(actual)), ") +
                             (gap == 0 ? tr("与预计一致", "on estimate") : (gap > 0 ? tr("超出 ", "Over by ") : tr("少用 ", "under by ")) + durationText(abs(gap))))
            } else { lines.append(tr("未填写预计用时，暂不计算偏差", "No estimates available for comparison")) }
            add(tr("项目概况", "Project summary"),lines)
        } else {
            let previous = TimeStats(book,range:kind.range(date,offset:-1),project:project)
            let delta = data.total-previous.total
            add(tr("投入对比", "Time comparison"),[tr("上期 ", "Previous ") + durationText(previous.total) + tr(" · 本期", " · Current ") + (delta == 0 ? tr("持平", "Unchanged") : (delta > 0 ? tr("多 ", "More by ") : tr("少 ", "Less by ")) + durationText(abs(delta))),
                          tr("专注 ", "Focus ") + durationText(data.total-data.manual) + tr(" · 补录 ", " · Manual ") + durationText(data.manual)])
            add(tr("项目工时", "Project time"),ranked(projects.compactMap { p in data.byProject[p.id].map { (p.title,$0) } }))
        }
        if year {
            add(tr("完成项目 · \(completedProjects.count) 个", "Completed projects · \(completedProjects.count)"),completedProjects)
            add(tr("每月工时", "Monthly time"),monthly.enumerated().map { tr("\($0.offset+1) 月 · ", "Month \($0.offset+1) · ") + durationText($0.element) })
        }
        if full || year {
            add(tr("阶段投入", "Time by stage"),ranked(stages))
            add(tr("工作类型 · 按首个标签归类", "Work type · First tag"),ranked(categories.map { ($0.key,$0.value) }))
            add(tr("已解除的阻碍与当时记录", "Resolved blockers and notes"),resolved)
            add(tr("耗时最多的任务", "Most time spent"),Array(ranked(costs).prefix(10)))
        }
        add(tr("已完成 · \(done.count) 项", "Completed · \(done.count)"),done)
        add(tr("推进与其他更新", "Progress and other changes"),changed)
        add(tr("延期 · \(late.count) 项", "Late · \(late.count)"),late)
        add(tr("未解决的阻碍", "Open blockers"),stuck)
        add(tr("下一步", "Next step"),plans)
        if full || year { add(tr("复盘笔记", "Review notes"),[tr("有效做法（待填写）", "What worked (add notes)"),tr("问题与解决方案（待填写）", "Problems and solutions (add notes)"),tr("下次改进（待填写）", "What to improve (add notes)")]) }
        add(tr("统计说明", "Method"),[tr("按当前项目结构与任务归属汇总，包含已归档项目。活跃日指有进展记录或已保存工时的日期。仅统计已保存工时，跨日记录按本地日期拆分。完成按期末仍完成的底层任务计算。延期按当前截止日判断。", "Uses current project structure and assignments including archived projects. Active days have progress or saved time. Saved time is split at local midnight. Completed leaf tasks are counted at period end. Delays use current due dates.")])
        sections = result
    }

    static func csv(_ rows:[[String]]) -> String {
        func escape(_ value:String) -> String {
            let safe = value.clean.first.map { "=+-@".contains($0) } == true ? "'" + value : value
            return "\"" + safe.replacingOccurrences(of:"\"",with:"\"\"") + "\""
        }
        return "\u{feff}" + rows.map { $0.map(escape).joined(separator:",") }.joined(separator:"\r\n") + "\r\n"
    }
    var tasksCSV: String {
        Self.csv([[tr("项目", "Project"),tr("阶段", "Stage"),tr("任务", "Task"),tr("类型", "Type"),tr("期初进度%", "Initial %"),tr("期末进度%", "Final %"),tr("任务预计分钟", "Estimate (min)"),tr("本期秒数", "Seconds in period"),tr("截止日", "Due date"),tr("延期", "Late"),tr("阻碍", "Blocker"),tr("下一步", "Next step"),tr("进展", "Progress"),tr("标签", "Tags")]] + taskRows)
    }
    var timeCSV: String {
        let rows = stats.rows.map { row -> [String] in
            let source = row.entry.source == .manual ? tr("补录", "Manual") : row.entry.source == .timer ? tr("正计时", "Stopwatch") : tr("番茄钟", "Pomodoro")
            return [row.project.title,row.project.stage(row.work.stageID),row.work.title,Self.date(row.entry.start,time:true),Self.date(row.entry.end,time:true),String(row.seconds),source,row.entry.note]
        }
        return Self.csv([[tr("项目", "Project"),tr("阶段", "Stage"),tr("任务", "Task"),tr("原始开始", "Original start"),tr("原始结束", "Original end"),tr("本期秒数", "Seconds in period"),tr("来源", "Source"),tr("备注", "Notes")]] + rows)
    }
}
