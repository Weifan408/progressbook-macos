import SwiftUI
import Charts

private enum TrendKind: String, CaseIterable {
    case progress = "进度", time = "工时", done = "完成量", distribution = "时段"
    var color: Color {
        switch self {
        case .progress: return .blue
        case .time: return .indigo
        case .done: return .green
        case .distribution: return .teal
        }
    }
}

private struct TrendDatum: Identifiable {
    let id: Int
    let label: String
    let axis: String
    let value: Double
    let exact: String
}

private struct TrendValues {
    let data: [TrendDatum]
    let summary: String
    let note: String
    let empty: Bool
    let scale: Double
    let unit: String

    init(_ series:TrendSeries,kind:TrendKind) {
        let values: [Int]
        let divisor: Double
        let parts = [tr("0–6 时", "00–06"),tr("6–12 时", "06–12"),tr("12–18 时", "12–18"),tr("18–24 时", "18–24")]
        let total = series.seconds.reduce(0,+)
        switch kind {
        case .progress:
            values = series.progress
            unit = "%"; divisor = 1
            summary = tr("当前进度 \(values.last ?? 0)%", "Current progress \(values.last ?? 0)%")
            note = tr("按当前底层任务及权重回算每天结束时的进度。", "Day-end progress based on current leaf tasks and weights.")
            empty = !series.hasTasks
        case .done:
            values = series.completions
            unit = tr("项", " tasks"); divisor = 1
            summary = tr("共完成 \(values.reduce(0,+)) 项次", "Completions: \(values.reduce(0,+))")
            note = tr("按完成当天计数，同一任务当天多次完成只计一次。", "Each task counts once per completion day.")
            empty = !series.hasTasks
        case .time, .distribution:
            values = kind == .time ? series.seconds : series.dayParts
            let maximum = values.max() ?? 0
            divisor = maximum >= 3600 ? 3600 : maximum >= 60 ? 60 : 1
            unit = maximum >= 3600 ? tr("小时", "Hours") : maximum >= 60 ? tr("分钟", "min") : tr("秒", " sec")
            summary = tr("累计 ", "Total ") + durationText(total)
            note = kind == .time ? tr("按本地日期拆分，含补录，仅统计已保存工时。", "Saved time by local date, including manual entries.") : tr("按本地时间每 6 小时汇总，含补录，仅统计已保存工时。", "Saved time by six-hour local intervals, including manual entries.")
            empty = total == 0
        }
        var points = [TrendDatum]()
        for (i,value) in values.enumerated() {
            let date = series.days[min(i,series.days.count-1)]
            let title = kind == .distribution ? parts[i] : date.shortDay
            let short = kind == .distribution ? parts[i] : tr("\(date.dayNumber)日", "\(date.dayNumber)")
            let exact = kind == .done || kind == .progress ? "\(value)" + unit : durationText(value)
            points.append(TrendDatum(id:i,label:title,axis:short,value:Double(value)/divisor,exact:exact))
        }
        data = points
        scale = kind == .progress ? 100 : max(1,ceil((points.map(\.value).max() ?? 0)*1.08))
    }
}

struct TrendPanel: View {
    @EnvironmentObject var store: Store
    let day: Date
    @State private var project: UUID?
    @State private var count = 7
    @State private var kind = TrendKind.progress
    @State private var details = false
    var body: some View {
        let active = store.book.active
        let series = store.trend(project:project,day:day,count:count)
        let chart = TrendValues(series,kind:kind)
        DeskPanel {
            HStack {
                Text(tr("工作趋势", "Trends")).font(.title3.bold())
                Spacer()
                Picker(tr("趋势项目", "Project"),selection:$project) {
                    Text(tr("全部在用项目", "All active projects")).tag(nil as UUID?)
                    ForEach(active) { p in Text(p.title).tag(Optional(p.id)) }
                }.labelsHidden().frame(maxWidth:148)
                Picker(tr("时间范围", "Range"),selection:$count) {
                    Text(tr("近 7 天", "Last 7 days")).tag(7)
                    Text(tr("近 14 天", "Last 14 days")).tag(14)
                }.labelsHidden().frame(width:95)
            }
            Picker(tr("趋势指标", "Metric"),selection:$kind) {
                ForEach(TrendKind.allCases,id:\.self) { item in Text(localizedLabel(item.rawValue)).tag(item) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Text(chart.summary).font(.headline.monospacedDigit())
                Spacer()
                Text(day.offset(1-count).shortDay + " – " + day.shortDay + (kind == .progress ? "" : " · " + chart.unit))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if chart.empty {
                VStack(spacing:10) {
                    Image(systemName:"chart.bar").font(.title)
                    Text(kind == .time || kind == .distribution ? tr("这段时间还没有已保存的工时", "No saved time in this period") : tr("没有可以统计的任务", "No tasks to analyze"))
                    if kind == .time || kind == .distribution {
                        Button(tr("去专注或补录", "Focus or add time")) { store.page = .focus }.buttonStyle(.link)
                    }
                }.foregroundStyle(.secondary).frame(maxWidth:.infinity,minHeight:128)
            } else {
                TrendChart(chart:chart,kind:kind)
                DisclosureGroup(tr("查看数值", "View values"),isExpanded:$details) {
                    ForEach(chart.data) { point in
                        HStack {
                            Text(point.label)
                            Spacer()
                            Text(point.exact).monospacedDigit()
                        }.font(.callout)
                    }
                }
            }
            Text(chart.note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.onChange(of:active.map(\.id)) { ids in
            if let project, !ids.contains(project) { self.project = nil }
        }
    }
}

private struct TrendChart: View {
    let chart: TrendValues
    let kind: TrendKind
    var axisStep: Double {
        if kind == .progress { return 25 }
        let step = chart.scale / 4
        if kind == .done { return max(1,ceil(step)) }
        if step < 1 { return step }
        let base = pow(10.0,floor(log10(step)))
        return ceil(step/base)*base
    }
    var body: some View {
        Chart(chart.data) { point in
            if kind == .progress {
                AreaMark(x:.value(tr("日期", "Date"),point.axis),y:.value(chart.unit,point.value))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(LinearGradient(colors:[kind.color.opacity(0.19),kind.color.opacity(0.01)],startPoint:.top,endPoint:.bottom))
                    .accessibilityHidden(true)
                LineMark(x:.value(tr("日期", "Date"),point.axis),y:.value(chart.unit,point.value))
                    .interpolationMethod(.stepEnd).lineStyle(StrokeStyle(lineWidth:2.5))
                    .accessibilityHidden(true)
                PointMark(x:.value(tr("日期", "Date"),point.axis),y:.value(chart.unit,point.value))
                    .symbolSize(32).accessibilityLabel(point.label).accessibilityValue(point.exact)
            } else {
                BarMark(x:.value(tr("时间", "Time"),point.axis),y:.value(chart.unit,point.value),width:.ratio(0.55))
                    .cornerRadius(3).accessibilityLabel(point.label).accessibilityValue(point.exact)
            }
        }
        .foregroundStyle(kind.color)
        .chartYScale(domain:0...chart.scale)
        .chartYAxis {
            AxisMarks(position:.leading,values:.stride(by:axisStep)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(number.formatted(.number.precision(.fractionLength(0...2))) + (kind == .progress ? "%" : ""))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values:chart.data.map(\.axis)) { value in
                if chart.data.count <= 7 || value.index % 2 == 0 {
                    AxisValueLabel()
                }
            }
        }
        .frame(height:135)
    }
}
