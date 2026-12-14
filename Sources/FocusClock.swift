import SwiftUI

// Isolate one-second updates from the rest of the workspace.
@MainActor final class FocusClock: ObservableObject {
    @Published var now = Date()
    private var ticker: Timer?
    private var lastCheckpoint = Date.distantPast
    private var lastReminder = 0

    func track(_ store:Store) {
        ticker?.invalidate()
        ticker = nil
        now = Date()
        guard let session = store.book.timer, session.since != nil else { return }
        lastReminder = session.elapsed(now) / 3000
        checkpoint(store)
        let ticker = Timer(timeInterval:1,repeats:true) { [weak self, weak store] _ in
            Task { @MainActor [weak self, weak store] in
                guard let self, let store, let timer = store.book.timer, timer.since != nil else { return }
                self.now = Date()
                let finished = timer.complete(self.now)
                if finished || self.now.timeIntervalSince(self.lastCheckpoint) >= 10 { self.checkpoint(store) }
                let intervals = timer.elapsed(self.now) / 3000
                if finished || (timer.limit == nil && intervals > self.lastReminder) {
                    self.lastReminder = intervals
                    if UserDefaults.standard.bool(forKey:"restSound") { NSSound.beep() }
                }
                if finished { self.ticker?.invalidate(); self.ticker = nil }
            }
        }
        self.ticker = ticker
        RunLoop.main.add(ticker,forMode:.common)
    }
    func checkpoint(_ store:Store) {
        guard let key = store.book.timer?.checkpointKey else { return }
        lastCheckpoint = Date()
        UserDefaults.standard.set(lastCheckpoint,forKey:key)
    }
}

struct FocusSidebarLabel: View {
    @ObservedObject var clock: FocusClock
    let session: FocusSession?
    var body: some View {
        let title = session.map { timer in
            timer.complete(clock.now) ? tr("专注 · 已到时", "Focus · Time’s up") : timer.since == nil ? tr("专注 · 已暂停", "Focus · Paused") : tr("专注 · 计时中", "Focus · Running")
        } ?? tr("专注", "Focus")
        Label(title,systemImage:"timer")
    }
}

struct FocusMenuLabel: View {
    @ObservedObject var clock: FocusClock
    let session: FocusSession?
    var body: some View {
        if let session {
            Text(session.complete(clock.now) ? tr("休息一下", "Take a break") : (session.since == nil ? "Ⅱ " : "") + session.display(clock.now))
                .monospacedDigit()
        } else {
            Image(systemName:"checkmark.circle").accessibilityLabel(tr("进度簿", "ProgressBook"))
        }
    }
}

extension Store {
    func chooseFocus(_ id:UUID, tomato:Bool = false) {
        if book.timer == nil { focusChoice = id; self.tomato = tomato }
        page = .focus
    }

    func beginFocus(_ id:UUID, minutes:Int?) {
        var next = book
        do {
            try next.begin(id,minutes:minutes)
            if commit(next) { focusChoice = id }
        } catch { saveError = error.localizedDescription }
    }
    func pauseOrResume() {
        guard var timer = book.timer, !timer.complete(Date()), sheet == nil, prompt == nil else { return }
        var next = book
        if timer.since == nil { timer.resume(Date()) } else { timer.pause(Date()) }
        next.timer = timer
        commit(next)
    }
    func finishFocus() {
        guard let timer = book.timer, sheet == nil, prompt == nil else { return }
        var next = book
        do {
            try next.finish()
            if commit(next), let (p,w) = next.target(timer.taskID) {
                focusChoice = w.id
                sheet = .update(p,w)
            }
        } catch { saveError = error.localizedDescription }
    }
    func discardFocus() {
        prompt = Prompt(title:tr("放弃本次计时？", "Discard session?"),body:tr("本次计时的所有片段都会丢弃。此前保存的工时会保留。", "All segments in this session will be lost. Previously saved time stays."),action:tr("放弃", "Discard")) {
            var next = self.book
            next.timer = nil
            self.commit(next)
        }
    }
    func removeTime(_ row:TimeRow) {
        prompt = Prompt(title:tr("删除这段工时？", "Delete time entry?"),body:row.work.title + " · " + row.entry.start.shortDay + " · " + durationText(row.entry.seconds) + tr("。跨日记录会整段删除。", ". This deletes the entire entry across days."),action:tr("删除", "Delete")) {
            guard var (p,w) = self.book.target(row.work.id) else { return }
            w.timeEntries?.removeAll { $0.id == row.id }
            p.put(w)
            self.save(p)
        }
    }
}
