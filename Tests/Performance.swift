import Foundation
import Darwin

@main struct Performance {
    static func measure<T>(_ label:String, _ body:() throws -> T) rethrows -> T {
        let start = Date()
        let result = try body()
        print(label, String(format:"%.1f ms",Date().timeIntervalSince(start)*1000))
        return result
    }

    static func main() throws {
        let today = Date().day
        let stages = (1...32).map { Stage(title:"阶段 \($0)") }
        var project = Project(title:"容量测试",stages:stages)
        for i in 0..<3200 {
            var task = Work(title:"测试任务 \(i)",stageID:stages[i%32].id,due:today.offset(i%28))
            for j in 0..<5 {
                task.record(10*j,"第 \(j) 次记录",time:today.offset(j-5))
            }
            project.tasks.append(task)
        }
        let book = Book(projects:[project])
        let bytes = try measure("编码与检查") { try book.data() }
        let loaded = try measure("读取与检查") { try Book.decode(bytes) }
        let plan = measure("任务索引") { loaded.projects[0].plan }
        let rows = measure("32 阶段筛选") { stages.flatMap { plan.rows(in:$0.id,hidden:[],query:"测试") } }
        let board = measure("工作台") { Dashboard(loaded,day:today,hours:6) }
        let series = measure("14 日趋势") { TrendSeries(loaded.projects,day:today,count:14) }
        let hits = measure("全局搜索") { loaded.find("记录") }
        precondition(rows.count == 3200 && board.recent.count == 5 && series.progress.last == 40 && hits.filter { $0.kind == tr("进展", "Progress") }.count == 16000)
        var usage = rusage()
        getrusage(RUSAGE_SELF,&usage)
        print("进程峰值内存",usage.ru_maxrss / 1024 / 1024,"MiB")
        print("验证通过 · 3,200 项任务，16,000 条进展")
    }
}
