import Foundation

func exerciseBackups(_ folder:URL) throws {
    let store = BackupStore(main:folder.appendingPathComponent("book.json"))
    let sample = Book.example
    let date = Date().day
    precondition(date.localFileDate == date.addingTimeInterval(60).localFileDate)
    precondition(date.localFileDate != date.offset(-1).localFileDate)
    let initial = try store.persist(sample,expected:nil,restoring:false,locked:false,cadence:.daily)
    let manual = try store.snapshot(initial)
    let preview = try BackupPreview(manual)
    precondition(preview.verified && preview.book.projects[0].tasks.count == 7)
    var next = sample
    next.projects[0].title = "修改之后"
    let updated = try store.persist(next,expected:initial,restoring:false,locked:false,cadence:.daily)
    let backup = store.main.appendingPathExtension("bak")
    let bytes = try Data(contentsOf:backup)
    precondition(bytes == initial)
    let previous = try BackupPreview(backup)
    precondition(!previous.verified)
    let identical = try store.persist(next,expected:updated,restoring:false,locked:false,cadence:.daily)
    let original = try Data(contentsOf:backup)
    precondition(identical == updated && original == initial)
    do {
        _ = try store.persist(sample,expected:initial,restoring:true,locked:false,cadence:.off)
        preconditionFailure("未阻止过期写入")
    } catch BackupIssue.stale {}
    let restored = try store.persist(preview.book,expected:updated,restoring:true,locked:false,cadence:.daily)
    precondition(restored == initial)
    let files = try store.history()
    precondition(files.count == 4)
    let retained = try BackupPreview(files.first { $0.label == tr("恢复前的资料", "Before restore") }!.id)
    precondition(retained.verified && retained.book.projects.first?.title == "修改之后")
    try updated.write(to:manual)
    do { _ = try BackupPreview(manual); preconditionFailure() } catch BackupIssue.checksum {}
    do { try preview.checkSource(); preconditionFailure() } catch BackupIssue.changed {}
    let broken = Data(initial.prefix(120))
    try broken.write(to:store.main)
    precondition((try? BackupPreview(store.main)) == nil)
    let repaired = try store.persist(sample,expected:broken,restoring:true,locked:true,cadence:.daily)
    let saved = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        .first { $0.lastPathComponent.hasPrefix("book.json.damaged-") }!
    let damaged = try Data(contentsOf:saved)
    precondition(repaired == initial && damaged == broken)
    for version in 1...7 {
        var json = try JSONSerialization.jsonObject(with:initial) as! [String:Any]
        json["version"] = version
        let migrated = try Book.decode(JSONSerialization.data(withJSONObject:json))
        precondition(migrated.version == 7 && migrated.projects[0].tasks.progress == 42)
    }
    print("通过：备份检查、过期写入、重复保存、恢复前快照、异常文件保护、格式 1 至 7 读取。")
}
