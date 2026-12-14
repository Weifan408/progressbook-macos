import Foundation

func exerciseWorkflow(_ url:URL) throws {
    var project = Project(title:"测试")
    let w = Work(title:"任务",stageID:project.stages[0].id)
    project.tasks = [w]
    let plan = project.plan
    let justStarted = try plan.moved(w,to:.active)
    precondition(justStarted.percent == 0 && justStarted.status == tr("进行中", "In progress"))
    var active = justStarted
    active.record(0,"跟进",next:"核对")
    precondition(active.started && plan.lane(active) == .active)
    active.record(46,"试验",next:"复查")
    precondition((try? plan.moved(active,to:.held)) == nil)
    let held = try plan.moved(active,to:.held,reason:"等待")
    precondition(held.blocked && held.percent == 46 && held.next == "复查")
    let unblocked = try plan.moved(held,to:.active)
    precondition(!unblocked.blocked && unblocked.percent == 46 && unblocked.next == "复查")
    let done = try plan.moved(unblocked,to:.finished)
    precondition(done.done && done.next.isEmpty)
    let reopened = try plan.moved(done,to:.active)
    precondition(reopened.percent == 46 && reopened.next == "复查")
    precondition((try? plan.moved(reopened,to:.pending)) == nil)
    let reset = try plan.moved(reopened,to:.pending,reset:true)
    precondition(!reset.started && reset.percent == 0 && reset.history.count == 8)
    let dependent = Work(title:"被阻塞",stageID:w.stageID,dependencies:[w.id])
    let child = Work(title:"子",stageID:w.stageID,parentID:w.id)
    project.tasks = [w,child,dependent]
    let nested = project.plan
    precondition(nested.lane(dependent) == .held)
    precondition((try? nested.moved(dependent,to:.finished)) == nil)
    precondition((try? nested.moved(w,to:.active)) == nil)
    var json = try JSONSerialization.jsonObject(with:Book.example.data()) as! [String:Any]
    json["version"] = 3
    let raw = try JSONSerialization.data(withJSONObject:json)
    try raw.write(to:url)
    var migrated = try Book.read(url)
    precondition(migrated.version == 7 && migrated.projects[0].tasks.progress == 42)
    project.tasks = [justStarted]
    project.icon = .design
    project.tint = .indigo
    migrated.projects = [project]
    try migrated.save(to:url)
    let legacy = try Data(contentsOf:url.appendingPathExtension("v3"))
    precondition(legacy == raw)
    let loaded = try Book.read(url)
    precondition(loaded.projects[0].symbol == .design && loaded.projects[0].tasks[0].started)
    let dir = url.deletingLastPathComponent().appendingPathComponent("Backups")
    try BackupCadence.off.snapshot(raw,directory:dir)
    precondition(!FileManager.default.fileExists(atPath:dir.path))
    let monday = Date().monday
    for n in [0,0,2,7] {
        try BackupCadence.daily.snapshot(raw,directory:dir,now:monday.offset(n))
        try BackupCadence.weekly.snapshot(raw,directory:dir,now:monday.offset(n))
    }
    let copies = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).filter { $0.pathExtension == "json" }
    precondition(copies.count == 5)
    for copy in copies {
        let restored = try Book.read(copy)
        precondition(restored.projects[0].tasks.progress == 42)
    }
    print("通过：看板拖动规则、受阻和重开、依赖保护、0% 开工、图标、0.3 迁移、按日和按周备份。")
}
