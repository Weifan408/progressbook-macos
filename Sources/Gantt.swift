import SwiftUI

struct TimeScale {
    let first: Date
    let span: Int
    let steps: Int
    let interval: Int
    init(_ p: Project, narrow: Bool) {
        var dates = [Date().day]
        dates += p.stages.compactMap(\.due)
        dates += p.tasks.compactMap(\.start)
        dates += p.tasks.compactMap(\.due)
        if let due = p.due { dates.append(due) }
        first = dates.min()!.day.offset(-1)
        let days = Calendar.current.dateComponents([.day],from:first,to:dates.max()!.day).day! + 1
        steps = narrow ? 2 : 4
        interval = max(2, (days + steps - 1) / steps)
        span = steps * interval
    }
    func x(_ day: Date, width: CGFloat) -> CGFloat {
        let days = Calendar.current.dateComponents([.day],from:first,to:day.day).day ?? 0
        return 8 + CGFloat(days) / CGFloat(span) * max(width - 16,0)
    }
    func label(_ i: Int) -> String {
        let date = first.offset(interval * i)
        let parts = Calendar.current.dateComponents([.year,.month,.day],from:date)
        return span > 300 ? "\(parts.year! % 100)/\(parts.month!)" : "\(parts.month!)/\(parts.day!)"
    }
}
struct GanttView: View {
    @EnvironmentObject var store: Store
    let p: Project
    let plan: Plan
    @State private var width: CGFloat = 500
    var compact: Bool { width < 490 }
    var column: CGFloat { compact ? 116 : 168 }
    var scale: TimeScale { TimeScale(p,narrow:compact) }
    var body: some View {
        let axis = scale
        VStack(alignment: .leading,spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing:5) { Rectangle().frame(width:2,height:12); Text(tr("今天", "Today")) }.foregroundStyle(.red)
                Label(tr("里程碑", "Milestone"),systemImage:"diamond.fill").foregroundStyle(.purple)
                Label(tr("目标", "Goal"),systemImage:"flag.fill").foregroundStyle(.secondary)
                Spacer()
                Text(tr("点击任务看详情", "Click a task for details")).foregroundStyle(.secondary)
            }.font(.caption).padding(.horizontal,6).padding(.bottom,14)
            HStack(spacing: 0) {
                Text(tr("排期", "Schedule")).frame(width:column,alignment:.leading)
                GeometryReader { geo in
                    ForEach(0...axis.steps,id: \.self) { i in
                        let x = axis.x(axis.first.offset(axis.interval * i),width:geo.size.width)
                        Text(axis.label(i)).fixedSize().position(x:min(geo.size.width - 16,max(16,x)),y:10)
                    }
                }.frame(height:20)
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            ForEach(p.stages) { stage in
                let rows = plan.rows(in:stage.id,hidden:[],query:store.query)
                if !rows.isEmpty || store.query.clean.isEmpty {
                    Divider()
                    Button { store.sheet = .stage(p,stage) } label: {
                        HStack(spacing:0) {
                            Text(stage.title).font(.headline).lineLimit(1).frame(width:column,alignment:.leading)
                            GanttTrack(axis:axis,end:stage.due,color:.secondary,goal:true)
                        }.frame(height:34).background(.quaternary.opacity(0.35)).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(tr("编辑阶段目标日期", "Edit stage target"))
                    ForEach(rows) { w in
                        line(w,axis:axis)
                    }
                    if rows.isEmpty {
                        Button(tr("＋ 添加任务", "＋ Add task")) { store.newTask(p,stage:stage.id) }.buttonStyle(.link).padding(8)
                    }
                }
            }
            if let due = p.due {
                Divider()
                HStack(spacing:0) {
                    Text(tr("项目目标", "Project goal")).font(.headline).frame(width:column,alignment:.leading)
                    GanttTrack(axis:axis,end:due,color:p.tint.color,goal:true)
                }.frame(height:34)
            }
            Text(tr("单个日期以点标记。双击任务设置开始和截止日期，即可显示时间条。", "Dots mark single dates. Double-click a task and set both dates to show a bar.")).font(.caption)
                .foregroundStyle(.secondary).padding(.top,12)
        }.padding(.horizontal,6)
        .background(GeometryReader { geo in
            Color.clear.onAppear { width = geo.size.width }.onChange(of:geo.size.width) { width = $0 }
        })
    }
    func line(_ w: Work,axis: TimeScale) -> some View {
        let percent = plan.percent(w)
        let color: Color = percent == 100 ? .green : plan.blocked(w) ? .orange : p.tint.color
        let tooltip: String = [w.title, w.start?.shortDay, w.due?.shortDay].compactMap { $0 }.joined(separator: "  ")
        let background: Color = store.selected == w.id ? p.tint.color.opacity(0.11) : .clear
        let row = HStack(spacing:0) {
            HStack(spacing:3) {
                Text(w.title).lineLimit(1).padding(.leading,CGFloat(min(plan.depth(w),3)) * 9)
                Spacer(minLength:1)
                Text("\(percent)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.trailing,7).frame(width:column)
            GanttTrack(axis:axis,start:w.start,end:w.due,color:color,percent:percent,milestone:w.milestone)
        }.frame(height:37)
        return row.background(background,in:RoundedRectangle(cornerRadius:5))
        .contentShape(Rectangle())
        .onTapGesture(count:2) { store.sheet = .task(p,w) }
        .onTapGesture { store.selected = w.id }
        .contextMenu { Button(tr("编辑排期…", "Edit schedule…")) { store.sheet = .task(p,w) } }
        .help(tooltip)
    }
}
struct GanttTrack: View {
    let axis: TimeScale
    var start: Date?
    var end: Date?
    let color: Color
    var percent = 0
    var milestone = false
    var goal = false
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let y = geo.size.height / 2
            ZStack(alignment:.leading) {
                ForEach(0...axis.steps,id: \.self) { i in
                    Rectangle().fill(.quaternary).frame(width:1)
                        .offset(x:axis.x(axis.first.offset(axis.interval * i),width:width))
                }
                Rectangle().fill(Color.red.opacity(0.65)).frame(width:1.5)
                    .offset(x:axis.x(Date(),width:width))
                if let start, let end, start.day < end.day {
                    let x = axis.x(start,width:width)
                    let length = max(5,axis.x(end,width:width) - x)
                    Capsule().fill(color.opacity(0.22)).frame(width:length,height:12)
                        .overlay(alignment:.leading) {
                            Capsule().fill(color).frame(width:length * CGFloat(percent) / 100,height:12)
                        }.offset(x:x)
                } else if let day = end ?? start {
                    Image(systemName: goal ? "flag.fill" : milestone ? "diamond.fill" : "circle.fill")
                        .font(.system(size:goal || milestone ? 13 : 9))
                        .foregroundStyle(milestone && percent != 100 ? .purple : color)
                        .position(x:axis.x(day,width:width),y:y)
                        .help(day.shortDay)
                } else if !goal {
                    Text(tr("未排期", "Unscheduled")).font(.caption).foregroundStyle(.secondary).padding(.leading,15)
                }
            }.frame(width:width,height:geo.size.height,alignment:.leading)
        }
    }
}
