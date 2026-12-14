import Foundation

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Date {
    var day: Date { Calendar.current.startOfDay(for: self) }
    func offset(_ days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
    }
    var shortDay: String {
        let c = Calendar.current.dateComponents([.year,.month,.day], from: self)
        let prefix = c.year == Calendar.current.component(.year, from: .now) ? "" : "\(c.year!)/"
        return tr("\(prefix)\(c.month!)月\(c.day!)日", "\(prefix)\(c.month!)/\(c.day!)")
    }
    var clock: String {
        let c = Calendar.current.dateComponents([.hour,.minute], from: self)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }
}

enum Tint: String, Codable, CaseIterable {
    case blue, teal, orange, purple, pink, green, indigo, red, mint, brown
}
enum Priority: String, Codable, CaseIterable {
    case high = "高", normal = "普通", low = "低"
    var rank: Int { self == .high ? 0 : self == .normal ? 1 : 2 }
}
struct Update: Codable, Identifiable {
    var files: [String]?
    var id = UUID()
    var time = Date()
    var from: Int
    var to: Int
    var note = ""
    var next = ""
    var block = ""
    var started: Bool?
}
struct Work: Codable, Identifiable {
    var id = UUID()
    var title: String
    var stageID: UUID
    var detail = ""
    var priority: Priority = .normal
    var due: Date?
    var history: [Update] = []
    var parentID: UUID?
    var dependencies: [UUID]?
    var start: Date?
    var isMilestone: Bool?
    var effort: Int?
    var estimateMinutes: Int?
    var timeEntries: [TimeEntry]?
    var files: [String]?
    var labels: [String]?
    var recurrence: RepeatRule?
    var days: [Date]?
    var releaseID: UUID?
    var percent: Int { history.last?.to ?? 0 }
    var done: Bool { percent == 100 }
    var blocked: Bool { !done && !(history.last?.block.isEmpty ?? true) }
    var started: Bool { percent > 0 || history.last?.started == true }
    var status: String { done ? tr("已完成", "Completed") : blocked ? tr("受阻", "Blocked") : started ? tr("进行中", "In progress") : tr("待开始", "To do") }
    var overdue: Bool { !done && (due ?? .distantFuture) < Date().day }
    var next: String { history.last?.next ?? "" }
    mutating func record(_ value: Int, _ note: String, next: String = "", block: String = "", time: Date = .now, started: Bool? = nil) {
        let active = started ?? (value == 0 && percent == 0 && self.started)
        history.append(Update(time: time, from: percent, to: value, note: note.clean,
                              next: value == 100 ? "" : next.clean, block: value == 100 ? "" : block.clean, started: value == 0 && active ? true : nil))
    }
    mutating func toggle() {
        if done {
            let previous = history.dropLast().last
            record(previous?.to ?? 0, tr("重新打开任务", "Reopen task"), next: previous?.next ?? "", block: previous?.block ?? "", started: previous?.started)
        } else {
            record(100, tr("完成任务", "Complete task"))
        }
    }
    func matches(_ term: String) -> Bool {
        let query = term.clean
        return query.isEmpty || ([title,detail,next,history.last?.block ?? ""] + tags.map { "#" + $0 }).contains {
            $0.localizedCaseInsensitiveContains(query)
        }
    }
    static func before(_ a: Work, _ b: Work) -> Bool {
        func group(_ w: Work) -> Int {
            if w.done { return 5 }
            if w.blocked { return 4 }
            if w.overdue { return 0 }
            if w.due?.day == Date().day { return 1 }
            return 2
        }
        let left = (group(a), a.priority.rank, a.due ?? .distantFuture, -a.percent)
        let right = (group(b), b.priority.rank, b.due ?? .distantFuture, -b.percent)
        return left < right
    }
}
extension Array where Element == Work {
    var progress: Int {
        let parents = Set(compactMap(\.parentID))
        var amount = Amount()
        for w in self where !parents.contains(w.id) {
            amount.add(Amount(total: w.points, earned: w.points * w.percent))
        }
        return amount.percent
    }
    var completed: Int { filter(\.done).count }
}
struct Stage: Codable, Identifiable {
    var id = UUID()
    var title: String
    var due: Date?
}
struct Project: Codable, Identifiable {
    var id = UUID()
    var title: String
    var goal = ""
    var tint: Tint = .blue
    var due: Date?
    var stages = [Stage(title: tr("第一阶段", "Stage 1"))]
    var tasks: [Work] = []
    var archived = false
    var demo = false
    var releases: [Release]?
    var icon: ProjectSymbol?
    var symbol: ProjectSymbol { icon ?? (demo ? .game : .folder) }
    func stage(_ id: UUID) -> String { stages.first { $0.id == id }?.title ?? "" }
}
enum DataIssue: LocalizedError {
    case invalid
    var errorDescription: String? { tr("数据格式或版本不兼容，原有数据未被覆盖。", "Unsupported format or version. Existing data is unchanged.") }
}
struct Book: Codable {
    var version = 7
    var syncReceipts: [SyncReceipt]?
    var userTemplates: [Project]?
    var deleted: [TrashItem]?
    var timer: FocusSession?
    var notes: [NotebookEntry]?
    var projects: [Project] = []
    var active: [Project] { projects.filter { !$0.archived } }
    func validate() throws {
        var ids = Set<UUID>()
        func unique(_ id: UUID) throws {
            guard ids.insert(id).inserted else { throw DataIssue.invalid }
        }
        guard version == 7 else { throw DataIssue.invalid }
        guard Set(receipts.map(\.id)).count == receipts.count else { throw DataIssue.invalid }
        for item in trash {
            try unique(item.id)
            guard !item.title.clean.isEmpty else { throw DataIssue.invalid }
            switch item.content {
            case .project(let p,_,_): try Book(projects:[p]).validate()
            case .task(let w,_,_,let stage,_,_,_):
                guard w.stageID == stage.id, w.recurrence?.valid != false else { throw DataIssue.invalid }
            case .note: break
            }
        }
        for template in templates {
            try unique(template.id)
            try Book(projects:[template]).validate()
        }
        for note in entries {
            try unique(note.id)
            if note.title.clean.isEmpty { throw DataIssue.invalid }
            if let id = note.projectID, !projects.contains(where: { $0.id == id }) { throw DataIssue.invalid }
        }
        for p in projects {
            try unique(p.id)
            guard !p.title.clean.isEmpty, !p.stages.isEmpty else { throw DataIssue.invalid }
            for s in p.stages {
                try unique(s.id)
                guard !s.title.clean.isEmpty else { throw DataIssue.invalid }
            }
            for v in p.versions {
                try unique(v.id)
                if v.name.clean.isEmpty { throw DataIssue.invalid }
            }
            for t in p.tasks {
                if let id = t.releaseID, !p.versions.contains(where: { $0.id == id }) { throw DataIssue.invalid }
                try unique(t.id)
                if t.recurrence?.valid == false || t.tags.contains(where:{ $0.clean.isEmpty }) { throw DataIssue.invalid }
                if let m = t.estimateMinutes, !(1...999999).contains(m) { throw DataIssue.invalid }
                for entry in t.times { try unique(entry.id) }
                guard !t.title.clean.isEmpty, p.stages.contains(where: { $0.id == t.stageID }) else {
                    throw DataIssue.invalid
                }
                var previous = 0
                for e in t.history {
                    try unique(e.id)
                    guard e.from == previous, (0...100).contains(e.to) else { throw DataIssue.invalid }
                    previous = e.to
                }
            }
            try p.validatePlan()
        }
        if let timer {
            try unique(timer.id)
            for entry in timer.segments { try unique(entry.id) }
        }
        try validateTime()
    }
    func data() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
    static func read(_ url: URL) throws -> Book {
        try decode(Data(contentsOf:url))
    }
    static func decode(_ bytes:Data) throws -> Book {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var book = try decoder.decode(Book.self, from: bytes)
        if [1,2,3,4,5,6].contains(book.version) { book.version = 7 }
        try book.validate()
        return book
    }
    func save(to url: URL) throws {
        let bytes = try data()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            try Self.preserve(Data(contentsOf:url),at:url)
        }
        try bytes.write(to:url,options:.atomic)
    }
    static func preserve(_ last:Data, at url:URL) throws {
        struct Header: Decodable { let version:Int }
        let schema = try JSONDecoder().decode(Header.self,from:last).version
        if (1...6).contains(schema) {
            let original = url.appendingPathExtension("v" + String(schema))
            if !FileManager.default.fileExists(atPath: original.path) {
                try last.write(to: original, options: .withoutOverwriting)
            }
        }
        try last.write(to:url.appendingPathExtension("bak"),options:.atomic)
    }
    static var example: Book {
        let stages = [tr("原型验证", "Prototype"), tr("核心玩法", "Core gameplay"), tr("试玩与发布", "Playtest & release")].map { Stage(title: $0) }
        var p = Project(title: tr("星港物语", "Star Harbor"), goal: tr("完成一版可供 10 位玩家独立体验的 Mac 游戏试玩版", "Build a standalone Mac demo for 10 playtesters"),
                        due: Date().day.offset(18), stages: stages, demo: true)
        func add(_ title: String, _ stage: Int, _ due: Int, _ priority: Priority = .normal) -> Work {
            Work(title: title, stageID: stages[stage].id, priority: priority, due: Date().day.offset(due))
        }
        var first = add(tr("搭建港口场景原型", "Prototype the harbor"),0,-5)
        first.record(100, tr("确定了俯视视角和场景比例，完成首轮跑图。", "Set the overhead view and scene scale. Tested navigation."), time: Date().offset(-5))
        var second = add(tr("验证角色移动与交互", "Test movement and interaction"),0,-3)
        second.record(100, tr("角色可以靠近码头并与商人对话。", "The character can approach the dock and talk to a merchant."), time: Date().offset(-3))
        var quest = add(tr("打通首个委托流程", "Build the first delivery quest"),1,0,.high)
        quest.detail = tr("玩家从接单到交付货物，可以独立完成一次委托。", "Players can accept a job and deliver goods on their own.")
        quest.record(20, tr("梳理了委托的状态和触发条件。", "Defined quest states and triggers."), next: tr("实现接单和交付", "Implement acceptance and delivery"), time: Date().offset(-2))
        quest.record(60, tr("接单和货物交付已连通，测试了背包空间不足的情况。", "Connected acceptance to delivery and tested a full inventory."), next: tr("补齐结算提示，测试重复领取奖励。", "Add settlement feedback and test duplicate rewards."), time: Date().addingTimeInterval(-3600))
        var trade = add(tr("完善物品交易界面", "Polish the trade screen"),1,2)
        trade.record(40, tr("完成商品列表与价格展示。", "Added items and prices."), next: tr("加入库存检查", "Check stock"), time: Date().offset(-1))
        var audio = add(tr("接入港口环境音", "Add harbor ambience"),1,4,.low)
        audio.record(0, tr("已整理音效清单。", "Listed sound effects."), block: tr("等待海浪音频素材", "Waiting for wave sounds"), time: Date().offset(-1))
        p.tasks = [first,second,quest,trade,audio,add(tr("邀请首批试玩玩家", "Invite first playtesters"),2,9),add(tr("打包 Mac 试玩版", "Package Mac demo"),2,16)]
        p.stages[0].due = Date().day.offset(-3)
        p.stages[1].due = Date().day.offset(5)
        p.stages[2].due = p.due
        for i in 0..<5 { p.tasks[i].start = p.tasks[i].due?.offset(-2) }
        p.tasks[5].start = Date().day.offset(6)
        p.tasks[6].isMilestone = true
        p.tasks[6].dependencies = [quest.id,trade.id]
        return Book(projects: [p])
    }
}
