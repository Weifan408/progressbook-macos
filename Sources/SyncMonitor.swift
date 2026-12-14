import SwiftUI

@MainActor final class SyncMonitor: ObservableObject {
    @Published private(set) var links = [SyncLink]()
    @Published private(set) var problems = [UUID:[SyncProblem]]()
    @Published private(set) var checked = [UUID:Date]()
    @Published private(set) var busy = false
    private var timer:Timer?
    private let key = "localSyncLinks.v1"
    var revision = 0

    init() {
        if let data = UserDefaults.standard.data(forKey:key),
           let saved = try? JSONDecoder().decode([SyncLink].self,from:data) { links = saved }
    }
    func start(_ store:Store) {
        guard timer == nil else { return }
        let ticker = Timer(timeInterval:5,repeats:true) { [weak self, weak store] _ in
            Task { @MainActor [weak self, weak store] in
                if let store { self?.scan(store) }
            }
        }
        ticker.tolerance = 1
        timer = ticker
        RunLoop.main.add(ticker,forMode:.default)
        scan(store)
    }
    func link(_ id:UUID) -> SyncLink? { links.first { $0.id == id } }
    private func save() {
        revision += 1
        UserDefaults.standard.set(try? JSONEncoder().encode(links),forKey:key)
    }
    func attach(_ project:Project,root:URL) throws {
        let url = root.resolvingSymlinksInPath().standardizedFileURL
        guard !links.contains(where:{ $0.id != project.id && $0.path == url.path }) else {
            throw SyncError(tr("此目录已关联其他项目。", "Folder already linked to another project."))
        }
        let link = SyncLink(id:project.id,path:url.path)
        try link.folder.setup(project.syncConfig)
        links.removeAll { $0.id == project.id }
        links.append(link)
        problems[project.id] = nil
        checked[project.id] = nil
        save()
    }
    func detach(_ id:UUID) {
        links.removeAll { $0.id == id }
        problems[id] = nil
        checked[id] = nil
        save()
    }
    func toggle(_ id:UUID) {
        guard let index = links.firstIndex(where:{ $0.id == id }) else { return }
        links[index].paused.toggle()
        save()
    }
    func restored() {
        for index in links.indices { links[index].paused = true }
        checked = [:]
        problems = [:]
        save()
    }
    func scan(_ store:Store,manual:Bool = false) {
        guard !busy, store.canOpenPalette, NSApp.modalWindow == nil else { return }
        let enabled = links.filter { link in !link.paused && store.book.active.contains { $0.id == link.id } }
        guard !enabled.isEmpty else { return }
        busy = true
        Task {
            defer { busy = false }
            var count = 0
            for link in enabled {
                guard self.link(link.id) == link, store.canOpenPalette else { continue }
                let snapshot = store.book
                let version = revision
                let batch = await Task.detached(priority:.utility) { SyncBatch(link,book:snapshot) }.value
                guard version == revision, store.canOpenPalette, NSApp.modalWindow == nil else { continue }
                if batch.changes > 0 {
                    guard store.commit(batch.book) else { return }
                    count += batch.changes
                }
                let errors = await Task.detached(priority:.utility) { batch.acknowledge() }.value
                if self.link(link.id) == link {
                    if !errors.isEmpty || problems[link.id] != nil {
                        problems[link.id] = errors.isEmpty ? nil : errors
                    }
                    checked[link.id] = Date()
                }
            }
            if count > 0 { store.message = tr("Codex 已同步 \(count) 条进展", "Codex updates synced: \(count)") }
            else if manual { store.message = tr("检查结束，未导入新记录", "Checked. No new entries.") }
        }
    }
}

extension Store {
    var syncRules:CodexRules {
        let path = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/progressbook-cli").path
        return CodexRules(executable:path)
    }

    func selectSyncFolder(_ project:Project) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = tr("关联并开启同步", "Link & enable sync")
        panel.message = tr("仅选择可信项目。进度簿会写入 .progressbook 下的任务名称、编号、阶段和进度，并自动接收此目录中的记录。", "Choose a trusted folder. ProgressBook writes task names, IDs, stages and progress to .progressbook and accepts local events.")
        guard panel.runModal() == .OK, let root = panel.url,
              let current = book.active.first(where:{ $0.id == project.id }) else { return }
        do {
            try sync.attach(current,root:root)
            sync.scan(self)
            message = tr("已关联项目，请设置 Codex 规则", "Linked. Configure Codex rules.")
        } catch { saveError = error.localizedDescription }
    }
    func reverse(_ receipt:SyncReceipt) {
        prompt = Prompt(title:tr("撤销这条同步记录？", "Undo this update?"),
                        body:tr("移除本条工作日志，将任务从 \(receipt.to)% 恢复到 \(receipt.from)%。相同事件编号不会再次导入。", "Remove this entry and change progress from \(receipt.to)% to \(receipt.from)%. The event ID stays processed."),
                        action:tr("撤销同步", "Undo sync")) {
            var next = self.book
            do {
                try next.reverseSync(receipt)
                if self.commit(next) { self.message = tr("已撤销同步", "Sync undone") }
            } catch { self.saveError = error.localizedDescription }
        }
    }
}
