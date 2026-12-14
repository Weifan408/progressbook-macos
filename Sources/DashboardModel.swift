import Foundation

// All comparisons are local calendar days. Dashboard queries never mutate a Book.
struct DeskTask: Identifiable {
    let item: AgendaItem
    let today: Date
    let unlocks: Int
    let remaining: Int?
    var id: UUID { item.id }
    var work: Work { item.task }
    let due: Date?
    let scheduled: Bool
    let sortID: String
    var waiting: Bool { item.plan.blocked(work) }
    var future: Bool { (work.start?.day ?? .distantPast) > today }
    var dueNow: Bool { (due ?? .distantFuture) <= today }
    var eligible: Bool { !work.done && !waiting && !future }
    var urgency: Int {
        if let due, due < today { return 0 }
        if due == today { return 1 }
        if scheduled { return 2 }
        return 3
    }
    var deadline: String {
        guard let due else { return "" }
        if due == today { return tr("今天截止", "Due today") }
        if due < today { return tr("已逾期 · ", "Overdue · ") + due.shortDay }
        return due.shortDay + tr(" 截止", " Due ")
    }
    var blocker: String {
        if work.blocked { return work.history.last?.block ?? "" }
        return tr("等待 ", "Waiting for ") + item.plan.waiting(work).map(\.title).joined(separator:tr("、", ", "))
    }
    var reason: String {
        var pieces = [String]()
        if dueNow { pieces.append(deadline) }
        if scheduled { pieces.append(tr("今日计划", "Today’s plan")) }
        if work.priority == .high { pieces.append(tr("高优先级", "High priority")) }
        if unlocks > 0 { pieces.append(tr("关联 \(unlocks) 项后续任务", "Dependent tasks: \(unlocks)")) }
        if !dueNow && due != nil { pieces.append(deadline) }
        if work.started { pieces.append(tr("已开始", "Started")) }
        if pieces.isEmpty { pieces.append(tr("可直接开始", "Ready")) }
        return pieces.prefix(3).joined(separator:" · ")
    }
    var budget: String {
        guard let remaining else { return tr("未估时", "No estimate") }
        if remaining < 0 { return tr("超出预计 ", "Over estimate ") + durationText(-remaining) }
        if remaining == 0 { return tr("已用完预计时间", "Estimate used up") }
        return tr("预计剩余 ", "Remaining ") + durationText(remaining)
    }
    var group: Int { waiting ? 2 : future ? 1 : 0 }

    static func ranked(_ items:[AgendaItem],day:Date) -> [DeskTask] {
        let pending = items.filter { !$0.task.done }
        var neededBy = [UUID:Set<UUID>]()
        for item in pending {
            for dependency in item.plan.waiting(item.task) {
                neededBy[dependency.id,default:[]].insert(item.id)
            }
        }
        return pending.map { item in
            // A dependency on a summary task also gives its unfinished children priority.
            var dependents = neededBy[item.id] ?? []
            var parent = item.task.parentID
            while let id = parent {
                if let waiting = neededBy[id] { dependents.formUnion(waiting) }
                parent = item.plan.items[id]?.parentID
            }
            let remaining = item.task.estimateMinutes.map { $0*60-item.task.spent }
            return DeskTask(item:item,today:day,unlocks:dependents.count,remaining:remaining,
                            due:item.task.due?.day,scheduled:item.task.planned(day),sortID:item.id.uuidString)
        }.sorted(by:DeskTask.before)
    }

    static func before(_ a:Self,_ b:Self) -> Bool {
        let lhs = (a.urgency,a.work.priority.rank,a.due ?? .distantFuture,-a.unlocks)
        let rhs = (b.urgency,b.work.priority.rank,b.due ?? .distantFuture,-b.unlocks)
        if lhs != rhs { return lhs < rhs }
        func tie(_ item:Self) -> (Int,Int,String) {
            let left = item.remaining.flatMap { $0 > 0 ? $0 : nil } ?? Int.max
            return (-item.work.percent,left,item.sortID)
        }
        return tie(a) < tie(b)
    }
}

