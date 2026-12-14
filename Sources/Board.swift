import SwiftUI

extension Lane {
    var color: Color {
        switch self {
        case .pending: return .secondary
        case .active: return .blue
        case .held: return .orange
        case .finished: return .green
        }
    }
    var icon: String {
        switch self {
        case .pending: return "circle"
        case .active: return "circle.lefthalf.filled"
        case .held: return "pause.circle.fill"
        case .finished: return "checkmark.circle.fill"
        }
    }
}

extension Store {
    func transfer(_ task: Work, in p: Project, to lane: Lane, reason: String = "", reset: Bool = false) {
        guard let current = book.active.first(where:{ $0.id == p.id }),
              let live = current.tasks.first(where:{ $0.id == task.id }) else { return }
        do {
            let work = try current.plan.moved(live,to:lane,reason:reason,reset:reset)
            var copy = current
            copy.put(work)
            if save(copy) { message = tr("已移至「", "Moved to “") + localizedLabel(lane.rawValue) + tr("」", "”") }
        } catch WorkflowError.reason {
            sheet = .hold(current,live)
        } catch WorkflowError.reset {
            prompt = Prompt(title:tr("将「", "Move “") + live.title + tr("」移回待开始？", "” back to To Do?"),
                            body:tr("当前进度为 \(live.percent)%，将重置为 0%。之前的记录仍可在工作日志中查看。", "Progress will reset from \(live.percent)% to 0%. Past entries stay in the journal."),
                            action:tr("重置进度", "Reset progress")) {
                self.transfer(live,in:current,to:.pending,reset:true)
            }
        } catch { saveError = error.localizedDescription }
    }
}
struct HoldEditor: View {
    @EnvironmentObject var store: Store
    let p: Project
    let task: Work
    @State var reason = ""
    var body: some View {
        SheetLayout(title:tr("受阻 · ", "Blocked · ") + task.title,valid:!reason.clean.isEmpty,action:{
            store.transfer(task,in:p,to:.held,reason:reason)
        }) {
            TextField(tr("什么问题阻碍了进度？", "What is blocking this task?"),text:$reason,axis:.vertical).lineLimit(2...5)
            Text(tr("原因会写入任务详情和工作日志。", "The reason appears in task details and the journal.")).foregroundStyle(.secondary)
        }
    }
}
struct BoardView: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    let p: Project
    let plan: Plan
    @State private var width: CGFloat = 680
    @State private var target: Lane?
    @State private var moving: UUID?
    @State private var offset: CGSize = .zero
    @GestureState private var dragging = false
    private var canvas: CGFloat { max(600,width) }
    func column(_ x: CGFloat) -> Lane? {
        guard x >= 0 && x < canvas else { return nil }
        return Lane.allCases[min(Int(x * 4 / canvas),3)]
    }
    var body: some View {
        let tasks = plan.leaves.filter { $0.matches(store.query) || p.stage($0.stageID).localizedCaseInsensitiveContains(store.query.clean) }
        VStack(alignment:.leading,spacing:12) {
            ScrollView(.horizontal,showsIndicators:width < 600) {
                HStack(alignment:.top,spacing:10) {
                    ForEach(Lane.allCases) { lane in
                        let list = tasks.filter { plan.lane($0) == lane }
                        laneView(lane,list)
                            .zIndex(list.contains(where: { $0.id == moving }) ? 1 : 0)
                    }
                }.frame(width:canvas,alignment:.leading).coordinateSpace(name:"kanban")
            }
            Text(tr("拖动卡片或右键切换状态。点击卡片查看详情。", "Drag or right-click to change status. Click for details.")).font(.caption).foregroundStyle(.secondary)
        }
        .background(GeometryReader { geo in
            Color.clear.onAppear { width = geo.size.width }.onChange(of:geo.size.width) { width = $0 }
        })
        .onChange(of:dragging) { active in if !active { clearDrag() } }
    }
    func clearDrag() { moving = nil; offset = .zero; target = nil }
    func laneView(_ lane: Lane,_ list:[Work]) -> some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:6) {
                Image(systemName:lane.icon).foregroundStyle(lane.color)
                Text(localizedLabel(lane.rawValue)).font(.headline)
                Spacer()
                Text("\(list.count)").font(.caption.bold()).foregroundStyle(.secondary)
            }.padding(.horizontal,4).padding(.vertical,5)
            ForEach(list) { task in
                BoardCard(p:p,plan:plan,task:task,lane:lane)
                    .onTapGesture { store.selected = task.id }
                    .contextMenu {
                        ForEach(Lane.allCases.filter { $0 != lane }) { destination in
                            Button { store.transfer(task,in:p,to:destination) } label: {
                                Label(tr("移至", "Move to ") + localizedLabel(destination.rawValue),systemImage:destination.icon)
                            }
                        }
                        Divider()
                        Button(tr("记录进展…", "Log progress…")) { store.sheet = .update(p,task) }
                        Button(tr("编辑任务…", "Edit task…")) { store.sheet = .task(p,task) }
                    }
                    .gesture(DragGesture(minimumDistance:5,coordinateSpace:.named("kanban"))
                        .updating($dragging) { _,v,_ in v = true }
                        .onChanged { value in
                            moving = task.id
                            offset = value.translation
                            target = column(value.location.x)
                        }
                        .onEnded { value in
                            clearDrag()
                            guard value.location.y >= 0,let to = column(value.location.x),to != lane else { return }
                            store.transfer(task,in:p,to:to)
                        })
                    .offset(moving == task.id ? offset : .zero)
                    .zIndex(moving == task.id ? 2 : 0)
            }
            if list.isEmpty {
                Text(target == lane ? tr("松开移入", "Drop here") : tr("暂无任务", "No tasks")).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity).padding(.top,28)
            }
            if lane == .pending {
                Button { store.newTask(p) } label: { Label(tr("添加任务", "Add task"),systemImage:"plus") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(5)
            }
            Spacer(minLength:4)
        }.padding(8).frame(width:(canvas-30)/4).frame(minHeight:285,maxHeight:.infinity,alignment:.top)
            .background(target == lane ? lane.color.opacity(0.13) : Color.secondary.opacity(0.075),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(target == lane ? lane.color : .clear,lineWidth:1.5))
            .animation(reduceMotion ? nil : .easeOut(duration:0.14),value:target)
    }
}
struct BoardCard: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    let task: Work
    let lane: Lane
    @State private var hovered = false
    var detail: String {
        let waiting = plan.waiting(task)
        if lane == .held && !waiting.isEmpty { return tr("等待 ", "Waiting for ") + waiting.map(\.title).joined(separator:tr("、", ", ")) }
        if task.blocked { return task.history.last?.block ?? "" }
        return task.next
    }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:4) {
                if task.milestone { Image(systemName:"diamond.fill").foregroundStyle(.purple) }
                Text(p.stage(task.stageID)).lineLimit(1).foregroundStyle(.secondary)
                Spacer(minLength:0)
                if task.priority == .high { Image(systemName:"flag.fill").foregroundStyle(.red) }
            }.font(.caption)
            Text(task.title).font(.system(size:13,weight:.semibold)).lineLimit(3).fixedSize(horizontal:false,vertical:true)
            if !detail.isEmpty {
                Text(detail).font(.callout).lineLimit(2).foregroundStyle(lane == .held ? Color.orange : .secondary)
            }
            if task.percent > 0 && !task.done { Meter(percent:task.percent,color:lane.color) }
            HStack(spacing:3) {
                if let date = task.due {
                    Text(date.day == store.focusDay ? tr("今天", "Today") : date.shortDay)
                        .lineLimit(1).foregroundStyle(task.overdue ? Color.red : Color.secondary)
                }
                Spacer(minLength:0)
                Text("\(task.percent)%").foregroundStyle(lane.color).monospacedDigit()
            }.font(.caption)
        }.padding(11).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).stroke(store.selected == task.id ? p.tint.color : Color.secondary.opacity(hovered ? 0.42 : 0.13)))
            .shadow(color:.black.opacity(0.055),radius:2,y:1).contentShape(Rectangle())
            .onHover { hovered = $0 }
            .accessibilityElement(children:.combine)
    }
}
