import Foundation

enum RepeatKind: String, Codable, CaseIterable {
    case daily = "每天", weekly = "每周", monthly = "每月", weekdays = "指定星期"
}

struct RepeatRule: Codable, Equatable {
    var kind: RepeatKind
    var last: Date
    var monthDay: Int
    var weekdays: [Int]

    init(kind:RepeatKind, start:Date, weekdays:[Int] = []) {
        self.kind = kind
        last = start.day
        monthDay = start.dayNumber
        self.weekdays = weekdays
    }
    var valid: Bool {
        (1...31).contains(monthDay) && weekdays.allSatisfy { (0...6).contains($0) }
            && (kind != .weekdays || !weekdays.isEmpty)
    }
    var next: Date {
        switch kind {
        case .daily: return last.day.offset(1)
        case .weekly: return last.day.offset(7)
        case .monthly:
            let start = last.nextMonth(1)
            let days = Calendar.current.range(of:.day,in:.month,for:start)?.count ?? 28
            return start.offset(min(days,monthDay)-1)
        case .weekdays:
            let start = last.day
            let step = (1...7).first { weekdays.contains(start.offset($0).weekdayIndex) } ?? 7
            return start.offset(step)
        }
    }
    // The preview and the save operation must generate exactly the same dates.
    func dueDates(through today:Date) -> [Date] {
        guard valid, next <= today.day else { return [] }
        let start = today.day.offset(-364)
        var cursor = self
        if next < start {
            switch kind {
            case .daily, .weekdays: cursor.last = start.offset(-1)
            case .weekly: cursor.last = start.offset((last.weekdayIndex - start.weekdayIndex + 7) % 7 - 7)
            case .monthly: cursor.last = start.nextMonth(-1)
            }
        }
        var dates = [Date]()
        var date = cursor.next
        while date <= today.day && date > cursor.last {
            if date >= start { dates.append(date) }
            cursor.last = date
            date = cursor.next
        }
        return dates
    }
    var label: String {
        switch kind {
        case .daily: return tr("每天", "Daily")
        case .weekly: return tr("每周", "Weekly ") + last.weekdayText
        case .monthly: return tr("每月 \(monthDay) 日", "Monthly on day \(monthDay)")
        case .weekdays: return tr("每周", "Weekly ") + weekdays.sorted().map { [tr("一", "Mon"),tr("二", "Tue"),tr("三", "Wed"),tr("四", "Thu"),tr("五", "Fri"),tr("六", "Sat"),tr("日", "Sun")][$0] }.joined(separator:tr("、", ", "))
        }
    }
}

