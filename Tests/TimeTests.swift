import Foundation

func exerciseTime(_ url:URL) throws {
    var json = try JSONSerialization.jsonObject(with:Book.example.data()) as! [String:Any]
    json["version"] = 4
    let raw = try JSONSerialization.data(withJSONObject:json)
    try raw.write(to:url)
    var book = try Book.read(url)
    precondition(book.version == 7 && book.timer == nil && book.allTimes.isEmpty)
    let p = book.projects[0]
    let w = p.plan.leaves.first { !$0.done }!
    let i = p.tasks.firstIndex { $0.id == w.id }!
    book.projects[0].tasks[i].estimateMinutes = 2
    let midnight = Date().monthStart
    func at(_ s:Double) -> Date { midnight.addingTimeInterval(s) }
    try book.begin(w.id,minutes:nil,now:at(-20.8))
    precondition((try? book.begin(w.id,minutes:25,now:at(-5))) == nil)
    book.timer?.pause(at(10))
    precondition(book.timer?.elapsed(at(40)) == 31)
    book.timer?.resume(at(40))
    try book.save(to:url)
    let legacy = try Data(contentsOf:url.appendingPathExtension("v4"))
    precondition(legacy == raw)
    book = try Book.read(url)
    var invalid = book
    invalid.projects[0].archived = true
    precondition((try? invalid.validate()) == nil)
    book.timer?.recover(checkpoint:at(70),now:at(3600))
    precondition(book.timer?.since == nil && book.timer?.elapsed(at(3600)) == 61)
    try book.finish(at(3600))
    precondition((try? book.finish(at(3600))) == nil)
    try book.begin(w.id,minutes:1,now:at(100))
    book.timer?.pause(at(120))
    book.timer?.resume(at(150))
    precondition(book.timer?.display(at(155)) == "00:00:35")
    precondition(book.timer?.complete(at(190)) == true)
    try book.finish(at(9999))
    precondition(book.target(w.id)?.1.spent == 121)
    precondition(book.target(w.id)?.1.comparison.contains(tr("超出 1 秒", "Over by 1 s")) == true)
    precondition((try? book.supplement(w.id,start:at(189),end:at(200),note:"")) == nil)
    precondition((try? book.supplement(w.id,start:at(190),end:at(300),note:"",now:at(220))) == nil)
    try book.supplement(w.id,start:at(190),end:at(790),note:" 测试 ")
    try book.save(to:url)
    let result = try Book.read(url)
    let day = TimeStats(result,range:TimePeriod.day.range(midnight))
    precondition(day.total == 700 && day.manual == 600 && day.longest == 40 && day.rows.first?.entry.note == "测试")
    precondition(day.byStage[w.stageID] == 700 && day.byProject[p.id] == 700 && day.byTask[w.id] == 700)
    precondition(TimeStats(result,range:TimePeriod.month.range(midnight,offset:-1)).total == 21)
    precondition(TimeStats(result,range:TimePeriod.week.range(midnight),project:UUID()).total == 0)
    var corrupt = result
    corrupt.projects[0].tasks[i].timeEntries?.append(TimeEntry(start:at(55),end:at(68),source:.manual,note:""))
    precondition((try? corrupt.data()) == nil)
    print("通过：0.4 迁移与备份、计时互斥、暂停恢复、跨日和跨月、番茄钟封顶、补录冲突、估时比较、工时汇总。")
}
