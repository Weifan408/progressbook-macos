import SwiftUI
import UniformTypeIdentifiers
import Charts

struct ReportPage: View {
    @EnvironmentObject var store: Store
    @State private var kind = ReportType.week
    @State private var date: Date?
    @State private var project: UUID?
    var body: some View {
        let today = store.focusDay
        let selected = date ?? today
        let period = kind.range(selected)
        let scope = kind == .project ? project ?? store.book.projects.first?.id : project
        PageBody {
            HStack {
                Text(tr("报告中心", "Reports")).font(.largeTitle.bold())
                Spacer()
                if kind == .project {
                    Picker(tr("复盘项目", "Project"),selection:Binding(get:{scope},set:{project = $0})) {
                        ForEach(store.book.projects) { p in
                            Text(p.title+(p.archived ? tr("（归档）", " (archived)") : "")).tag(Optional(p.id))
                        }
                    }.labelsHidden().frame(maxWidth:220)
                } else { ProjectFilter(choice:$project) }
            }
            Picker(tr("报告类型", "Report type"),selection:$kind) {
                ForEach(ReportType.allCases,id:\.self) { item in Text(localizedLabel(item.rawValue)).tag(item) }
            }.pickerStyle(.segmented).labelsHidden().onChange(of:kind) { _ in date = nil }
            if store.book.projects.isEmpty {
                Empty(icon:"doc.richtext",title:tr("还没有项目", "No projects yet"),text:tr("添加项目并记录进展后，即可在这里生成报告。", "Add a project and log progress to generate a report."))
            } else {
                if kind != .project {
                    HStack {
                        Button { date = kind.range(selected,offset:-1).lowerBound } label: { Image(systemName:"chevron.left") }.help(tr("上一期", "Previous period"))
                        DatePicker(tr("选择日期", "Select date"),selection:Binding(get:{selected},set:{ date = $0.day }),in:...today,displayedComponents:.date)
                            .labelsHidden().environment(\.locale,AppLanguage.locale)
                        Button { date = period.upperBound } label: { Image(systemName:"chevron.right") }.disabled(period.contains(today)).help(tr("下一期", "Next period"))
                        Button(tr("本期", "Current")) { date = nil }.disabled(date == nil)
                        Spacer()
                        Text(tr("仅统计已保存工时", "Saved time only")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                ReportBody(report:Report(store.book,kind:kind,date:selected,project:scope,today:today))
            }
        }
        .onAppear {
            if let id = store.reportProject {
                project = id; kind = .project; store.reportProject = nil
            }
        }
        .onChange(of:store.book.projects.map(\.id)) { ids in
            if let project, !ids.contains(project) { self.project = nil }
        }
    }
}

private struct ReportBody: View {
    @EnvironmentObject var store: Store
    let report: Report
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(report.title).font(.title2.bold()).lineLimit(2)
                    Text(report.period).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(tr("编辑报告", "Edit report")) { store.sheet = .report(report) }.buttonStyle(.borderedProminent)
                ReportActions(report:report,text:report.markdown,editing:false)
            }
            Divider()
            HStack {
                metric(tr("累计工时", "Total time"),durationText(report.stats.total))
                metric(tr("完成任务", "Complete task"),tr("\(report.finished) 项", "\(report.finished)"))
                metric(tr("活跃天数", "Active days"),tr("\(report.activeDays) 天", "\(report.activeDays) days"))
            }
        }.padding(18).background(Color.accentColor.opacity(0.07),in:RoundedRectangle(cornerRadius:14))
        if !report.months.isEmpty {
            Text(tr("每月投入 · 小时", "Monthly time · Hours")).font(.headline)
            Chart(report.months.indices,id:\.self) { i in
                BarMark(x:.value(tr("月份", "Month"),tr("\(i+1)月", "M\(i+1)")),y:.value(tr("小时", "Hours"),Double(report.months[i])/3600))
                    .foregroundStyle(Color.teal).cornerRadius(3).accessibilityValue(durationText(report.months[i]))
            }.frame(height:155)
        }
        ForEach(report.sections.indices,id:\.self) { index in
            let section = report.sections[index]
            VStack(alignment:.leading,spacing:10) {
                Text(section.0).font(.title3.bold())
                ForEach(section.1.indices,id:\.self) { i in
                    HStack(alignment:.firstTextBaseline,spacing:9) {
                        Circle().fill(Color.accentColor.opacity(0.65)).frame(width:5,height:5)
                        Text(section.1[i]).lineSpacing(3).textSelection(.enabled)
                            .foregroundStyle(section.1[i] == tr("暂无记录", "No entries") ? Color.secondary : .primary)
                    }
                }
                Divider().padding(.top,6)
            }
        }
    }
    func metric(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.title3.bold().monospacedDigit())
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct ReportActions: View {
    @EnvironmentObject var store: Store
    let report: Report
    let text: String
    let editing: Bool
    @State private var copied = false
    var body: some View {
        Button(copied ? tr("已复制", "Copied") : tr("复制", "Copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text,forType:.string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline:.now()+1.4) { copied = false }
        }
        Menu(tr("导出", "Export")) {
            Button(tr("PDF 文档…", "PDF document…")) { save(.pdf,"pdf","") { try ReportPDF.render(text) } }
            Button(tr("Markdown 文本…", "Markdown…")) { save(UTType(filenameExtension:"md") ?? .plainText,"md","") { Data(text.utf8) } }
            if !editing {
                Divider()
                Button(tr("任务明细 CSV…", "Tasks CSV…")) { save(.commaSeparatedText,"csv",tr("-任务", "-tasks")) { Data(report.tasksCSV.utf8) } }
                Button(tr("工时明细 CSV…", "Time CSV…")) { save(.commaSeparatedText,"csv",tr("-工时", "-time")) { Data(report.timeCSV.utf8) } }
            }
        }.fixedSize()
    }
    func save(_ type:UTType,_ ext:String,_ suffix:String,data:() throws -> Data) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        let name = (report.title+"-"+report.period+suffix).components(separatedBy:CharacterSet(charactersIn:"/:\n")).joined(separator:"-")
        panel.nameFieldStringValue = String(name.prefix(60))+"."+ext
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data().write(to:url,options:.atomic)
            store.message = tr("已导出 ", "Exported ") + url.lastPathComponent
        } catch { store.saveError = error.localizedDescription }
    }
}

struct ReportEditor: View {
    @EnvironmentObject var store: Store
    let report: Report
    @State private var text: String
    init(report:Report) {
        self.report = report
        _text = State(initialValue:report.markdown)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text(tr("编辑报告", "Edit report")).font(.title2.bold())
            Text(tr("保存为独立笔记，原任务和自动统计保持不变。", "Save a separate note. Tasks and calculations stay unchanged.")).foregroundStyle(.secondary)
            TextEditor(text:$text).font(.body).padding(8).frame(height:350)
                .overlay(RoundedRectangle(cornerRadius:8).stroke(.quaternary))
            if let error = store.saveError { Text(error).foregroundStyle(.red) }
            HStack {
                ReportActions(report:report,text:text,editing:true)
                Spacer()
                Button(tr("取消", "Cancel")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(tr("保存到笔记", "Save to notes")) {
                    var book = store.book
                    book.put(NotebookEntry(title:report.title+" · "+report.period,body:text,projectID:report.projectID))
                    if store.commit(book) { store.message = tr("已保存到开发笔记", "Saved to Dev notes") }
                }.buttonStyle(.borderedProminent).disabled(text.clean.isEmpty)
            }
        }.padding(22).frame(width:640).interactiveDismissDisabled()
    }
}
