import Foundation
import PDFKit

func exerciseReports(_ url:URL) throws {
    let d = Calendar.current.date(from:DateComponents(year:2026,month:1,day:1))!
    var p = Project(title:"测试项目")
    var w = Work(title:"=测试,\"导出\"",stageID:p.stages[0].id,due:d.offset(-1))
    w.estimateMinutes = 90
    w.labels = ["测试","开发"]
    w.record(20,"旧年",block:"验收待确认",time:d.offset(-2))
    w.record(100,"完成\n中文测试",time:d)
    w.files = ["/tmp/测试"]
    w.history[1].files = ["/tmp/测试2"]
    w.timeEntries = [TimeEntry(start:d.addingTimeInterval(-1800),end:d.addingTimeInterval(3600),source:.manual,note:"记录")]
    p.tasks = [w]
    let book = Book(projects:[p])
    var raw = try JSONSerialization.jsonObject(with:Book.example.data()) as! [String:Any]
    raw["version"] = 6
    let bytes = try JSONSerialization.data(withJSONObject:raw)
    try bytes.write(to:url)
    let migrated = try Book.read(url)
    precondition(migrated.version == 7)
    try book.save(to:url)
    let previous = try Data(contentsOf:url.appendingPathExtension("v6"))
    precondition(previous == bytes)
    let saved = try Book.read(url)
    precondition(saved.projects[0].tasks[0].history[1].files == w.history[1].files)
    precondition(p.blueprint(named:"复制").tasks[0].files == nil)
    for kind in [ReportType.day,.month,.year] {
        let r = Report(book,kind:kind,date:d,project:nil)
        precondition(r.stats.total == 3600 && r.finished == 1 && r.activeDays == 1)
        precondition(r.tasksCSV.contains("'=测试,\"\"导出\"\"") && r.timeCSV.contains("3600"))
        if kind == .year { precondition(r.months.count == 12 && r.months[0] == 3600) }
    }
    let review = Report(book,kind:.project,date:d,project:p.id)
    precondition(review.markdown.contains("验收待确认") && review.markdown.contains(tr("测试 · 1 小时 30 分", "测试 · 1 h 30 min")))
    precondition(review.stats.total == 5400 && review.markdown.contains(tr("与预计一致", "on estimate")))
    w.record(50,"重新打开",time:d.offset(1))
    p.tasks = [w]
    let reopened = Book(projects:[p])
    precondition(Report(reopened,kind:.week,date:d,project:nil).finished == 0)
    precondition(Report(reopened,kind:.day,date:d,project:nil).finished == 1)
    let data = try ReportPDF.render(String(repeating:review.markdown+"\n",count:6)+"末页校验")
    let pdf = PDFDocument(data:data)!
    precondition(pdf.pageCount > 1 && pdf.string?.contains("末页校验") == true && pdf.string?.contains("测试项目") == true)
    print("通过：报告周期边界、跨年工时、完成重开、CSV 转义、中文多页 PDF、附件隔离与 v6 迁移。")
}
