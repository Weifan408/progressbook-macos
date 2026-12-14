import Foundation

enum ProjectSymbol: String, Codable, CaseIterable {
    case folder = "folder.fill", game = "gamecontroller.fill", code = "chevron.left.forwardslash.chevron.right"
    case app = "macwindow", cube = "cube.fill", design = "paintpalette.fill", study = "book.fill"
    case lab = "flask.fill", star = "star.fill", work = "briefcase.fill", music = "music.note", leaf = "leaf.fill"

    var title: String {
        switch self {
        case .folder: return tr("文件夹", "Folder")
        case .game: return tr("游戏", "Game")
        case .code: return tr("代码", "Code")
        case .app: return tr("应用", "App")
        case .cube: return tr("模型", "Model")
        case .design: return tr("设计", "Design")
        case .study: return tr("学习", "Study")
        case .lab: return tr("实验", "Lab")
        case .star: return tr("收藏", "Favorite")
        case .work: return tr("工作", "Work")
        case .music: return tr("音乐", "Music")
        case .leaf: return tr("生活", "Life")
        }
    }
}

enum Lane: String, CaseIterable, Identifiable {
    case pending = "待开始", active = "进行中", held = "受阻", finished = "已完成"
    var id: String { rawValue }
}

enum WorkflowError: LocalizedError {
    case parent, waiting, reason, reset
    var errorDescription: String? {
        switch self {
        case .parent: return tr("请在子任务中更新进度。", "Update progress on subtasks.")
        case .waiting: return tr("请先完成前置任务。点击卡片可以查看正在等待的任务。", "Finish prerequisites first. Click the card for details.")
        case .reason: return tr("请填写受阻原因。", "Enter a blocker.")
        case .reset: return tr("要移回待开始，需要确认将进度重置为 0%。", "Confirm reset to 0% to move back to To Do.")
        }
    }
}

extension Plan {
    func lane(_ task: Work) -> Lane {
        if task.done { return .finished }
        if task.blocked || !waiting(task).isEmpty { return .held }
        return task.started ? .active : .pending
    }
    func moved(_ work: Work, to lane: Lane, reason: String = "", reset: Bool = false) throws -> Work {
        guard !summary(work) else { throw WorkflowError.parent }
        if self.lane(work) == lane { return work }
        guard waiting(work).isEmpty else { throw WorkflowError.waiting }
        var copy = work
        let previous = work.done ? work.history.last(where: { $0.to < 100 }) : work.history.last
        let next = previous?.next ?? ""
        let percent = previous?.to ?? 0
        switch lane {
        case .pending:
            guard work.percent == 0 || reset else { throw WorkflowError.reset }
            copy.record(0,tr("移回待开始", "Move to To Do"),next:next,started:false)
        case .active:
            copy.record(percent,work.done ? tr("重新打开任务", "Reopen task") : work.blocked ? tr("解除阻碍", "Unblock") : tr("开始处理", "Start work"),next:next,started:true)
        case .held:
            guard !reason.clean.isEmpty else { throw WorkflowError.reason }
            copy.record(percent,tr("标记为受阻", "Mark blocked"),next:next,block:reason)
        case .finished:
            copy.record(100,tr("完成任务", "Complete task"))
        }
        return copy
    }
}

enum BackupCadence: String, CaseIterable {
    case off = "关闭", daily = "每天", weekly = "每周"

    func snapshot(_ data: Data, directory: URL, now: Date = Date()) throws {
        guard self != .off else { return }
        let date = self == .daily ? now : now.monday
        let filename = date.localFileDate + (self == .daily ? "-daily.json" : "-weekly.json")
        let file = directory.appendingPathComponent(filename)
        let fm = FileManager.default
        guard !fm.fileExists(atPath:file.path) else { return }
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        try BackupPreview.write(data,to:file)
    }
}
