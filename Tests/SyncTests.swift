import Foundation

func exerciseSync(_ root:URL) throws {
    let root = root.resolvingSymlinksInPath()
    let fm = FileManager.default
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    let link = SyncLink(id:UUID(),path:root.path)
    var p = Project(id:link.id,title:"同步用例")
    let stage = p.stages[0].id
    let parent = Work(title:"父任务",stageID:stage)
    let a = Work(title:"背包排列",stageID:stage,parentID:parent.id,effort:3)
    let b = Work(title:"验收",stageID:stage,parentID:parent.id,dependencies:[a.id])
    p.tasks = [parent,a,b]
    var book = Book(projects:[p])
    let folder = link.folder
    try folder.setup(p.syncConfig)
    try book.validate()
    let config = try folder.load()
    precondition(config.tasks.count == 2)
    let byName = try config.resolve(a.title)
    precondition(byName == a.id)
    var same = p
    same.tasks.append(Work(title:a.title,stageID:stage))
    precondition((try? same.syncConfig.resolve(a.title)) == nil)
    let byID = try same.syncConfig.resolve(a.id.uuidString)
    precondition(byID == a.id)
    precondition((try? folder.setup(Project(title:"另一个项目").syncConfig)) == nil)
    let rules = CodexRules(executable:"/tmp/John's app/progressbook-cli")
    let file = root.appendingPathComponent("AGENTS.md")
    try "# 原规则".write(to:file,atomically:true,encoding:.utf8)
    try rules.install(at:root)
    try rules.install(at:root)
    let text = try String(contentsOf:file)
    precondition(text.hasPrefix("# 原规则") && text.components(separatedBy:CodexRules.start).count == 2)
    func submit(_ args:[String], success:Bool = true) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent(".build/progressbook-cli-test")
        proc.currentDirectoryURL = root
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()
        precondition((proc.terminationStatus == 0) == success, "命令行状态错误 \(args)")
    }
    try submit(["list"])
    try submit(["update","--task",a.title,"--note","未验收","--done"],success:false)
    try submit(["update","--task","不存在","--note","测试"],success:false)
    let eventID = UUID()
    let args = ["update","--task",a.title,"--note","完成排列","--done","--evidence","用例通过","--id",eventID.uuidString]
    try submit(args)
    try submit(args)
    let invalid = folder.inbox.appendingPathComponent("bad.json")
    try Data("{".utf8).write(to:invalid)
    var paused = link
    paused.paused = true
    precondition(SyncBatch(paused,book:book).changes == 0)
    let queued = SyncBatch(link,book:book)
    precondition(queued.changes == 1 && queued.problems.count == 1)
    let pending = try folder.pending()
    precondition(pending.count == 2)
    let event = queued.accepted[0].1
    var dependent = SyncEvent(id:UUID(),project:p.id,task:b.id,createdAt:Date().timeIntervalSince1970,note:"尝试推进",progress:40)
    precondition((try? book.applySync(dependent,linked:link.id)) == nil)
    dependent = SyncEvent(id:UUID(),project:p.id,task:parent.id,createdAt:Date().timeIntervalSince1970,note:"父任务",progress:40)
    precondition((try? book.applySync(dependent,linked:link.id)) == nil)
    precondition((try? book.applySync(event,linked:UUID())) == nil)
    var saved = try Book.decode(queued.book.data())
    precondition(saved.projects[0].tasks.progress == 75 && saved.projects[0].plan.percent(parent) == 75)
    precondition(saved.projects[0].tasks[1].history.last?.note.contains("用例通过") == true)
    var conflict = event
    conflict.progress = 15
    precondition((try? saved.applySync(conflict,linked:link.id)) == nil)
    let replay = SyncBatch(link,book:saved)
    precondition(replay.changes == 0 && replay.accepted.count == 1)
    precondition(replay.acknowledge().count == 1)
    try submit(args)
    let left = try folder.pending()
    precondition(left.map { $0.resolvingSymlinksInPath().path } == [invalid.resolvingSymlinksInPath().path], "\(left) != \(invalid)")
    let receipt = saved.receipts[0]
    try saved.reverseSync(receipt)
    precondition(saved.projects[0].tasks.progress == 0 && saved.receipts[0].undone)
    let duplicate = try saved.applySync(event,linked:link.id)
    precondition(!duplicate && saved.projects[0].tasks[1].history.isEmpty)
    book.keepingSyncIDs(from:queued.book)
    precondition(book.receipts.first?.undone == true)
    try submit(["update","--task",a.id.uuidString,"--note","新进展","--progress","50","--next","整理测试"])
    let updated = SyncBatch(link,book:saved)
    precondition(updated.changes == 1 && updated.book.projects[0].tasks[1].next == "整理测试")
    var changed = updated.book
    changed.projects[0].tasks[1].record(75,"手动更新")
    precondition(!changed.canReverse(changed.receipts.last!))
    try changed.validate()
    let stale = SyncEvent(id:UUID(),project:p.id,task:a.id,createdAt:Date().timeIntervalSince1970-800,note:"过时记录")
    precondition((try? changed.applySync(stale,linked:p.id)) == nil)
    let rollback = SyncEvent(id:UUID(),project:p.id,task:a.id,createdAt:Date().timeIntervalSince1970,note:"进度倒退",progress:10)
    precondition((try? changed.applySync(rollback,linked:p.id)) == nil)
    var timed = Book(projects:[p])
    try timed.begin(a.id,minutes:nil)
    precondition((try? timed.applySync(event,linked:p.id)) == nil)
    let other = root.appendingPathComponent("另一个目录")
    try fm.createDirectory(at:other,withIntermediateDirectories:false)
    try fm.createSymbolicLink(at:other.appendingPathComponent(".progressbook"),withDestinationURL:folder.base)
    precondition((try? SyncFolder(root:other).setup(p.syncConfig)) == nil)
    print("通过：同步 CLI、目录隔离、重名匹配、验收与依赖保护、坏文件隔离、离线补录、重复过滤、撤销与规则更新。")
}
