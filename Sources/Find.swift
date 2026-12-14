import Foundation

enum FindAction: String, CaseIterable {
    case sync = "自动同步", project = "新建项目", task = "新建任务", note = "写笔记", idea = "记录灵感"
    case reports = "报告中心", day = "安排今天", focus = "专注与工时", tags = "标签与重复", trash = "回收站", dashboard = "工作台"
}

enum FindTarget {
    case action(FindAction), project(Project), task(Project,Work), note(NotebookEntry), log(LogItem)
}

struct FindResult: Identifiable {
    var id: String
    let icon: String
    let kind: String
    let title: String
    let summary: String
    let target: FindTarget
}

extension Book {
    func find(_ input:String) -> [FindResult] {
        let query = input.clean
        let words = query.split(whereSeparator:\.isWhitespace).map(String.init)
        func matches(_ fields:[String]) -> Bool {
            words.allSatisfy { word in fields.contains { $0.localizedCaseInsensitiveContains(word) } }
        }
        var hits = [FindResult]()
        for action in FindAction.allCases where matches([localizedLabel(action.rawValue)]) {
            if active.isEmpty && (action == .task || action == .day) { continue }
            hits.append(FindResult(id:localizedLabel(action.rawValue),icon:"arrow.up.forward.square",kind:tr("操作", "Action"),title:localizedLabel(action.rawValue),summary:"",target:.action(action)))
        }
        if words.isEmpty { return hits }
        for p in projects {
            let name = p.title + (p.archived ? tr("（归档）", " (archived)") : "")
            if matches([p.title,p.goal]) {
                hits.append(FindResult(id:p.id.uuidString,icon:p.symbol.rawValue,kind:tr("项目", "Project"),title:name,summary:p.goal,target:.project(p)))
            }
            let stages = Dictionary(uniqueKeysWithValues:p.stages.map { ($0.id,$0.title) })
            for w in p.tasks {
                if Task.isCancelled { return [] }
                let label = name + " / " + (stages[w.stageID] ?? "")
                let tags = w.tags.map { "#" + $0 }.joined(separator:" ")
                if matches([label,w.title,w.detail,w.next,w.history.last?.block ?? "",tags]) {
                    hits.append(FindResult(id:w.id.uuidString,icon:"checklist",kind:tr("任务", "Task"),title:w.title,summary:label+"  "+tags,target:.task(p,w)))
                }
                for entry in w.history.reversed() {
                    if Task.isCancelled { return [] }
                    let date = entry.time.shortDay
                    let text = [entry.note,entry.next,entry.block].filter { !$0.isEmpty }.joined(separator:" · ")
                    guard matches([w.title,name,text,date]) else { continue }
                    let log = LogItem(project:p,task:w,entry:entry)
                    hits.append(FindResult(id:entry.id.uuidString,icon:"clock.arrow.circlepath",kind:tr("进展", "Progress"),title:w.title+" · "+date,summary:text,target:.log(log)))
                }
            }
        }
        for n in entries where matches([n.title,n.body]) {
            hits.append(FindResult(id:n.id.uuidString,icon:n.idea ? "lightbulb" : "doc.text",
                                   kind:n.idea ? tr("灵感", "Idea") : tr("笔记", "Note"),title:n.title,summary:n.body,target:.note(n)))
        }
        func score(_ result:FindResult) -> Int {
            if result.title.localizedCaseInsensitiveCompare(query) == .orderedSame { return 0 }
            if result.title.localizedCaseInsensitiveContains(query) { return 1 }
            return result.kind == tr("进展", "Progress") ? 3 : 2
        }
        var groups = Array(repeating:[FindResult](),count:4)
        for hit in hits { groups[score(hit)].append(hit) }
        return groups.flatMap { $0 }
    }
}
