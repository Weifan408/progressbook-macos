import Foundation
import CryptoKit
import Darwin

extension Date {
    var localFileDate: String {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year,.month,.day],from:self)
        return String(format:"%04d-%02d-%02d",parts.year!,parts.month!,parts.day!)
    }
}

enum BackupIssue: LocalizedError {
    case checksum, stale, busy, changed, missing
    var errorDescription: String? {
        switch self {
        case .checksum: return tr("文件与创建备份时的校验值不符，请选择其他副本。", "Checksum mismatch. Choose another backup.")
        case .stale: return tr("磁盘资料已更改。请先导出需要保留的内容，再重新打开进度簿。", "Data changed on disk. Export your changes and reopen ProgressBook.")
        case .busy: return tr("暂时无法锁定资料文件夹。请检查写入权限，或等待其他窗口保存后再试。", "Cannot lock the data folder. Check permissions or wait for other saves.")
        case .changed: return tr("备份在预览后发生了变化，请刷新列表并重新核对。", "Backup changed since preview. Refresh and check again.")
        case .missing: return tr("主文件缺失，但发现已有备份。请从备份中心选择要恢复的资料。", "Library missing. Choose a backup in Backup Center.")
        }
    }
}

struct BackupPreview {
    let source: URL
    let digest: String
    let verified: Bool
    let book: Book

    static func hash(_ data:Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    init(_ url:URL) throws {
        let bytes = try Data(contentsOf:url)
        source = url
        digest = Self.hash(bytes)
        let check = url.appendingPathExtension("sha256")
        verified = FileManager.default.fileExists(atPath:check.path)
        if verified {
            guard try String(contentsOf:check,encoding:.utf8).clean == digest else { throw BackupIssue.checksum }
        }
        book = try Book.decode(bytes)
    }
    func checkSource() throws {
        guard try Self.hash(Data(contentsOf:source)) == digest else { throw BackupIssue.changed }
    }
    static func write(_ bytes:Data, to url:URL) throws {
        let digest = hash(bytes)
        try digest.write(to:url.appendingPathExtension("sha256"),atomically:true,encoding:.utf8)
        try bytes.write(to:url,options:.atomic)
        guard try hash(Data(contentsOf:url)) == digest else { throw BackupIssue.checksum }
    }
}

struct BackupFile: Identifiable {
    let id: URL
    let modified: Date
    let size: Int64
    var label: String {
        let name = id.lastPathComponent
        if name == "book.json.bak" { return tr("上一次保存", "Previous save") }
        if name.hasPrefix("book.json.v") { return tr("升级前 · 格式 ", "Before upgrade · Format ") + id.pathExtension.dropFirst() }
        if name.hasSuffix("-daily.json") { return tr("每日自动备份", "Daily backup") }
        if name.hasSuffix("-weekly.json") { return tr("每周自动备份", "Weekly backup") }
        if name.hasPrefix("before-") { return tr("恢复前的资料", "Before restore") }
        if name.hasPrefix("manual-") { return tr("手动备份", "Manual backup") }
        return name
    }
    init(_ url:URL) throws {
        let info = try url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
        id = url
        size = Int64(info.fileSize ?? 0)
        modified = info.contentModificationDate ?? .distantPast
    }
}

struct BackupStore {
    let main: URL
    var folder: URL { main.deletingLastPathComponent().appendingPathComponent("Backups") }
    private let fm = FileManager.default

    func history() throws -> [BackupFile] {
        var urls = (["bak"] + (1...6).map { "v\($0)" }).map { main.appendingPathExtension($0) }
            .filter { fm.fileExists(atPath:$0.path) }
        if fm.fileExists(atPath:folder.path) {
            urls += try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
                .filter { $0.pathExtension.lowercased() == "json" }
        }
        return try urls.map(BackupFile.init).sorted { $0.modified > $1.modified }
    }

    func snapshot(_ data:Data, beforeRestore:Bool = false) throws -> URL {
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        let prefix = beforeRestore ? "before" : "manual"
        let url = folder.appendingPathComponent("\(prefix)-\(Date().localFileDate)-\(UUID().uuidString).json")
        try BackupPreview.write(data,to:url)
        return url
    }

    // All app writers share the same lock across atomic replacements of the main file.
    func persist(_ next:Book, expected:Data?, restoring:Bool, locked:Bool,
                 cadence:BackupCadence) throws -> Data {
        let bytes = try next.data()
        try fm.createDirectory(at:main.deletingLastPathComponent(),withIntermediateDirectories:true)
        let fd = open(main.appendingPathExtension("lock").path,O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK,0o600)
        guard fd >= 0 else { throw BackupIssue.busy }
        defer { close(fd) }
        let disk = fm.fileExists(atPath:main.path) ? try Data(contentsOf:main) : nil
        guard disk == expected else { throw BackupIssue.stale }
        guard disk != bytes else { return bytes }
        if let disk {
            if locked {
                guard restoring else { throw DataIssue.invalid }
                try disk.write(to:main.appendingPathExtension("damaged-" + UUID().uuidString),options:.withoutOverwriting)
            } else {
                if restoring { _ = try snapshot(disk,beforeRestore:true) }
                try cadence.snapshot(disk,directory:folder)
                try Book.preserve(disk,at:main)
            }
        }
        try bytes.write(to:main,options:.atomic)
        return bytes
    }
}
