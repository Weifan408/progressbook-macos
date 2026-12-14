import Foundation

enum PlanError: LocalizedError {
    case loop, dates, weight, relation, milestone
    var errorDescription: String? {
        switch self {
        case .loop: return tr("任务层级和前置关系形成了循环，请更换上级或前置任务。", "Circular dependency. Change the parent or prerequisites.")
        case .dates: return tr("开始日期不能晚于截止日期。", "Start must be on or before the due date.")
        case .weight: return tr("工作量应在 1 到 100 点之间。", "Effort must be 1–100 points.")
        case .relation: return tr("上级必须在同一阶段，前置任务必须在同一项目中。", "Parents must share a stage. Prerequisites must share a project.")
        case .milestone: return tr("里程碑需要指定日期，且不能包含子任务。", "Milestones require a date and cannot have subtasks.")
        }
    }
}

extension Work {
    var points: Int { effort ?? 1 }
    var milestone: Bool { isMilestone == true }
    var links: [UUID] { dependencies ?? [] }
}
struct Amount {
    var total = 0
    var earned = 0
    var percent: Int { total > 0 ? earned / total : 0 }
    mutating func add(_ other: Amount) {
        total += other.total
        earned += other.earned
    }
}

// Rebuilt from stored tasks. Summaries never overwrite a parent's own history.
struct Plan {
    let items: [UUID:Work]
    let children: [UUID:[Work]]
    let leaves: [Work]
    private var amounts: [UUID:Amount] = [:]
    private var waits: [UUID:[UUID]] = [:]
    private var depths: [UUID:Int] = [:]
    private var byStage = [UUID:[Work]]()

    init(_ tasks: [Work]) {
        items = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id,$0) })
        let groups = Dictionary(grouping: tasks.filter { $0.parentID != nil }, by: { $0.parentID! })
        children = groups
        leaves = tasks.filter { groups[$0.id] == nil }
        var sequence = [Work]()
        var stack = Array(tasks.filter { $0.parentID == nil }.reversed())
        while let w = stack.popLast() {
            sequence.append(w)
            byStage[w.stageID,default:[]].append(w)
            depths[w.id] = w.parentID.map { (depths[$0] ?? 0) + 1 } ?? 0
            stack.append(contentsOf: (groups[w.id] ?? []).reversed())
        }
        for w in sequence.reversed() {
            if groups[w.id] == nil { amounts[w.id] = Amount(total: w.points, earned: w.points * w.percent) }
            if let id = w.parentID, let amount = amounts[w.id] { amounts[id, default: Amount()].add(amount) }
        }
        for w in sequence {
            var ids = w.parentID.flatMap { waits[$0] } ?? []
            for id in w.links where amounts[id]?.percent != 100 && !ids.contains(id) { ids.append(id) }
            waits[w.id] = ids
        }
    }
    func depth(_ w: Work) -> Int { depths[w.id] ?? 0 }
    func summary(_ w: Work) -> Bool { children[w.id] != nil }
    func percent(_ w: Work) -> Int { amounts[w.id]?.percent ?? w.percent }
    func weight(_ w: Work) -> Int { amounts[w.id]?.total ?? w.points }
    func waiting(_ w: Work) -> [Work] { (waits[w.id] ?? []).compactMap { items[$0] } }
    func blocked(_ w: Work) -> Bool { percent(w) < 100 && ((!summary(w) && w.blocked) || !(waits[w.id] ?? []).isEmpty) }
    var next: Work? { leaves.filter { !$0.done && !blocked($0) && ($0.start ?? .distantPast) <= Date().day }.sorted(by: Work.before).first }
    func rows(in stage: UUID, hidden: Set<UUID>, query: String) -> [Work] {
        guard let sequence = byStage[stage] else { return [] }
        let query = query.clean
        if query.isEmpty && hidden.isEmpty { return sequence }
        var matches = Set<UUID>()
        var skip = Int.max
        if !query.isEmpty {
            for w in sequence.reversed() {
                if w.matches(query) || matches.contains(w.id) {
                    matches.insert(w.id)
                    if let parent = w.parentID { matches.insert(parent) }
                }
            }
        }
        return sequence.filter { w in
            guard depth(w) <= skip else { return false }
            skip = hidden.contains(w.id) ? depth(w) : Int.max
            return query.isEmpty || matches.contains(w.id)
        }
    }
}

