import Foundation

func exerciseDashboard() throws {
    let day = Calendar.current.date(from:DateComponents(year:2026,month:12,day:12))!
    func at(_ hours:Double) -> Date { day.addingTimeInterval(hours*3600) }
    var p = Project(title:"推进",due:day.offset(1))
    func task(_ title:String) -> Work { Work(title:title,stageID:p.stages[0].id) }
    var a = task("关键任务")
    a.priority = .high; a.due = day; a.estimateMinutes = 300
    a.record(10,"",time:day.offset(-4))
    a.record(40,"",time:day.offset(-2))
    a.record(30,"回退",time:day)
    a.timeEntries = [TimeEntry(start:at(-0.5),end:at(0.5),source:.timer,note:""),
                     TimeEntry(start:at(11.5),end:at(12.5),source:.manual,note:"")]
    var b = task("前置未完成")
    b.dependencies = [a.id]; b.priority = .high; b.due = day.offset(-3)
    var child = task("继承前置")
    child.parentID = b.id; child.due = day
    var c = task("未来")
    c.start = day.offset(1); c.due = day.offset(1); c.estimateMinutes = 240
    var d = task("受阻")
    d.record(0,"",block:"等待资源",time:day)
    var e = task("今日")
    e.days = [day,day.offset(1)]; e.estimateMinutes = 90
    var done = task("已完成")
    done.record(100,"",time:at(1))
    done.record(70,"",time:at(2))
    done.record(100,"",time:at(3))
    p.tasks = [a,b,child,c,d,e,done]
    var archived = Project(title:"已归档",archived:true)
    archived.tasks = [Work(title:"隐藏",stageID:archived.stages[0].id,due:day.offset(-3))]
    let book = Book(projects:[p,archived])
    try book.validate()
    let model = Dashboard(book,day:day,hours:4)
    precondition(model.ready.map(\.id) == [a.id,e.id])
    precondition(model.ready[0].unlocks == 1)
    precondition(model.completed.map(\.id) == [done.id])
    precondition(model.focused == 1800 && model.todayHours == 5400 && model.weekHours == 7200)
    precondition(model.daily.tasks.count == 3 && model.daily.missing == 1)
    precondition(model.daily.needed == 270*60 && model.daily.excess == 7200)
    precondition(model.weekly.tasks.count == 4 && model.weekly.excess == 7200)
    precondition(model.projects.first?.capacityRisk == true && model.projects.first?.forecast != nil)
    let chart = TrendSeries([p],day:day,count:7)
    precondition(chart.dayParts == [1800,1800,1800,1800])
    precondition(chart.seconds.suffix(2) == [1800,5400])
    precondition(chart.completions.last == 1 && chart.progress.last == p.tasks.progress)
    precondition(chart.progress[4] == 40/6)
    var short = task("短任务")
    short.estimateMinutes = 10
    var long = task("长任务")
    long.estimateMinutes = 60
    p.tasks = [long,short]
    let simple = Dashboard(Book(projects:[p]),day:day,hours:6)
    precondition(simple.ready.first?.id == short.id && simple.projects.first?.forecast == nil)
    short.estimateMinutes = 5
    short.timeEntries = [TimeEntry(start:at(2),end:at(3),source:.timer,note:"")]
    short.due = day.offset(-2)
    p.tasks = [long,short]
    let over = Dashboard(Book(projects:[p]),day:day,hours:6)
    precondition(over.daily.exhausted == 1 && over.overruns.first?.id == short.id && over.ready.first?.id == short.id)
    precondition(Dashboard(Book(),day:day,hours:6).ready.isEmpty)
    var root = task("父任务")
    var leaf = task("子任务")
    leaf.parentID = root.id
    var follower = task("等待父任务")
    follower.dependencies = [root.id]
    root.estimateMinutes = 1000
    p.tasks = [root,leaf,long,follower]
    try p.validatePlan()
    let inherited = Dashboard(Book(projects:[p]),day:day,hours:6)
    precondition(inherited.ready.first?.id == leaf.id && inherited.ready.first?.unlocks == 1)
    precondition(inherited.ready.count == 2 && inherited.tasks.count == 3)
    precondition(inherited.projects.first?.remaining == 3600)
    let sunday = Dashboard(book,day:day.offset(1),hours:4)
    precondition(sunday.weekly.available == sunday.daily.available)
    let crossing = TrendSeries([p],day:day.monthStart,count:14)
    precondition(crossing.days.count == 14 && crossing.seconds.reduce(0,+) == 0)
    let encoded = try book.data()
    _ = Dashboard(book,day:day,hours:12)
    let after = try book.data()
    precondition(encoded == after)
    print("通过：工作台推荐、继承前置、跨日工时与时段分布、计划去重、超额预警、重开与回退、预测门槛。")
}
