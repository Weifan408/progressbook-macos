import Foundation

@main struct ProgressCLI {
    static let help = AppLanguage.english ? """
    Run in the linked project root:
      progressbook-cli list
      progressbook-cli update --task "Name or UUID" --note "Work" [--progress 0...99] [--next "Next step"]
      progressbook-cli update --task UUID --note "Delivery" --done --evidence "Checks and results"
    Use --id UUID to reuse the same event ID on retries.
    """ : """
    在已关联的项目根目录中运行
      progressbook list
      progressbook update --task "任务名称或 UUID" --note "工作内容" [--progress 0...99] [--next "下一步"]
      progressbook update --task UUID --note "交付内容" --done --evidence "验收依据"
    可用 --id UUID 指定事件编号。重试同一事件请沿用原编号。
    """
    static func main() {
        do { try run() }
        catch {
            FileHandle.standardError.write(Data((tr("进度簿 · ", "ProgressBook · ") + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func run() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first, command != "--help" else { print(help); return }
        guard command == "list" || command == "update" else { throw SyncError(help) }
        let folder = SyncFolder(root:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).resolvingSymlinksInPath())
        let config = try folder.load()
        if command == "list" {
            guard args.count == 1 else { throw SyncError(help) }
            print(String(decoding:try SyncFolder.encode(config),as:UTF8.self))
            return
        }
        var flags = [String:String]()
        var i = 1
        while i < args.count {
            let key = args[i]
            guard flags[key] == nil else { throw SyncError(tr("重复参数 ", "Duplicate option ") + key) }
            if key == "--done" { flags[key] = "100"; i += 1; continue }
            guard ["--task","--note","--progress","--next","--evidence","--id"].contains(key),
                  i+1 < args.count else { throw SyncError(help) }
            flags[key] = args[i+1]
            i += 2
        }
        guard let title = flags["--task"], let note = flags["--note"] else { throw SyncError(help) }
        let task = try config.resolve(title)
        var progress:Int?
        if let raw = flags["--progress"] {
            guard flags["--done"] == nil, let value = Int(raw), (0...99).contains(value) else {
                throw SyncError(tr("进度请输入 0 至 99，完成请用 --done --evidence。", "Enter 0–99 or use --done --evidence."))
            }
            progress = value
        } else if flags["--done"] != nil { progress = 100 }
        guard let id = UUID(uuidString:flags["--id"] ?? UUID().uuidString) else { throw SyncError(tr("事件编号应为 UUID。", "Event ID must be a UUID.")) }
        let event = SyncEvent(id:id,project:config.project,task:task,createdAt:Date().timeIntervalSince1970,
                              note:note,progress:progress,next:flags["--next"],evidence:flags["--evidence"])
        let filename = id.uuidString + ".json"
        for dir in [folder.archive,folder.inbox] {
            let file = dir.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath:file.path) {
                let old = try JSONDecoder().decode(SyncEvent.self,from:SyncFolder.read(file))
                guard old.matchesRetry(event) else { throw SyncError(tr("编号已用于另一条记录。", "Event ID already used.")) }
                print(tr("已提交过此事件，未重复写入 \(id)", "Already submitted \(id)"))
                return
            }
        }
        try folder.enqueue(event)
        print(tr("已排队 \(id) · 请在进度簿的「自动同步」中查看处理结果。", "Queued \(id) · Check Auto sync in ProgressBook."))
    }
}