struct Workload {
    let tasks: [DeskTask]
    let available: Int
    var needed: Int { tasks.reduce(0) { $0 + max(0,$1.remaining ?? 0) } }
    var missing: Int { tasks.filter { $0.remaining == nil }.count }
    var exhausted: Int { tasks.filter { ($0.remaining ?? 1) <= 0 }.count }
    var excess: Int { max(0,needed-available) }
    var note: String {
        var labels = [String]()
        if excess > 0 { labels.append(tr("超出 ", "Over by ") + durationText(excess)) }
        if missing > 0 { labels.append(tr("\(missing) 项未估时", "Unestimated: \(missing)")) }
        if exhausted > 0 { labels.append(tr("\(exhausted) 项需重新估时", "Re-estimate: \(exhausted)")) }
        return labels.joined(separator:" · ")
    }
}

struct ProjectOutlook: Identifiable {
    let project: Project
    let forecast: Date?
    let remaining: Int
    let missing: Int
    let capacityRisk: Bool
    let late: Bool
    var id: UUID { project.id }
    var risk: Bool { late || capacityRisk || ((forecast ?? .distantPast) > (project.due?.day ?? .distantFuture)) }
    var status: String {
        if late { return tr("已过项目截止日", "Project overdue") }
        if capacityRisk { return tr("截止前可用时间不足", "Insufficient time before deadline") }
        if risk { return tr("按近期进度可能延期", "Recent pace suggests a delay") }
        return ""
    }
    init(_ project:Project, tasks:[DeskTask], day:Date, capacity:Int, spent:Int) {
        self.project = project
        let load = Workload(tasks:tasks,available:0)
        remaining = load.needed
        missing = load.missing + load.exhausted
        late = (project.due?.day ?? .distantFuture) < day
        if let deadline = project.due?.day, !late {
            let days = Calendar.current.dateComponents([.day],from:day,to:deadline).day ?? 0
            capacityRisk = load.needed > max(0,capacity-spent) + days * capacity
        } else { capacityRisk = false }

        // Use net weighted progress, including reversals. Fewer than three
        // days of changes is too little evidence to show an extrapolated date.
        var pointsLeft = 0, earned = 0
        var changed = Set<Date>()
        let window = day.offset(-13)..<day.offset(1)
        for w in tasks.first?.item.plan.leaves ?? project.plan.leaves {
            pointsLeft += (100-w.percent) * w.points
            for e in w.history where window.contains(e.time) && e.to != e.from {
                earned += (e.to-e.from) * w.points
                changed.insert(e.time.day)
            }
        }
        if earned > 0 && changed.count >= 3 && pointsLeft > 0 {
            let days = Int(ceil(14 * Double(pointsLeft) / Double(earned)))
            forecast = days <= 3650 ? day.offset(days) : nil
        } else { forecast = nil }
    }
}

struct Dashboard {
    let today: Date
    let tasks: [DeskTask]
    let ready: [DeskTask]
    let daily: Workload
    let weekly: Workload
    let completed: [AgendaItem]
    let projects: [ProjectOutlook]
    let recent: [LogItem]
    let focused: Int
    let weekHours: Int
    let todayHours: Int
    let overruns: [AgendaItem]

