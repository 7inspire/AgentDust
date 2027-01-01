import SwiftUI
import DiskCore

struct Inspector: View {
    @Environment(\.words) private var tr
    let entry: Entry
    @Environment(\.dismiss) var dismiss
    @State private var stack: [Entry] = []
    @State private var result: Snapshot?
    var current: Entry { stack.last ?? entry }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Button { stack.removeLast() } label: { Image(systemName:"chevron.left") }.disabled(stack.isEmpty)
                Text(current.name).font(.title3.bold()).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(tr("在访达中显示","Show in Finder")) { reveal(current.path) }
                Button(tr("完成","Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text(current.shortPath).font(.callout).foregroundStyle(muted).textSelection(.enabled)
            if let result, result.roots.first?.path == current.path {
                HStack {
                    Text(tr("当前目录  ·  ","This folder  ·  ") + bytes(result.total)).foregroundStyle(accent(entry.source))
                    Spacer()
                    Text(result.complete ? tr("\(result.entries.count) 项","\(result.entries.count) items") : tr("有 \(result.skipped) 处未能统计","\(result.skipped) skipped")).foregroundStyle(muted)
                }
                if result.entries.isEmpty {
                    ContentUnavailableView(tr("没有可统计的文件","No files found"),systemImage:"folder")
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(result.entries.sorted { $0.bytes > $1.bytes }) { child in
                                Button {
                                    if child.directory { stack.append(child) } else { reveal(child.path) }
                                } label: {
                                    HStack(spacing:10) {
                                        Image(systemName:child.directory ? "folder.fill" : "doc").foregroundStyle(accent(entry.source)).frame(width:20)
                                        Text(child.name).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        Text(bytes(child.bytes)).monospacedDigit()
                                        Image(systemName:child.directory ? "chevron.right" : "arrow.up.forward.square")
                                            .foregroundStyle(muted).frame(width:16)
                                    }.frame(height:40).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Divider()
                            }
                        }
                    }.id(current.id)
                }
            } else { ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity) }
        }.padding(24).frame(width:560,height:480).background(panel)
        .task(id:current.path) {
            let root = Root(current.path, current.source)
            let job = Task.detached(priority:.utility) { try Scanner.scan([root], detail:true) }
            await withTaskCancellationHandler {
                let fresh = try? await job.value
                if !Task.isCancelled { result = fresh }
            } onCancel: { job.cancel() }
        }
    }
}
