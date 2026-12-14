import Foundation

struct Release: Identifiable, Codable {
    var id = UUID()
    var name = ""
    var goal = ""
    var due: Date?
    var shipped: Date?
}

struct NotebookEntry: Identifiable, Codable {
    var id = UUID()
    var title = ""
    var body = ""
    var projectID: UUID?
    var idea = false
    var edited = Date()
}

extension Work {
    func planned(_ date: Date) -> Bool { days?.contains { $0.day == date.day } == true }
    mutating func schedule(_ date: Date, included: Bool) {
        var set = Set((days ?? []).map(\.day))
        if included { set.insert(date.day) } else { set.remove(date.day) }
        days = set.sorted()
    }
}

extension Project {
    var versions: [Release] { releases ?? [] }
    mutating func removeVersion(_ id: UUID) {
        releases?.removeAll { $0.id == id }
        for i in tasks.indices where tasks[i].releaseID == id { tasks[i].releaseID = nil }
    }
    func scope(_ release: Release, plan: Plan) -> [Work] {
        plan.leaves.filter { $0.releaseID == release.id }
    }
}

extension Book {
    var entries: [NotebookEntry] { notes ?? [] }
    mutating func put(_ note: NotebookEntry) {
        var list = entries
        list.removeAll { $0.id == note.id }
        list.insert(note,at:0)
        notes = list
    }
    mutating func turnIntoTask(_ entry: NotebookEntry, in project: UUID) -> UUID? {
        guard let index = projects.firstIndex(where: { $0.id == project && !$0.archived }),
              let stage = projects[index].stages.first, entry.idea,
              entries.contains(where: { $0.id == entry.id && $0.idea }) else { return nil }
        let work = Work(title:entry.title,stageID:stage.id,detail:entry.body)
        projects[index].put(work)
        var note = entry
        note.idea = false
        note.edited = .now
        note.projectID = project
        put(note)
        return work.id
    }
    mutating func eraseProject(_ id: UUID) {
        projects.removeAll { $0.id == id }
        notes = entries.map { source in
            var note = source
            if note.projectID == id { note.projectID = nil }
            return note
        }
    }
}

extension Date {
    var weekdayIndex: Int { (Calendar.current.component(.weekday,from:self) + 5) % 7 }
    var monday: Date { day.offset(-weekdayIndex) }
    var monthStart: Date { Calendar.current.dateInterval(of:.month,for:self)!.start }
    func nextMonth(_ by: Int) -> Date { Calendar.current.date(byAdding:.month,value:by,to:monthStart)! }
    var weekdayText: String { [tr("一", "Mon"),tr("二", "Tue"),tr("三", "Wed"),tr("四", "Thu"),tr("五", "Fri"),tr("六", "Sat"),tr("日", "Sun")][weekdayIndex] }
    var monthText: String {
        let c = Calendar.current.dateComponents([.year,.month],from:self)
        return tr("\(c.year!)年\(c.month!)月", "\(c.year!)–\(c.month!)")
    }
    var dayNumber: Int { Calendar.current.component(.day,from:self) }
}

struct LogItem: Identifiable {
    let project: Project
    let task: Work
    let entry: Update
    var id: UUID { entry.id }
}
struct AgendaItem: Identifiable {
    let p: Project
    let plan: Plan
    let task: Work
    var id: UUID { task.id }
    func matches(_ query: String) -> Bool { task.matches(query) || p.title.localizedCaseInsensitiveContains(query.clean) }
}

struct Activity {
    var items = [AgendaItem]()
    var agenda = [Date:[AgendaItem]]()
    var logs = [Date:[LogItem]]()
    var targets = [Date:[String]]()
    init(_ book: Book, project: UUID? = nil) {
        for p in book.projects where project == nil || p.id == project {
            for w in p.tasks {
                for e in w.history {
                    logs[e.time.day,default:[]].append(LogItem(project:p,task:w,entry:e))
                }
            }
            guard !p.archived else { continue }
            if let date = p.due { targets[date.day,default:[]].append(p.title + tr(" · 项目目标", " · Project goal")) }
            for stage in p.stages {
                if let date = stage.due { targets[date.day,default:[]].append(p.title + " · " + stage.title) }
            }
            for v in p.versions {
                if let date = v.shipped ?? v.due {
                    targets[date.day,default:[]].append(p.title + " · " + v.name + (v.shipped == nil ? tr(" 计划发布", " Planned release") : tr(" 已发布", " Released")))
                }
            }
            let plan = p.plan
            for w in plan.leaves {
                let item = AgendaItem(p:p,plan:plan,task:w)
                items.append(item)
                var dates = Set((w.days ?? []).map(\.day))
                if let start = w.start { dates.insert(start.day) }
                if let end = w.due { dates.insert(end.day) }
                for day in dates { agenda[day,default:[]].append(item) }
            }
        }
        items.sort { Work.before($0.task,$1.task) }
        for day in logs.keys { logs[day]?.sort { $0.entry.time > $1.entry.time } }
    }
    func on(_ date: Date) -> [AgendaItem] { (agenda[date.day] ?? []).sorted { Work.before($0.task,$1.task) } }
    func week(_ date: Date) -> [LogItem] {
        (0..<7).flatMap { logs[date.monday.offset($0)] ?? [] }.sorted { $0.entry.time < $1.entry.time }
    }
}

struct WeeklyReport {
    let start: Date
    var finished = [String]()
    var advanced = [String]()
    var other = [String]()
    var issues = [String]()
    var followups = [String]()
    var count: Int
    init(_ activity: Activity, date: Date) {
        start = date.monday
        let entries = activity.week(date)
        count = entries.count
        let groups = Dictionary(grouping:entries,by:{ $0.task.id })
        for group in groups.values {
            guard let first = group.first, let last = group.last else { continue }
            let title = last.project.title + " / " + last.task.title
            let change = "\(first.entry.from)% → \(last.entry.to)%"
            let comments = group.map { $0.entry.note }.filter { !$0.isEmpty }.joined(separator:"  ")
            let line = title + "（" + change + "） " + comments
            if last.entry.to == 100 { finished.append(line) } else {
                if last.entry.to > first.entry.from { advanced.append(line) } else { other.append(line) }
                if !last.entry.block.isEmpty { issues.append(title + " · " + last.entry.block) }
                if !last.entry.next.isEmpty { followups.append(title + " · " + last.entry.next) }
            }
        }
        finished.sort(); advanced.sort(); other.sort(); issues.sort(); followups.sort()
    }
    var sections: [(String,[String])] {
        [(tr("已完成", "Completed"),finished),(tr("持续推进", "In progress"),advanced),(tr("其他更新", "Other updates"),other),(tr("未解决的阻碍", "Open blockers"),issues),(tr("下一步", "Next step"),followups)]
    }
    var markdown: String {
        var lines = [tr("# 工作周报  ", "# Weekly report  ") + start.shortDay + " – " + start.offset(6).shortDay]
        for (name,linesInSection) in sections where !linesInSection.isEmpty {
            lines += ["","## " + name] + linesInSection.map { "- " + $0 }
        }
        return lines.joined(separator:"\n")
    }
}
