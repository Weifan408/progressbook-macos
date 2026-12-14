import Foundation

struct SyncError: LocalizedError {
    let message: String
    init(_ message:String) { self.message = message }
    var errorDescription: String? { message }
}

struct SyncTask: Codable, Equatable {
    let id:UUID
    let title:String
    let stage:String
    let percent:Int
}

struct SyncConfig: Codable, Equatable {
    let version:Int
    let project:UUID
    let tasks:[SyncTask]

    func resolve(_ text:String) throws -> UUID {
        let key = text.trimmingCharacters(in:.whitespacesAndNewlines)
        let matches = tasks.filter { task in UUID(uuidString:key).map { $0 == task.id } ?? (task.title == key) }
        guard !matches.isEmpty else { throw SyncError(tr("找不到底层任务，请先在进度簿中创建任务并刷新关联。", "Leaf task missing. Create it and refresh the link.")) }
        guard matches.count == 1 else { throw SyncError(tr("任务重名，请改用任务 UUID。", "Duplicate task name. Use the UUID.")) }
        return matches[0].id
    }
}

struct SyncEvent: Codable, Equatable {
    let id:UUID
    let project:UUID
    let task:UUID
    var createdAt:Double
    let note:String
    var progress:Int?
    var next:String?
    var evidence:String?

    func matchesRetry(_ other:Self) -> Bool {
        var value = self
        value.createdAt = other.createdAt
        return value == other
    }
    func validate() throws {
        guard !note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              [note,next ?? "",evidence ?? ""].allSatisfy({ $0.utf8.count <= 8192 }) else {
            throw SyncError(tr("请填写工作内容，每个文本字段限 8192 字节。", "Describe the work. Limit each field to 8192 bytes."))
        }
        if let progress {
            guard (0...100).contains(progress) else { throw SyncError(tr("进度应在 0 到 100 之间。", "Progress must be 0–100.")) }
            if progress == 100 && (evidence ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                throw SyncError(tr("标记完成需要提供验收依据。", "Completion requires evidence."))
            }
        }
        guard createdAt.isFinite, createdAt > 0, createdAt <= Date().timeIntervalSince1970 + 5 else {
            throw SyncError(tr("请核对事件时间。", "Check event time."))
        }
    }
}

struct SyncFolder {
    let root:URL
    var base:URL { root.appendingPathComponent(".progressbook",isDirectory:true) }
    var inbox:URL { base.appendingPathComponent("events",isDirectory:true) }
    var archive:URL { base.appendingPathComponent("processed",isDirectory:true) }
    var config:URL { base.appendingPathComponent("config.json") }
    private let fm = FileManager.default

    static func encode<T:Encodable>(_ value:T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    static func read(_ url:URL,max:Int = 128*1024) throws -> Data {
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isSymbolicLink != true, info.isRegularFile == true, let size = info.fileSize, size <= max else {
            throw SyncError(tr("需要普通文件，且文件大小不能超过 \(max/1024) KB。", "Choose a regular file up to \(max/1024) KB."))
        }
        return try Data(contentsOf:url)
    }
    private func directory(_ url:URL,create:Bool) throws {
        if create && !fm.fileExists(atPath:url.path) {
            try fm.createDirectory(at:url,withIntermediateDirectories:false)
        }
        let info = try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey])
        guard info.isDirectory == true, info.isSymbolicLink != true,
              url.resolvingSymlinksInPath().path == url.standardizedFileURL.path else {
            throw SyncError(tr("同步目录不能是符号链接。", "Sync folder cannot be a symlink."))
        }
    }
    func load() throws -> SyncConfig {
        try directory(base,create:false)
        try directory(inbox,create:false)
        try directory(archive,create:false)
        let value = try JSONDecoder().decode(SyncConfig.self,from:Self.read(config,max:16*1024*1024))
        guard value.version == 1 else { throw SyncError(tr("不支持这个同步配置版本。", "Unsupported sync format.")) }
        return value
    }
    func setup(_ value:SyncConfig) throws {
        try directory(base,create:true)
        if fm.fileExists(atPath:config.path) {
            guard try load().project == value.project else { throw SyncError(tr("此目录属于另一个项目，请选择其他目录。", "Folder belongs to another project.")) }
        }
        try directory(inbox,create:true)
        try directory(archive,create:true)
        let ignore = base.appendingPathComponent(".gitignore")
        if !fm.fileExists(atPath:ignore.path) {
            try Data("*\n".utf8).write(to:ignore,options:.withoutOverwriting)
        }
        try publish(value)
    }
    func publish(_ value:SyncConfig) throws {
        let bytes = try Self.encode(value)
        guard bytes.count <= 16*1024*1024 else { throw SyncError(tr("任务列表超过配置文件大小限制。", "Task index exceeds size limit.")) }
        try bytes.write(to:config,options:.atomic)
    }
    func enqueue(_ event:SyncEvent) throws {
        try event.validate()
        let file = event.id.uuidString + ".json"
        let bytes = try Self.encode(event)
        guard bytes.count <= 128*1024 else { throw SyncError(tr("记录过长，请缩短内容。", "Shorten the entry.")) }
        let temp = inbox.appendingPathComponent("." + UUID().uuidString + ".tmp")
        try bytes.write(to:temp,options:.withoutOverwriting)
        defer { try? fm.removeItem(at:temp) }
        try fm.moveItem(at:temp,to:inbox.appendingPathComponent(file))
    }
    func pending() throws -> [URL] {
        try fm.contentsOfDirectory(at:inbox,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    func finish(_ url:URL,event:SyncEvent) throws {
        guard try JSONDecoder().decode(SyncEvent.self,from:Self.read(url)) == event else {
            throw SyncError(tr("文件在处理时变化，下轮重新核对。", "File changed. Will recheck."))
        }
        try directory(archive,create:false)
        let dest = archive.appendingPathComponent(url.lastPathComponent)
        try fm.moveItem(at:url,to:fm.fileExists(atPath:dest.path)
                        ? archive.appendingPathComponent("duplicate-\(UUID().uuidString).json") : dest)
    }
}
