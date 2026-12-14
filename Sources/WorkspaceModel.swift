import Foundation

enum Page: Hashable, Codable {
    case project(UUID), overview, next, journal, archive, today, calendar, notebook, review, focus, dashboard, tags, trash, reports, sync

    static func restored(_ data: Data?, in book: Book) -> Page {
        guard let data, let page = try? JSONDecoder().decode(Page.self,from:data) else { return .dashboard }
        if case .project(let id) = page, !book.active.contains(where: { $0.id == id }) { return .dashboard }
        return page
    }
}

extension Project {
    mutating func scheduleSelection(_ ids:Set<UUID>, on date:Date, included:Bool) -> Int {
        guard !archived else { return 0 }
        let eligible = Set(plan.leaves.filter { ids.contains($0.id) && !$0.done && $0.planned(date) != included }.map(\.id))
        for i in tasks.indices where eligible.contains(tasks[i].id) {
            tasks[i].schedule(date,included:included)
        }
        return eligible.count
    }
}