extension Work {
    var tags: [String] { labels ?? [] }
    static func parsedTags(_ raw:String) -> [String] {
        var seen = Set<String>()
        return raw.components(separatedBy:CharacterSet(charactersIn:",，、;；#＃\n"))
            .map(\.clean).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

extension Project {
    // Only the newest occurrence carries the schedule. Existing occurrences
    // keep their own identity, work logs and progress.
    mutating func generateRepeats(through today:Date) -> Int {
        guard !archived else { return 0 }
        let before = tasks.count
        for i in 0..<before {
            guard var rule = tasks[i].recurrence, rule.valid, rule.next <= today.day else { continue }
            let dates = rule.dueDates(through:today)
            guard let latest = dates.last else { continue }
            var copy = tasks[i]
            tasks[i].recurrence = nil
            copy.history = []
            copy.start = nil
            copy.timeEntries = nil
            copy.recurrence = nil
            for date in dates {
                copy.id = UUID()
                copy.due = date
                copy.days = [date]
                tasks.append(copy)
            }
            rule.last = latest
            tasks[tasks.count-1].recurrence = rule
        }
        return tasks.count-before
    }

    // Remap all structural keys so instances never refer to the original project.
    func blueprint(named name:String, start:Date = Date()) -> Project {
        var result = self
        result.id = UUID()
        result.title = name.clean
        result.goal = ""
        result.due = nil
        result.archived = false
        result.demo = false
        result.icon = symbol
        let ids = Dictionary(uniqueKeysWithValues:(stages.map(\.id) + tasks.map(\.id) + versions.map(\.id)).map { ($0,UUID()) })
        result.stages = stages.map { Stage(id:ids[$0.id]!,title:$0.title) }
        result.releases = versions.map { Release(id:ids[$0.id]!,name:$0.name,goal:$0.goal) }
        result.tasks = tasks.map { original in
            var w = original
            w.id = ids[original.id]!
            w.stageID = ids[original.stageID]!
            w.parentID = original.parentID.flatMap { ids[$0] }
            w.releaseID = original.releaseID.flatMap { ids[$0] }
            w.dependencies = original.links.compactMap { ids[$0] }
            w.history = []
            w.timeEntries = nil
            w.files = nil
            w.recurrence = nil
            w.days = nil
            w.start = nil
            w.due = w.milestone ? start.day : nil
            return w
        }
        return result
    }

    static let presets: [Project] = {
        func make(_ title:String,_ symbol:ProjectSymbol,_ tint:Tint,_ rows:[(String,String,String)]) -> Project {
            var p = Project(title:title,tint:tint,stages:[],icon:symbol)
            for (name,first,second) in rows {
                let stage = Stage(title:name)
                p.stages.append(stage)
                for text in [first,second] { p.tasks.append(Work(title:text,stageID:stage.id)) }
            }
            return p
        }
        return [
            make(tr("游戏开发", "Game development"),.game,.indigo,[
                (tr("创意与玩法设计", "Concept & design"),tr("写下核心玩法与目标玩家", "Define core gameplay and audience"),tr("画出一轮游戏的操作流程", "Map a gameplay loop")),
                (tr("核心原型验证", "Prototype"),tr("搭建可操作的最小场景", "Build a minimal playable scene"),tr("试玩并记录操作反馈", "Playtest and record feedback")),
                (tr("核心系统开发", "Core systems"),tr("实现角色与交互逻辑", "Implement characters and interactions"),tr("接入存档和读档", "Add save and load")),
                (tr("美术与资源制作", "Art & assets"),tr("确定画面风格和资源清单", "Define visual style and assets"),tr("制作首批画面与音效", "Create initial art and sound")),
                (tr("关卡与内容制作", "Levels & content"),tr("完成新手引导", "Build onboarding"),tr("搭建首个完整关卡", "Create the first full level")),
                (tr("数值平衡", "Balance"),tr("整理成长与奖励数值", "List progression and rewards"),tr("验证不同难度曲线", "Test difficulty curves")),
                (tr("测试与优化", "Testing & optimization"),tr("收集试玩反馈并修复问题", "Collect feedback and fix issues"),tr("检查帧率与内存占用", "Check frame rate and memory")),
                (tr("发布与后续更新", "Launch & updates"),tr("准备商店素材和发布包", "Prepare store assets and builds"),tr("跟踪首轮玩家反馈", "Track early feedback"))
            ]),
            make(tr("软件开发", "Software development"),.code,.blue,[
                (tr("需求分析", "Requirements"),tr("梳理用户需求与使用场景", "Identify user needs and use cases"),tr("列出首版范围与验收条件", "Define scope and acceptance criteria")),
                (tr("产品设计", "Product design"),tr("绘制核心操作流程", "Map core workflows"),tr("明确异常情况和空状态", "Define error and empty states")),
                (tr("界面设计", "Interface design"),tr("完成主要页面原型", "Prototype key screens"),tr("整理通用界面组件", "Catalog shared components")),
                (tr("功能开发", "Implementation"),tr("搭建应用骨架", "Set up app structure"),tr("实现核心工作流程", "Build the main workflow")),
                (tr("数据与接口", "Data & APIs"),tr("设计本地数据结构", "Design local data models"),tr("验证读写和错误处理", "Test persistence and error handling")),
                (tr("测试与修复", "Testing & fixes"),tr("执行核心流程回归测试", "Run regression tests"),tr("修复发布前问题", "Resolve release issues")),
                (tr("打包与发布", "Packaging & launch"),tr("准备版本说明", "Prepare release notes"),tr("验证安装包并发布", "Verify installer and publish")),
                (tr("后续维护", "Maintenance"),tr("收集用户反馈", "Collect feedback"),tr("整理下个版本的需求", "Plan next release"))
            ]),
            make(tr("通用工作", "General work"),.work,.teal,[
                (tr("明确目标", "Goals"),tr("写下要交付的成果", "List deliverables"),tr("确认完成标准", "Confirm acceptance criteria")),
                (tr("收集资料", "Research"),tr("整理所需材料", "Gather materials"),tr("列出待确认的问题", "List open questions")),
                (tr("制定计划", "Planning"),tr("拆分关键步骤", "Break down key steps"),tr("安排时间与优先级", "Schedule and prioritize")),
                (tr("准备执行", "Preparation"),tr("确认协作与分工", "Assign roles"),tr("检查前置条件", "Check prerequisites")),
                (tr("推进工作", "Execution"),tr("完成首版成果", "Produce first draft"),tr("记录进展与阻碍", "Log progress and blockers")),
                (tr("检查完善", "Review"),tr("按标准自查", "Check against criteria"),tr("收集反馈并修订", "Revise based on feedback")),
                (tr("交付验收", "Delivery"),tr("提交最终成果", "Submit final work"),tr("确认验收结果", "Confirm acceptance")),
                (tr("总结复盘", "Retrospective"),tr("归档资料", "Archive materials"),tr("记录经验和下一步", "Record lessons and next steps"))
            ])
        ]
    }()
}

enum DeletedContent: Codable {
    case project(Project, Int, [UUID])
    case task(Work, UUID, String, Stage, Int, [UUID], [UUID])
    case note(NotebookEntry)
}
struct TrashItem: Identifiable, Codable {
    var id = UUID()
    var date = Date()
    let content: DeletedContent
    var title: String {
        switch content {
        case .project(let p,_,_): return p.title
        case .task(let w,_,_,_,_,_,_): return w.title
        case .note(let n): return n.title
        }
    }
    var kind: String {
        switch content {
        case .project: return tr("项目", "Project")
        case .task: return tr("任务", "Task")
        case .note(let n): return n.idea ? tr("灵感", "Idea") : tr("笔记", "Note")
        }
    }
    var detail: String {
        switch content {
        case .project(let p,_,_): return tr("\(p.tasks.count) 项任务 · \(p.stages.count) 个阶段", "Tasks: \(p.tasks.count) · Stages: \(p.stages.count)")
        case .task(let w,_,let name,let stage,_,_,_): return "\(name) / \(stage.title) · \(w.percent)%"
        case .note(let n): return n.body
        }
    }
}

enum LibraryIssue: LocalizedError {
    case missingProject, repeatParent, duplicateName
    var errorDescription: String? {
        switch self {
        case .missingProject: return tr("所属项目也在回收站，请先恢复项目。", "Restore the project from Trash first.")
        case .repeatParent: return tr("重复任务不能作为上级任务或里程碑，请先关闭重复。", "Turn off recurrence before making a task a parent or milestone.")
        case .duplicateName: return tr("已有同名模板，请更换名称。", "Choose a unique template name.")
        }
    }
}

extension Book {
    var templates: [Project] { userTemplates ?? [] }
    var trash: [TrashItem] { deleted ?? [] }
    var tagNames: [String] {
        var seen = Set<String>()
        return active.flatMap { $0.tasks.flatMap(\.tags) }
            .filter { seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    mutating func saveTemplate(_ p:Project,name:String) throws {
        guard !name.clean.isEmpty else { throw DataIssue.invalid }
        guard !(Project.presets+templates).contains(where:{ $0.title.lowercased() == name.clean.lowercased() }) else {
            throw LibraryIssue.duplicateName
        }
        userTemplates = [p.blueprint(named:name)] + templates
    }

    mutating func generateRepeats(through day:Date) -> Int {
        var added = 0
        for index in projects.indices { added += projects[index].generateRepeats(through:day) }
        return added
    }

    mutating func trashProject(_ id:UUID) {
        guard let i = projects.firstIndex(where:{ $0.id == id }) else { return }
        let notes = entries.filter { $0.projectID == id }.map(\.id)
        deleted = [TrashItem(content:.project(projects[i],i,notes))] + trash
        eraseProject(id)
    }
    mutating func trashTask(_ id:UUID,in project:UUID) {
        guard let i = projects.firstIndex(where:{ $0.id == project }),
              let j = projects[i].tasks.firstIndex(where:{ $0.id == id }) else { return }
        let p = projects[i], w = p.tasks[j]
        guard let stage = p.stages.first(where:{ $0.id == w.stageID }) else { return }
        let children = p.tasks.filter { $0.parentID == id }.map(\.id)
        let dependents = p.tasks.filter { $0.links.contains(id) }.map(\.id)
        deleted = [TrashItem(content:.task(w,project,p.title,stage,j,children,dependents))] + trash
        projects[i].erase(w)
    }
    mutating func trashNote(_ id:UUID) {
        guard let n = entries.first(where:{ $0.id == id }) else { return }
        deleted = [TrashItem(content:.note(n))] + trash
        notes?.removeAll { $0.id == id }
    }

    mutating func recover(_ id:UUID) throws {
        guard let item = trash.first(where:{ $0.id == id }) else { throw DataIssue.invalid }
        var candidate = self
        candidate.deleted?.removeAll { $0.id == id }
        switch item.content {
        case .project(let p,let position,let noteIDs):
            candidate.projects.insert(p,at:min(max(position,0),projects.count))
            candidate.notes = entries.map { source in
                var note = source
                if note.projectID == nil && noteIDs.contains(note.id) { note.projectID = p.id }
                return note
            }
        case .note(var note):
            if let id = note.projectID, !projects.contains(where:{ $0.id == id }) { note.projectID = nil }
            candidate.put(note)
        case .task(var w,let owner,let title,let stage,let position,let children,let dependents):
            if !projects.contains(where:{ $0.id == owner }) {
                if trash.contains(where:{ if case .project(let p,_,_) = $0.content { return p.id == owner }; return false }) {
                    throw LibraryIssue.missingProject
                }
                candidate.projects.append(Project(id:owner,title:title+tr("（恢复）", " (restored)"),stages:[stage]))
            }
            guard let i = candidate.projects.firstIndex(where:{ $0.id == owner }) else { throw DataIssue.invalid }
            var p = candidate.projects[i]
            if !p.stages.contains(where:{ $0.id == stage.id }) { p.stages.append(stage) }
            if !p.versions.contains(where:{ $0.id == w.releaseID }) { w.releaseID = nil }
            if !p.tasks.contains(where:{ $0.id == w.parentID && $0.stageID == stage.id && !$0.milestone && $0.recurrence == nil }) { w.parentID = nil }
            w.dependencies = w.links.filter { link in p.tasks.contains { $0.id == link } }
            p.tasks.insert(w,at:min(max(position,0),p.tasks.count))
            for j in p.tasks.indices {
                if children.contains(p.tasks[j].id), p.tasks[j].parentID == w.parentID, p.tasks[j].stageID == stage.id {
                    p.tasks[j].parentID = w.id
                }
                if dependents.contains(p.tasks[j].id), !p.tasks[j].links.contains(w.id) {
                    p.tasks[j].dependencies = p.tasks[j].links + [w.id]
                }
            }
            if (try? p.validatePlan()) == nil {
                // Later edits may have created a cycle. Preserve those edits.
                p.tasks = candidate.projects[i].tasks
                w.parentID = nil; w.dependencies = nil
                p.tasks.append(w)
            }
            candidate.projects[i] = p
        }
        try candidate.validate()
        self = candidate
    }
}