    init(_ book:Book,day:Date,hours:Int) {
        let day = day.day
        today = day
        // The dashboard only needs five updates, not the full journal and calendar.
        var items = [AgendaItem]()
        var latest = [LogItem]()
        for p in book.active {
            let plan = p.plan
            for work in plan.leaves { items.append(AgendaItem(p:p,plan:plan,task:work)) }
            for work in p.tasks {
                for update in work.history {
                    if latest.count == 5 && update.time <= latest[4].entry.time { continue }
                    let index = latest.firstIndex { update.time > $0.entry.time } ?? latest.count
                    latest.insert(LogItem(project:p,task:work,entry:update),at:index)
                    if latest.count > 5 { latest.removeLast() }
                }
            }
        }
        recent = latest
        let stats = TimeStats(book,range:TimePeriod.day.range(day))
        let spent = stats.total
        todayHours = spent
        focused = spent - stats.manual
        weekHours = TimeStats(book,range:TimePeriod.week.range(day)).total
        let capacity = min(24,max(1,hours)) * 3600
        let available = max(0,capacity-spent)
        let all = DeskTask.ranked(items,day:day)
        tasks = all
        ready = all.filter(\.eligible)
        daily = Workload(tasks:all.filter { $0.scheduled || $0.dueNow },available:available)
        let until = day.monday.offset(7)
        let weekTasks = all.filter { task in
            (task.due ?? .distantFuture) < until || (task.work.days ?? []).contains { day <= $0 && $0 < until }
        }
        weekly = Workload(tasks:weekTasks,available:available + capacity * (6-day.weekdayIndex))
        completed = items.filter { item in
            item.task.done && item.task.history.last(where:{ $0.to == 100 && $0.from < 100 })?.time.day == day
        }
        overruns = items.filter { item in
            guard let m = item.task.estimateMinutes else { return false }
            return item.task.spent > m * 60
        }.sorted { $0.task.spent - ($0.task.estimateMinutes ?? 0)*60 > $1.task.spent - ($1.task.estimateMinutes ?? 0)*60 }
        let groups = Dictionary(grouping:all,by:{ $0.item.p.id })
        projects = book.active.compactMap { p -> ProjectOutlook? in
            guard let pending = groups[p.id] else { return nil }
            return ProjectOutlook(p,tasks:pending,day:day,capacity:capacity,spent:spent)
        }.sorted { a,b in
            if a.risk != b.risk { return a.risk }
            return (a.project.due ?? .distantFuture) < (b.project.due ?? .distantFuture)
        }
    }
}

// Reconstruct end-of-day progress with today's leaf membership and weights.
struct TrendSeries {
    let days: [Date]
    var seconds: [Int]
    var completions: [Int]
    var progress: [Int]
    var dayParts = [0,0,0,0]
    var hasTasks = false
    init(_ projects:[Project],day:Date,count:Int) {
        let n = max(1,min(count,31))
        let dates = (0..<n).map { day.day.offset($0+1-n) }
        days = dates
        let start = dates[0], end = day.day.offset(1)
        let indices = Dictionary(uniqueKeysWithValues:dates.enumerated().map { ($1,$0) })
        var changes = Array(repeating:0,count:n)
        seconds = changes; completions = changes; progress = changes
        var base = 0, weight = 0
        let calendar = Calendar.current
        var slots = [(Int,Int,Range<Date>)]()
        for (index,date) in dates.enumerated() {
            let t = [0,6,12,18].map { calendar.date(bySettingHour:$0,minute:0,second:0,of:date) ?? date } + [date.offset(1)]
            for j in 0..<4 where t[j+1] > t[j] { slots.append((index,j,t[j]..<t[j+1])) }
        }
        for p in projects {
            let parents = Set(p.tasks.compactMap(\.parentID))
            for w in p.tasks where !parents.contains(w.id) {
                weight += w.points
                var finished = Set<Int>()
                for entry in w.history {
                    let delta = (entry.to-entry.from)*w.points
                    if entry.time < start { base += delta }
                    else if let i = indices[entry.time.day] {
                        changes[i] += delta
                        if entry.to == 100 && entry.from < 100 { finished.insert(i) }
                    }
                }
                for i in finished { completions[i] += 1 }
            }
            for w in p.tasks {
                for entry in w.times where entry.end > start && entry.start < end {
                    for (i,j,slot) in slots where entry.start < slot.upperBound && entry.end > slot.lowerBound {
                        let amount = entry.seconds(in:slot)
                        seconds[i] += amount
                        dayParts[j] += amount
                    }
                }
            }
        }
        hasTasks = weight > 0
        for i in 0..<n {
            base += changes[i]
            progress[i] = weight == 0 ? 0 : base / weight
        }
    }
}
