import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var template: UUID?
    @State private var demo = false
    @FocusState private var entering: Bool
    var model: Project? { Project.presets.first { $0.id == template } }
    var hasDemo: Bool { store.book.projects.contains(where:\.demo) }

    func begin() {
        var next = store.book
        if demo && !hasDemo { next.projects.append(contentsOf:Book.example.projects) }
        var target: UUID?
        if !name.clean.isEmpty {
            let project = model?.blueprint(named:name.clean) ?? Project(title:name.clean)
            next.projects.insert(project,at:0)
            target = project.id
        }
        guard next.projects.count > store.book.projects.count, store.commit(next) else { return }
        if let target { store.page = .project(target) }
        else { store.page = .dashboard }
    }

    var body: some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:14) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:64,height:64)
                VStack(alignment:.leading,spacing:5) {
                    Text(tr("欢迎使用进度簿", "Welcome to ProgressBook")).font(.largeTitle.bold())
                    Text(tr("从一个项目开始，安排今天的任务，随时记下进展。", "Start a project, plan today and log progress as you go.")).foregroundStyle(.secondary)
                }
            }
            TextField(tr("给项目起个名字", "Project name"),text:$name).textFieldStyle(.roundedBorder).controlSize(.large).focused($entering)
            HStack(spacing:9) {
                option(nil)
                ForEach(Project.presets) { option($0) }
            }
            VStack(alignment:.leading,spacing:7) {
                if let model {
                    Text(tr("\(model.stages.count) 个阶段 · \(model.tasks.count) 项可编辑任务", "Stages: \(model.stages.count) · Editable tasks: \(model.tasks.count)")).font(.headline)
                    Text(model.stages.map(\.title).joined(separator:"  ›  ")).lineSpacing(3)
                } else {
                    Text(tr("从空白项目开始", "Start from scratch")).font(.headline)
                    Text(tr("按 ⌘N 添加任务，右键任务可加入今日计划。点击任务后，可在详情中填写进度或开始专注。", "Press ⌘N to add tasks. Right-click to plan today. Click a task to log progress or start a timer.")).lineSpacing(3)
                }
            }.frame(maxWidth:.infinity,minHeight:72,alignment:.leading).padding(14)
                .background(.quaternary.opacity(0.45),in:RoundedRectangle(cornerRadius:12))
            if !hasDemo {
                Toggle(tr("加入示例项目「星港物语」", "Add Star Harbor sample"),isOn:$demo)
                Text(tr("也可以只勾选示例体验。之后可右键示例项目，将其移入回收站。", "Try just the sample. Right-click it later to move it to Trash.")).font(.callout).foregroundStyle(.secondary)
            }
            if let error = store.saveError { Text(error).foregroundStyle(.red) }
            Divider()
            HStack {
                Text(tr("资料保存在本机 · 帮助菜单可重新打开引导", "Saved locally · Reopen from Help")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("稍后再说", "Later")) { store.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(name.clean.isEmpty && demo ? tr("体验示例", "Try sample") : tr("创建项目", "Create project"),action:begin)
                    .disabled(name.clean.isEmpty && !demo).keyboardShortcut(.defaultAction)
            }
        }.padding(25).frame(width:560).onAppear { entering = true }
    }

    func option(_ project:Project?) -> some View {
        let selected = template == project?.id
        return Button { template = project?.id } label: {
            VStack(spacing:8) {
                Image(systemName:project?.symbol.rawValue ?? "plus.square").font(.title2)
                    .foregroundStyle(project?.tint.color ?? .accentColor)
                Text(project?.title ?? tr("空白项目", "Blank project")).font(.headline)
            }.frame(maxWidth:.infinity).padding(.vertical,13)
                .background(selected ? Color.accentColor.opacity(0.10) : .clear,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(selected ? Color.accentColor : .secondary.opacity(0.25),lineWidth:selected ? 2 : 1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(selected ? tr("已选", "Selected") : "")
    }
}
