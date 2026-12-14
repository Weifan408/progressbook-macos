import Foundation

extension Date {
    // Book serializes ISO 8601 timestamps to whole seconds.
    var tick: Date { Date(timeIntervalSince1970:floor(timeIntervalSince1970)) }
}

func durationText(_ seconds: Int) -> String {
    let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
    if h > 0 { return tr("\(h) 小时", "\(h) h") + (m > 0 ? tr(" \(m) 分", " \(m) min") : "") + (s > 0 ? tr(" \(s) 秒", " \(s) s") : "") }
    if m > 0 { return tr("\(m) 分", "\(m) min") + (s > 0 ? tr(" \(s) 秒", " \(s) s") : "") }
    return tr("\(s) 秒", "\(s) s")
}

enum TimeSource: String, Codable { case timer, tomato, manual }

struct TimeEntry: Identifiable, Codable {
    var id = UUID()
    let start: Date
    let end: Date
    let source: TimeSource
    let note: String
    var seconds: Int { Int(end.timeIntervalSince(start)) }
    func seconds(in range: Range<Date>) -> Int {
        max(0,Int(min(end,range.upperBound).timeIntervalSince(max(start,range.lowerBound))))
    }
}

extension Work {
    var times: [TimeEntry] { timeEntries ?? [] }
    var spent: Int { times.reduce(0) { $0 + $1.seconds } }
    var comparison: String {
        let actual = tr("实际 ", "Actual ") + durationText(spent)
        guard let minutes = estimateMinutes else { return actual }
        let delta = minutes * 60 - spent
        let status = delta == 0 ? tr("符合预计", "On estimate") : (delta > 0 ? tr("剩余 ", "Left ") : tr("超出 ", "Over by ")) + durationText(abs(delta))
        return tr("预计 ", "Estimate ") + durationText(minutes * 60) + " · " + actual + " · " + status
    }
}

struct FocusSession: Codable {
    var id = UUID()
    let taskID: UUID
    let limit: Int?
    private(set) var segments = [TimeEntry]()
    private(set) var since: Date?

    init(taskID:UUID, minutes:Int?, now:Date) {
        self.taskID = taskID
        limit = minutes.map { $0 * 60 }
        since = now.tick
    }
    var saved: Int { segments.reduce(0) { $0 + $1.seconds } }
    func current(_ now:Date) -> TimeEntry? {
        guard let since else { return nil }
        let end = limit.map { min(now.tick,since.addingTimeInterval(Double($0 - saved))) } ?? now.tick
        guard end > since else { return nil }
        return TimeEntry(id:id,start:since,end:end,source:limit == nil ? .timer : .tomato,note:"")
    }
    func elapsed(_ now:Date) -> Int { saved + (current(now)?.seconds ?? 0) }
    func complete(_ now:Date) -> Bool { limit == elapsed(now) }
    func display(_ now:Date) -> String {
        let time = elapsed(now)
        let count = limit.map { max(0,$0 - time) } ?? time
        return String(format:"%02d:%02d:%02d",count/3600,(count/60)%60,count%60)
    }
    mutating func pause(_ now:Date) {
        if var entry = current(now) {
            entry.id = UUID()
            segments.append(entry)
        }
        since = nil
    }
    mutating func resume(_ now:Date) {
        guard since == nil, !complete(now), now.tick >= (segments.last?.end ?? .distantPast) else { return }
        since = now.tick
    }
    // A checkpoint only belongs to the specific running leg which wrote it.
    var checkpointKey: String? { since.map { "focus.\(id.uuidString).\($0.timeIntervalSince1970)" } }
    mutating func recover(checkpoint:Date?, now:Date) {
        guard let since else { return }
        pause(max(since,min(checkpoint ?? since,now)))
    }
}

enum TimeIssue: LocalizedError {
    case active, overlap, future, invalid, empty
    var errorDescription: String? {
        switch self {
        case .active: return tr("请先在「专注」中结束当前计时，再进行此操作。", "End the timer in Focus first.")
        case .overlap: return tr("这段时间与已有工时重叠，请调整起止时间。", "Time overlaps another entry. Adjust the range.")
        case .future: return tr("结束时间不能晚于现在。", "End time cannot be in the future.")
        case .invalid: return tr("请检查计时任务和时间范围。", "Check the task and time range.")
        case .empty: return tr("尚未满 1 秒，可选择放弃本次计时。", "Under 1 second. You can discard this session.")
        }
    }
}

