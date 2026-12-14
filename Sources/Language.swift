import Foundation

enum AppLanguage {
    static let english = Bundle.preferredLocalizations(
        from: ["en", "zh-Hans"], forPreferences: Locale.preferredLanguages
    ).first == "en"
    static let locale = Locale(identifier: english ? "en" : "zh_CN")
}

func tr(_ chinese: String, _ english: String) -> String {
    AppLanguage.english ? english : chinese
}

// Keep the original enum raw values stable in JSON and UserDefaults.
func localizedLabel(_ value: String) -> String {
    guard AppLanguage.english else { return value }
    switch value {
    case "⌃⌥空格": return "⌃⌥Space"
    case "关闭": return "Off"
    case "上次打开的页面或项目": return "Last page or project"
    case "工作台": return "Dashboard"
    case "首个项目": return "First project"
    case "项目总览": return "Projects"
    case "今天": return "Today"
    case "日历与周计划": return "Calendar & Week"
    case "跟随系统": return "System"
    case "浅色": return "Light"
    case "深色": return "Dark"
    case "自动同步": return "Auto sync"
    case "新建项目": return "New project"
    case "新建任务": return "New task"
    case "写笔记": return "New note"
    case "记录灵感": return "Capture idea"
    case "报告中心": return "Reports"
    case "安排今天": return "Plan today"
    case "专注与工时": return "Focus & time"
    case "标签与重复": return "Tags & repeats"
    case "回收站": return "Trash"
    case "高": return "High"
    case "普通": return "Normal"
    case "低": return "Low"
    case "每天": return "Daily"
    case "每周": return "Weekly"
    case "每月": return "Monthly"
    case "指定星期": return "Selected days"
    case "日报": return "Daily report"
    case "周报": return "Weekly report"
    case "月报": return "Monthly report"
    case "项目复盘": return "Project review"
    case "年度回顾": return "Year in review"
    case "日": return "Day"
    case "周": return "Week"
    case "月": return "Month"
    case "进度": return "Progress"
    case "工时": return "Time"
    case "完成量": return "Completed"
    case "时段": return "Time of day"
    case "待开始": return "To do"
    case "进行中": return "In progress"
    case "受阻": return "Blocked"
    case "已完成": return "Completed"
    default: return value
    }
}