extension Project {
    var plan: Plan { Plan(tasks) }

    // In this graph both a child and a prerequisite must finish before their owner.
    func validatePlan() throws {
        let index = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id,$0) })
        var edges = [UUID:[UUID]]()
        var degree = [UUID:Int]()
        for w in tasks {
            if let a = w.start, let b = w.due, a.day > b.day { throw PlanError.dates }
            guard (1...100).contains(w.points) else { throw PlanError.weight }
            if w.recurrence != nil && w.milestone { throw LibraryIssue.repeatParent }
            if w.milestone && (w.due == nil || w.start != nil) { throw PlanError.milestone }
            if let parent = w.parentID {
                guard let other = index[parent], other.stageID == w.stageID else { throw PlanError.relation }
                if other.recurrence != nil { throw LibraryIssue.repeatParent }
                if other.milestone { throw PlanError.milestone }
                edges[w.id,default: []].append(parent)
                degree[parent,default: 0] += 1
            }
            guard Set(w.links).count == w.links.count else { throw PlanError.relation }
            for prerequisite in w.links {
                guard index[prerequisite] != nil else { throw PlanError.relation }
                edges[prerequisite,default: []].append(w.id)
                degree[w.id,default: 0] += 1
            }
        }
        // A parent's prerequisites also gate all descendants. Check the
        // inherited edges so a child can never be made to wait on itself.
        let groups = Dictionary(grouping: tasks, by: \.parentID)
        for w in tasks where !w.links.isEmpty {
            var stack = groups[w.id] ?? []
            var visited = Set<UUID>()
            while let child = stack.popLast() {
                guard visited.insert(child.id).inserted else { throw PlanError.loop }
                for prerequisite in w.links {
                    edges[prerequisite,default: []].append(child.id)
                    degree[child.id,default: 0] += 1
                }
                stack.append(contentsOf: groups[child.id] ?? [])
            }
        }
        var ready = tasks.map(\.id).filter { degree[$0] == nil }
        var remaining = tasks.count
        while let id = ready.popLast() {
            remaining -= 1
            for dependent in edges[id] ?? [] {
                degree[dependent, default: 0] -= 1
                if degree[dependent] == 0 { ready.append(dependent) }
            }
        }
        guard remaining == 0 else { throw PlanError.loop }
    }

    func descendants(of id: UUID) -> Set<UUID> {
        let groups = Dictionary(grouping: tasks, by: \.parentID)
        var stack = [id]
        var result = Set<UUID>()
        while let parent = stack.popLast() {
            for child in groups[parent] ?? [] where result.insert(child.id).inserted {
                stack.append(child.id)
            }
        }
        return result
    }
    mutating func put(_ work: Work) {
        if let i = tasks.firstIndex(where: { $0.id == work.id }) {
            if work.stageID != tasks[i].stageID {
                let moving = descendants(of: work.id)
                for j in tasks.indices where moving.contains(tasks[j].id) { tasks[j].stageID = work.stageID }
            }
            tasks[i] = work
        } else { tasks.append(work) }
    }
    mutating func erase(_ w: Work) {
        // Keep children, including their entire journal, when removing a parent.
        tasks.removeAll { $0.id == w.id }
        for i in tasks.indices {
            if tasks[i].parentID == w.id { tasks[i].parentID = w.parentID }
            tasks[i].dependencies?.removeAll { $0 == w.id }
        }
    }
    mutating func move(_ source: UUID, beside target: UUID, after: Bool) throws {
        guard source != target, var w = tasks.first(where: { $0.id == source }),
              let neighbor = tasks.first(where: { $0.id == target }) else { throw PlanError.relation }
        var copy = self
        w.parentID = neighbor.parentID
        w.stageID = neighbor.stageID
        copy.put(w)
        copy.tasks.removeAll { $0.id == source }
        let index = copy.tasks.firstIndex { $0.id == target }!
        copy.tasks.insert(w,at: index + (after ? 1 : 0))
        try copy.validatePlan()
        self = copy
    }
}