extension Book {
    func target(_ id:UUID) -> (Project,Work)? {
        for p in projects {
            if let w = p.tasks.first(where:{ $0.id == id }) { return (p,w) }
        }
        return nil
    }
    func canFocus(_ id:UUID) -> Bool {
        guard let (p,w) = target(id) else { return false }
        return !p.archived && !w.done && !p.plan.summary(w)
    }
    var allTimes: [TimeEntry] { projects.flatMap { $0.tasks.flatMap(\.times) } }
    func validateTime() throws {
        var entries = allTimes
        if let t = timer {
            guard canFocus(t.taskID) else { throw TimeIssue.active }
            if let limit = t.limit {
                guard (60...7200).contains(limit), limit % 60 == 0, t.saved <= limit else { throw TimeIssue.invalid }
            }
            var previousEnd = Date.distantPast
            for segment in t.segments {
                guard segment.start >= previousEnd else { throw TimeIssue.invalid }
                previousEnd = segment.end
                guard segment.source == (t.limit == nil ? .timer : .tomato) else { throw TimeIssue.invalid }
            }
            entries += t.segments
            if let since = t.since, entries.contains(where:{ $0.end > since }) { throw TimeIssue.overlap }
        }
        var last = Date.distantPast
        for entry in entries.sorted(by:{ $0.start < $1.start }) {
            guard entry.start < entry.end, entry.start.tick == entry.start, entry.end.tick == entry.end else { throw TimeIssue.invalid }
            guard last <= entry.start else { throw TimeIssue.overlap }
            last = entry.end
        }
    }
    mutating func begin(_ id:UUID, minutes:Int?, now:Date = Date()) throws {
        guard timer == nil else { throw TimeIssue.active }
        guard canFocus(id), (1...120).contains(minutes ?? 1) else { throw TimeIssue.invalid }
        if allTimes.contains(where:{ $0.end > now.tick }) { throw TimeIssue.overlap }
        timer = FocusSession(taskID:id,minutes:minutes,now:now)
    }
    private mutating func appendTimes(_ entries:[TimeEntry], to id:UUID) throws {
        guard let i = projects.firstIndex(where:{ $0.tasks.contains { $0.id == id } }),
              let j = projects[i].tasks.firstIndex(where:{ $0.id == id }) else { throw TimeIssue.invalid }
        let existing = projects[i].tasks[j].times
        projects[i].tasks[j].timeEntries = existing + entries
    }
    mutating func finish(_ now:Date = Date()) throws {
        guard var session = timer else { throw TimeIssue.invalid }
        session.pause(now)
        guard !session.segments.isEmpty else { throw TimeIssue.empty }
        try appendTimes(session.segments,to:session.taskID)
        timer = nil
    }
    mutating func supplement(_ id:UUID, start:Date, end:Date, note:String, now:Date = Date()) throws {
        guard timer == nil else { throw TimeIssue.active }
        guard let (p,w) = target(id), !p.archived, !p.plan.summary(w), start.tick < end.tick else { throw TimeIssue.invalid }
        guard end.tick <= now.tick else { throw TimeIssue.future }
        guard !allTimes.contains(where:{ $0.start < end.tick && start.tick < $0.end }) else { throw TimeIssue.overlap }
        try appendTimes([TimeEntry(start:start.tick,end:end.tick,source:.manual,note:note.clean)],to:id)
    }
}

enum TimePeriod: String, CaseIterable {
    case day = "日", week = "周", month = "月"
    func range(_ date:Date, offset:Int = 0) -> Range<Date> {
        switch self {
        case .day: return date.day.offset(offset)..<date.day.offset(offset+1)
        case .week: return date.monday.offset(7*offset)..<date.monday.offset(7*(offset+1))
        case .month: return date.nextMonth(offset)..<date.nextMonth(offset+1)
        }
    }
}

struct TimeRow: Identifiable {
    let project: Project
    let work: Work
    let entry: TimeEntry
    let seconds: Int
    var id: UUID { entry.id }
}

struct TimeStats {
    var rows = [TimeRow]()
    var total = 0
    var longest = 0
    var manual = 0
    var byProject = [UUID:Int]()
    var byStage = [UUID:Int]()
    var byTask = [UUID:Int]()
    init(_ book:Book, range:Range<Date>, project:UUID? = nil) {
        for p in book.projects where project == nil || p.id == project {
            for w in p.tasks {
                for entry in w.times {
                    let seconds = entry.seconds(in:range)
                    guard seconds > 0 else { continue }
                    total += seconds
                    if entry.source == .manual { manual += seconds } else { longest = max(longest,seconds) }
                    byProject[p.id,default:0] += seconds
                    byStage[w.stageID,default:0] += seconds
                    byTask[w.id,default:0] += seconds
                    rows.append(TimeRow(project:p,work:w,entry:entry,seconds:seconds))
                }
            }
        }
        rows.sort { $0.entry.start > $1.entry.start }
    }
}
