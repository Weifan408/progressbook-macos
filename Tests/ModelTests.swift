import Foundation

@main struct ModelTests {
    static func main() throws {
        precondition(AppLanguage.english == (CommandLine.arguments.last == "(en)"))
        precondition(localizedLabel(Priority.high.rawValue) == (AppLanguage.english ? "High" : "高"))
        precondition(Priority.high.rawValue == "高")
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = temp.appendingPathComponent("book.json")
        defer { try? FileManager.default.removeItem(at: temp) }
        try exerciseSync(temp.appendingPathComponent("同步 测试"))
        try exerciseBackups(temp.appendingPathComponent("vault"))
        var book = Book.example
        try book.validate()
        let p = book.projects[0]
        precondition(p.tasks.progress == 42 && p.tasks.completed == 2)
        let savedPage = try JSONEncoder().encode(Page.project(p.id))
        precondition(Page.restored(savedPage,in:book) == .project(p.id))
        precondition(Page.restored(Data(),in:book) == .dashboard)
        var batch = p
        let date9 = Date(timeIntervalSince1970:50_000)
        let allIDs = Set(batch.tasks.map(\.id))
        precondition(batch.scheduleSelection(allIDs,on:date9,included:true) == 5)
        precondition(batch.scheduleSelection(allIDs,on:date9,included:true) == 0)
        precondition(batch.scheduleSelection(allIDs,on:date9,included:false) == 5)
        var w = p.tasks[2]
        w.record(65,"第一次更新",next:"下一轮",block:"素材缺失")
        precondition(w.blocked && w.history.last?.from == 60)
        w.record(65,"问题解决",next:"继续开发")
        precondition(!w.blocked && w.next == "继续开发")
        w.toggle()
        precondition(w.done && w.next.isEmpty)
        w.toggle()
        precondition(!w.done && w.percent == 65 && w.next == "继续开发")
        w.record(25,"回退")
        precondition(w.history.last?.from == 65 && w.percent == 25)
        precondition(w.matches(tr("委托", "quest")) && !w.matches("从未录入"))
        book.projects[0].tasks[2] = w
        try book.save(to: url)
        let loaded = try Book.read(url)
        precondition(loaded.projects[0].tasks[2].history.last?.note == "回退")
        book.projects[0].archived = true
        precondition(Page.restored(savedPage,in:book) == .dashboard)
        try book.save(to: url)
        let archived = try Book.read(url)
        let previous = try Book.read(url.appendingPathExtension("bak"))
        precondition(archived.active.isEmpty && previous.active.count == 1)
        var bad = book
        bad.projects.append(p)
        precondition((try? bad.save(to: url)) == nil)
        bad = book; bad.projects[0].tasks[0].stageID = UUID()
        precondition((try? bad.data()) == nil)
        bad = book; bad.projects[0].tasks[0].history[0].to = 101
        precondition((try? bad.data()) == nil)
        bad = book; bad.version = 99
        precondition((try? bad.data()) == nil)
        let unchanged = try Book.read(url)
        precondition(unchanged.active.isEmpty)
        var urgent = w
        urgent.due = Date().day.offset(-1); urgent.priority = .low
        var blocked = urgent; blocked.record(15,"等待",block:"卡住")
        let sorted = [blocked,w,urgent].sorted(by: Work.before)
        precondition(sorted.first?.overdue == true && sorted.last?.blocked == true)
        try Book().save(to: url)
        let empty = try Book.read(url)
        precondition(empty.projects.isEmpty)
        // A format-1 backup with no scheduling keys.
        var old = Book.example
        for i in old.projects[0].tasks.indices {
            old.projects[0].tasks[i].start = nil
            old.projects[0].tasks[i].isMilestone = nil
            old.projects[0].tasks[i].dependencies = nil
        }
        for i in old.projects[0].stages.indices { old.projects[0].stages[i].due = nil }
        var json = try JSONSerialization.jsonObject(with: old.data()) as! [String:Any]
        json["version"] = 1
        let original = try JSONSerialization.data(withJSONObject: json)
        try original.write(to: url)
        let migrated = try Book.read(url)
        precondition(migrated.version == 7 && migrated.projects[0].tasks.progress == 42)
        try migrated.save(to: url)
        try Book().save(to: url)
        let v1 = try Data(contentsOf: url.appendingPathExtension("v1"))
        precondition(v1 == original)

        var project = Project(title: "排期")
        project.stages.append(Stage(title:"发布"))
        let sid = project.stages[0].id
        var root = Work(title: "父任务",stageID:sid,effort:80)
        root.record(70,"旧记录")
        let sub = Work(title:"子任务",stageID:sid,parentID:root.id)
        var leaf = Work(title:"分支 A",stageID:sid,parentID:sub.id,effort:3)
        let peer = Work(title:"分支 B",stageID:sid,parentID:root.id)
        let release = Work(title:"交付",stageID:sid,due:Date().day,dependencies:[root.id],isMilestone:true)
        leaf.record(80,tr("进展", "Progress"))
        project.tasks = [root,sub,leaf,peer,release]
        try project.validatePlan()
        let plan = project.plan
        precondition(plan.depth(leaf) == 2 && plan.summary(sub))
        precondition(plan.percent(root) == 60 && plan.weight(root) == 4 && project.tasks.progress == 48)
        precondition(plan.blocked(release) && plan.waiting(release).first?.id == root.id)
        precondition(plan.rows(in:sid,hidden:[sub.id],query:"").map(\.id) == [root.id,sub.id,peer.id,release.id])
        precondition(plan.rows(in:sid,hidden:[],query:"分支 A").map(\.id) == [root.id,sub.id,leaf.id])
        for dep in [root.id,leaf.id,release.id,UUID()] {
            var invalid = project
            invalid.tasks[0].dependencies = [dep]
            precondition((try? invalid.validatePlan()) == nil)
        }
        var invalid = project
        invalid.tasks[0].parentID = leaf.id
        precondition((try? invalid.validatePlan()) == nil)
        invalid = project
        invalid.tasks[4].start = Date().offset(2)
        precondition((try? invalid.validatePlan()) == nil)
        invalid = project
        invalid.tasks[4].due = nil
        precondition((try? invalid.validatePlan()) == nil)
        invalid = project
        invalid.tasks[1].effort = 0
        precondition((try? invalid.validatePlan()) == nil)
        precondition((try? project.move(root.id,beside:leaf.id,after:false)) == nil)
        try project.move(peer.id,beside:sub.id,after:false)
        precondition(project.plan.children[root.id]?.first?.id == peer.id)
        leaf.toggle()
        project.put(leaf)
        var finished = peer; finished.toggle(); project.put(finished)
        precondition(!project.plan.blocked(release))
        root.stageID = project.stages[1].id
        project.put(root)
        try project.validatePlan()
        precondition(project.tasks.filter { $0.stageID == root.stageID }.count == 4)
        try Book(projects:[project]).save(to:url)
        let roundtrip = try Book.read(url)
        precondition(roundtrip.projects[0].plan.percent(root) == 100)
        project.erase(root)
        try project.validatePlan()
        precondition(project.plan.items[sub.id]?.parentID == nil && project.plan.items[release.id]?.links.isEmpty == true)
        try exerciseActivity(url)
        try exerciseWorkflow(url)
        try exerciseTime(url)
        try exerciseDashboard()
        try exerciseProductivity(url)
        try exerciseReports(url)
        print("通过：旧版迁移、原始备份、多级汇总、权重、前置依赖、循环拦截、排序、跨阶段移动、日期、里程碑、子任务保留。")
        print("通过：进度、阻碍、完成与重开、回退、搜索、排序、归档、备份与恢复、无效数据保护、空项目。")
    }
}
