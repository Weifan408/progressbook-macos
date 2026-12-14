import SwiftUI

struct FileField: View {
    @Binding var files: [String]?
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = true
                    panel.allowsMultipleSelection = true
                    guard panel.runModal() == .OK else { return }
                    var list = files ?? []
                    for url in panel.urls where !list.contains(url.path) { list.append(url.path) }
                    files = list
                } label: { Label(tr("关联附件", "Link attachment"),systemImage:"paperclip") }
                Text(tr("仅保存本机路径，可选文件或文件夹", "Only local file or folder paths are saved")).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(files ?? [],id:\.self) { path in
                HStack {
                    Text(URL(fileURLWithPath:path).lastPathComponent).lineLimit(1).help(path)
                    Spacer()
                    Button { files?.removeAll { $0 == path } } label: {
                        Image(systemName:"xmark.circle")
                    }.buttonStyle(.plain).help(tr("解除关联，保留原文件", "Unlink and keep original"))
                }
            }
        }
    }
}
struct FileLinks: View {
    @EnvironmentObject var store: Store
    let files: [String]
    var body: some View {
        ForEach(files,id:\.self) { path in
            let url = URL(fileURLWithPath:path)
            HStack {
                Button {
                    guard FileManager.default.fileExists(atPath:path) else { store.saveError = tr("未找到附件，请检查路径。\n", "Attachment missing. Check the path.\n")+path; return }
                    if NSWorkspace.shared.isFilePackage(atPath:path) || (!url.hasDirectoryPath && FileManager.default.isExecutableFile(atPath:path)) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else if !NSWorkspace.shared.open(url) { store.saveError = tr("无法打开附件。\n", "Cannot open attachment.\n")+path }
                } label: { Label(url.lastPathComponent,systemImage:"paperclip").lineLimit(1) }
                    .buttonStyle(.link).help(path)
                Button {
                    if FileManager.default.fileExists(atPath:path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    else { store.saveError = tr("未找到附件。\n", "Attachment missing.\n")+path }
                } label: { Image(systemName:"folder") }.buttonStyle(.borderless).help(tr("在访达中显示", "Show in Finder"))
            }
        }
    }
}
