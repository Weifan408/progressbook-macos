import SwiftUI

private struct WorkChoice: Identifiable {
    let p: Project
    let w: Work
    var id: UUID { w.id }
}

private func choices(_ book:Book, completed:Bool) -> [WorkChoice] {
    book.active.flatMap { p in
        p.plan.leaves.filter { completed || !$0.done }.map { WorkChoice(p:p,w:$0) }
    }
}

private struct WorkSelector: View {
    let items: [WorkChoice]
    @Binding var choice: UUID?
    var body: some View {
        Picker(tr("计时任务", "Timed task"),selection:Binding(get:{ items.first(where:{ $0.id == choice })?.id ?? items.first?.id },
                                         set:{ choice = $0 })) {
            ForEach(items) { item in
                Text(item.p.title + " / " + item.p.stage(item.w.stageID) + " / " + item.w.title)
                    .tag(Optional(item.id))
            }
        }.labelsHidden().frame(maxWidth:.infinity).lineLimit(1)
    }
}

struct ManualTimeEditor: View {
    @EnvironmentObject var store: Store
    @State var choice: UUID?
    @State private var end = Calendar.current.dateInterval(of:.minute,for:Date())!.start
    @State private var start = Calendar.current.dateInterval(of:.minute,for:Date())!.start.addingTimeInterval(-1800)
    @State private var note = ""
    var body: some View {
        let items = choices(store.book,completed:true)
        let id = choice ?? items.first?.id
        SheetLayout(title:tr("补录工时", "Add time"),valid:id != nil && start < end,action:{
            guard let id else { return }
            var next = store.book
            do {
                try next.supplement(id,start:start,end:end,note:note)
                if store.commit(next) { store.message = tr("已补录 ", "Added manually ") + durationText(Int(end.timeIntervalSince(start))) }
            } catch { store.saveError = error.localizedDescription }
        }) {
            WorkSelector(items:items,choice:$choice)
            DatePicker(tr("开始时间", "Start time"),selection:$start).environment(\.locale,AppLanguage.locale)
            DatePicker(tr("结束时间", "End time"),selection:$end).environment(\.locale,AppLanguage.locale)
            HStack {
                ForEach([15,30,60],id:\.self) { n in
                    Button(tr("\(n) 分钟", "\(n) min")) { start = end.addingTimeInterval(-Double(60*n)) }
                }
                Spacer()
                if start < end { Text(durationText(Int(end.timeIntervalSince(start)))).monospacedDigit() }
                else { Text(tr("结束时间需晚于开始", "End must follow start")).foregroundStyle(.orange) }
            }
            TextField(tr("工作内容（选填）", "Work notes (optional)"),text:$note)
            Text(tr("补录会计入实际用时，不计入最长连续专注。", "Manual time counts toward total time and is excluded from focus streaks.")).font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct FocusPage: View {
    @EnvironmentObject var store: Store
    @AppStorage("tomatoMinutes") private var minutes = 25
    var body: some View {
        let items = choices(store.book,completed:false)
        let choice = items.first { $0.id == store.focusChoice } ?? items.first
        PageBody {
            HStack {
                Text(tr("专注", "Focus")).font(.largeTitle.bold())
                Spacer()
                Button { store.sheet = .manual(choice?.id) } label: {
                    Label(tr("补录工时", "Add time"),systemImage:"plus")
                }.disabled(store.book.timer != nil || choices(store.book,completed:true).isEmpty)
                .help(store.book.timer != nil ? tr("请先结束本次专注", "End this session first") : tr("补记已完成的工作时间", "Log past work"))
            }
            if let session = store.book.timer, let (p,w) = store.book.target(session.taskID) {
                RunningFocus(clock:store.clock,session:session,p:p,w:w,
                             today:TimeStats(store.book,range:TimePeriod.day.range(store.focusDay)).total)
            } else if let choice {
                HStack(spacing:24) {
                    VStack(alignment:.leading,spacing:13) {
                        WorkSelector(items:items,choice:$store.focusChoice)
                        Text(choice.w.comparison).foregroundStyle(.secondary).font(.callout)
                        HStack {
                            Picker(tr("模式", "Mode"),selection:$store.tomato) {
                                Text(tr("正计时", "Stopwatch")).tag(false)
                                Text(tr("番茄钟", "Pomodoro")).tag(true)
                            }.pickerStyle(.segmented).labelsHidden().frame(width:160)
                            if store.tomato {
                                Stepper(tr("\(minutes) 分钟", "\(minutes) min"),value:$minutes,in:1...120).fixedSize()
                            }
                        }
                        Button {
                            store.beginFocus(choice.id,minutes:store.tomato ? minutes : nil)
                        } label: {
                            Label(tr("开始专注", "Start focus"),systemImage:"play.fill").frame(minWidth:108)
                        }.buttonStyle(.borderedProminent).controlSize(.large).tint(choice.p.tint.color)
                    }
                    let today = TimeStats(store.book,range:TimePeriod.day.range(store.focusDay))
                    VStack(spacing:8) {
                        Image(systemName:"timer").font(.largeTitle).foregroundStyle(choice.p.tint.color)
                        Text(tr("今日工时", "Today’s time")).foregroundStyle(.secondary)
                        Text(durationText(today.total)).font(.title2.bold().monospacedDigit())
                    }.frame(minWidth:155,maxWidth:210)
                }.padding(22).background(choice.p.tint.color.opacity(0.065),in:RoundedRectangle(cornerRadius:16))
            } else {
                Empty(icon:"timer",title:tr("没有待专注的任务", "No tasks to focus on"),text:tr("在项目里添加任务后，即可开始计时。", "Add a task in a project to start timing."))
            }
            TimeAnalysis()
        }
    }
}

private struct RunningFocus: View {
    @EnvironmentObject var store: Store
    @ObservedObject var clock: FocusClock
    let session: FocusSession
    let p: Project
    let w: Work
    let today: Int
    var body: some View {
        let now = clock.now
        let done = session.complete(now)
        let paused = session.since == nil
        let elapsed = session.elapsed(now)
        let range = TimePeriod.day.range(store.focusDay)
        let current = session.segments.reduce(0) { $0 + $1.seconds(in:range) } + (session.current(now)?.seconds(in:range) ?? 0)
        let total = today + current
        let fraction = session.limit.map { Double(elapsed)/Double($0) } ?? Double(elapsed % 3600)/3600
        HStack(spacing:26) {
            ZStack {
                Circle().stroke(p.tint.color.opacity(0.13),lineWidth:7)
                Circle().trim(from:0,to:fraction).stroke(p.tint.color,style:StrokeStyle(lineWidth:7,lineCap:.round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing:6) {
                    Text(done ? tr("该休息了", "Break time") : paused ? tr("已暂停", "Paused") : session.limit == nil ? tr("正计时", "Stopwatch") : tr("番茄钟", "Pomodoro"))
                        .foregroundStyle(.secondary)
                    Text(session.display(now)).font(.system(size:26,weight:.semibold,design:.rounded).monospacedDigit())
                }
            }.frame(width:158,height:158)
            VStack(alignment:.leading,spacing:10) {
                Text(p.title + " / " + p.stage(w.stageID)).foregroundStyle(.secondary).lineLimit(1)
                Text(w.title).font(.title2.bold()).lineLimit(2)
                Text(tr("今日工时 ", "Time today ") + durationText(total)).monospacedDigit()
                if store.recovered {
                    Label(tr("已恢复到上次保存的计时点，离线时间已排除。", "Restored the last checkpoint. Offline time excluded."),systemImage:"arrow.clockwise").foregroundStyle(.orange)
                }
                HStack {
                    if !done {
                        Button(paused ? tr("继续", "Resume") : tr("暂停", "Pause")) { store.pauseOrResume() }
                    }
                    Button(tr("结束并记录进展", "Finish & log progress")) { store.finishFocus() }
                        .buttonStyle(.borderedProminent).tint(p.tint.color).disabled(elapsed == 0)
                    Button(tr("放弃", "Discard")) { store.discardFocus() }.buttonStyle(.link).foregroundStyle(.secondary)
                }.controlSize(.large)
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.padding(22).background(p.tint.color.opacity(0.065),in:RoundedRectangle(cornerRadius:16))
    }
}
