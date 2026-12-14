import Foundation

func exerciseProductivity(_ url:URL) throws {
    let day = Calendar.current.date(from:DateComponents(year:2026,month:1,day:31))!
    var source = Book.example
    var raw = try JSONSerialization.jsonObject(with:source.data()) as! [String:Any]
    raw["version"] = 5
    let old = try JSONSerialization.data(withJSONObject:raw)
    try old.write(to:url)
    let loaded = try Book.read(url)
    precondition(loaded.version == 7 && loaded.trash.isEmpty && loaded.templates.isEmpty)
    try loaded.save(to:url)
    let backup = try Data(contentsOf:url.appendingPathExtension("v5"))
    precondition(backup == old)
    let labels = Work.parsedTags(" bug，#美术、BUG ; 平衡优化,  ")
    precondition(labels == ["bug","美术","平衡优化"])
    var p = source.projects[0]
    p.tasks[2].labels = labels
    p.tasks[2].estimateMinutes = 60
    p.tasks[2].timeEntries = [TimeEntry(start:day,end:day.addingTimeInterval(10),source:.timer,note:"")]
    let v = Release(name:"1.0",due:day,shipped:day)
    p.releases = [v]
    p.tasks[2].releaseID = v.id
    p.tasks[3].parentID = p.tasks[2].id
    source.projects[0] = p
    try source.saveTemplate(p,name:"测试流程")
    precondition((try? source.saveTemplate(p,name:"测试流程")) == nil)
    let copy = source.templates[0].blueprint(named:"新项目",start:day)
    precondition(copy.tasks[2].id != p.tasks[2].id && copy.tasks[2].estimateMinutes == 60)
    precondition(copy.tasks[3].parentID == copy.tasks[2].id && copy.tasks[2].tags == labels)
    precondition(copy.tasks[2].releaseID == copy.versions[0].id && copy.versions[0].shipped == nil)
    precondition(copy.tasks[6].links == [copy.tasks[2].id,copy.tasks[3].id])
    precondition(copy.tasks.allSatisfy { $0.percent == 0 && $0.times.isEmpty } && copy.tasks[6].due == day)
    try Book(projects:[p,copy]+Project.presets).validate()
    precondition(Project.presets.allSatisfy { $0.stages.count == 8 && $0.tasks.count == 16 })
    var rule = RepeatRule(kind:.monthly,start:day)
    precondition(rule.next.dayNumber == 28)
    rule.last = rule.next
    precondition(rule.next.dayNumber == 31)
    precondition(RepeatRule(kind:.weekdays,start:day,weekdays:[0,2]).next == day.offset(2))
    precondition(RepeatRule(kind:.weekly,start:day).next == day.offset(7))
    var routine = Project(title:"例行")
    var task = Work(title:"复盘",stageID:routine.stages[0].id,due:day)
    task.record(100,"已提交",time:day)
    task.recurrence = RepeatRule(kind:.daily,start:day)
    task.labels = ["测试"]
    routine.tasks = [task]
    let preview = task.recurrence!.dueDates(through:day.offset(3))
    precondition(preview == [day.offset(1),day.offset(2),day.offset(3)])
    precondition(routine.generateRepeats(through:day.offset(3)) == 3)
    precondition(routine.tasks.dropFirst().compactMap(\.due) == preview)
    precondition(routine.generateRepeats(through:day.offset(3)) == 0)
    precondition(routine.tasks[0].done && !routine.tasks[3].done && routine.tasks[3].planned(day.offset(3)))
    precondition(routine.tasks.filter { $0.recurrence != nil }.count == 1)
    routine.archived = true
    precondition(routine.generateRepeats(through:day.offset(7)) == 0)
    routine.archived = false
    precondition(routine.generateRepeats(through:day.offset(500)) == 365)
    try Book(projects:[routine]).validate()
    let note = NotebookEntry(title:"绘图",body:"旧素材",projectID:p.id,idea:true)
    source.put(note)
    precondition(source.find("旧素材").first?.kind == tr("灵感", "Idea"))
    precondition(source.find(tr("梳理了委托", "Defined quest")).contains { $0.kind == tr("进展", "Progress") })
    precondition(source.find("#BUG").first?.title == p.tasks[2].title && p.tasks[2].matches("#美术"))
    precondition(source.find("").contains { $0.title == tr("回收站", "Trash") })
    source.trashTask(p.tasks[2].id,in:p.id)
    let removed = source.trash[0].id
    precondition(source.projects[0].tasks[2].parentID == nil && source.allTimes.isEmpty)
    source.trashProject(p.id)
    let projectID = source.trash[0].id
    precondition(source.entries[0].projectID == nil && (try? source.recover(removed)) == nil)
    try source.save(to:url)
    var restored = try Book.read(url)
    try restored.recover(projectID)
    try restored.recover(removed)
    let recovered = restored.projects[0]
    precondition(recovered.tasks[2].spent == 10 && recovered.tasks[2].percent == 60)
    precondition(recovered.tasks[3].parentID == p.tasks[2].id && recovered.tasks[6].links.contains(p.tasks[2].id))
    precondition(restored.entries[0].projectID == p.id && restored.trash.isEmpty)
    restored.trashNote(note.id)
    try restored.recover(restored.trash[0].id)
    precondition(restored.entries.first?.body == "旧素材")
    restored.trashTask(p.tasks[2].id,in:p.id)
    try restored.supplement(p.tasks[0].id,start:day,end:day.addingTimeInterval(10),note:"",now:day.offset(1))
    precondition((try? restored.recover(restored.trash[0].id)) == nil && restored.trash.count == 1)
    print("通过：0.5/0.6 迁移、模板隔离、重复补建和月底、标签搜索、笔记与进展、回收恢复与工时冲突。")
}
