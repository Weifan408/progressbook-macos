import SwiftUI

struct ReviewView: View {
    @EnvironmentObject var store: Store
    @State private var project: UUID?
    @State private var week = Date().monday
    @State private var copied = false
    var body: some View {
        let activity = Activity(store.book,project:project)
        let report = WeeklyReport(activity,date:week)
        PageBody {
            HStack {
                Text(tr("工作回顾", "Review")).font(.largeTitle.bold())
                Spacer()
                ProjectFilter(choice:$project)
            }
            ContributionGrid(activity:activity,day:store.focusDay,week:$week)
            Divider()
            HStack {
                Text(tr("工作周报", "Weekly report")).font(.title2.bold())
                Spacer()
                Button { week = week.offset(-7) } label: { Image(systemName:"chevron.left") }.help(tr("上周", "Last week"))
                Button(tr("本周", "This week")) { week = store.focusDay.monday }
                Button { week = week.offset(7) } label: { Image(systemName:"chevron.right") }
                    .help(tr("下周", "Next week")).disabled(week >= store.focusDay.monday)
            }
            HStack {
                Text(week.shortDay + " – " + week.offset(6).shortDay).font(.headline)
                Spacer()
                Button {
                    let board = NSPasteboard.general
                    board.clearContents()
                    copied = board.setString(report.markdown,forType:.string)
                } label: {
                    Label(copied ? tr("已复制", "Copied") : tr("复制周报", "Copy report"),systemImage:copied ? "checkmark" : "doc.on.doc")
                }.disabled(report.count == 0)
            }
            .onChange(of:report.markdown) { _ in copied = false }
            if report.count == 0 {
                Empty(icon:"text.badge.checkmark",title:tr("这周还没有进度记录", "No updates this week"),text:tr("在任务中记录进展后，周报会自动生成。", "Log task progress to generate your weekly report."))
            } else {
                Text(tr("\(report.count) 条记录  ·  完成 \(report.finished.count) 项  ·  推进 \(report.advanced.count) 项  ·  其他更新 \(report.other.count) 项", "Entries: \(report.count) · Done: \(report.finished.count) · Progress: \(report.advanced.count) · Other: \(report.other.count)"))
                    .foregroundStyle(.secondary)
                ForEach(Array(report.sections.enumerated()),id:\.offset) { index,section in
                    let (name,lines) = section
                    if !lines.isEmpty {
                        VStack(alignment:.leading,spacing:10) {
                            Label(name,systemImage:["checkmark.circle","arrow.up.right.circle","pencil.circle","exclamationmark.circle","arrow.right.circle"][index])
                                .font(.headline).foregroundStyle([Color.green,.blue,.secondary,.orange,.purple][index])
                            ForEach(Array(lines.enumerated()),id:\.offset) { _,line in
                                Text(line).lineSpacing(4).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ContributionGrid: View {
    let activity: Activity
    let day: Date
    @Binding var week: Date
    @State private var hovered: Date?
    private let columns = 53
    private let side: CGFloat = 27
    private var first: Date { day.monday.offset(-364) }
    func color(_ count: Int) -> Color {
        if count == 0 { return Color.secondary.opacity(0.12) }
        return Color.green.opacity([0.28,0.48,0.72,1.0][min(count-1,3)])
    }
    func hit(_ point: CGPoint,width:CGFloat) -> Date? {
        let x = Int(floor((point.x-side) * CGFloat(columns) / max(1,width-side)))
        let y = Int(floor((point.y-22) / 15))
        guard (0..<columns).contains(x),(0..<7).contains(y) else { return nil }
        let date = first.offset(x*7+y)
        return date <= day ? date : nil
    }
    var body: some View {
        let counts = activity.logs.mapValues { $0.count }
        let dates = counts.keys.filter { $0 >= first && $0 <= day }
        let start = first
        let days = (0..<(columns * 7)).map { start.offset($0) }
        VStack(alignment:.leading,spacing:10) {
            Text(tr("近 53 周 · \(dates.count) 个活跃日 · \(dates.reduce(0) { $0 + (counts[$1] ?? 0) }) 条记录", "Last 53 weeks · Active days: \(dates.count) · Entries: \(dates.reduce(0) { $0 + (counts[$1] ?? 0) })"))
                .font(.headline)
            GeometryReader { geo in
                Canvas { context,size in
                    let stride = (size.width-side) / CGFloat(columns)
                    let width = max(2,stride-2)
                    var lastLabel: CGFloat = -50
                    for column in 0..<columns {
                        let x = side + CGFloat(column) * stride
                        let date = days[column * 7]
                        if date.dayNumber <= 7 && x-lastLabel > 29 && x < size.width - 21 {
                            let label = String(Calendar.current.component(.month,from:date)) + tr("月", "Month")
                            context.draw(Text(label).font(.caption2).foregroundColor(.secondary),at:CGPoint(x:x,y:9),anchor:.leading)
                            lastLabel = x
                        }
                        for row in 0..<7 {
                            let d = days[column * 7 + row]
                            let y = 22 + CGFloat(row)*15
                            if column == 0 && row % 2 == 0 {
                                context.draw(Text(d.weekdayText).font(.caption2).foregroundColor(.secondary),at:CGPoint(x:8,y:y+6))
                            }
                            guard d <= day else { continue }
                            let box = CGRect(x:x,y:y,width:width,height:13)
                            let path = Path(roundedRect:box,cornerRadius:min(2,width/2))
                            context.fill(path,with:.color(color(counts[d] ?? 0)))
                            if d == hovered { context.stroke(path,with:.color(.primary),lineWidth:1) }
                        }
                        if date == week {
                            let box = CGRect(x:x-1,y:20,width:width+2,height:107)
                            context.stroke(Path(roundedRect:box,cornerRadius:3),with:.color(.accentColor),lineWidth:1.5)
                        }
                    }
                }.contentShape(Rectangle())
                    .onContinuousHover { state in
                        switch state {
                        case .active(let point): hovered = hit(point,width:geo.size.width)
                        case .ended: hovered = nil
                        }
                    }
                    .onTapGesture { point in
                        if let date = hit(point,width:geo.size.width) { week = date.monday }
                    }
            }.frame(height:130)
            HStack(spacing:4) {
                if let hovered { Text(tr("\(hovered.shortDay) · \(counts[hovered] ?? 0) 条记录", "\(hovered.shortDay) · Entries: \(counts[hovered] ?? 0)")) }
                else { Text(tr("点击日期查看当周周报", "Click a date for its weekly report")) }
                Spacer()
                Text(tr("少", "Less"))
                ForEach(0..<5) { n in RoundedRectangle(cornerRadius:2).fill(color(n)).frame(width:10,height:10) }
                Text(tr("多", "More"))
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}
