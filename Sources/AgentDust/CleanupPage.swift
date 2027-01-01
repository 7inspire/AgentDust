import SwiftUI
import DiskCore

enum CleanupJournal {
    private static let file = URL.applicationSupportDirectory.appending(path:"AgentDisk/trash.json")
    static func load() -> [Receipt] {
        guard let data = try? Data(contentsOf:file) else { return [] }
        return (try? JSONDecoder().decode([Receipt].self,from:data)) ?? []
    }
    static func save(_ receipts:[Receipt]) throws {
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(receipts).write(to:file,options:.atomic)
    }
}

private enum SectionChoice: String, CaseIterable {
    case available = "当前可选", deferred = "退出后复查", locked = "已保护", journal = "清理记录"
}

private struct ReviewKey: Equatable {
    let date: Date?
    let scanning: Bool
    let roots: [Root]
}

struct CleanupPage: View {
    @Environment(\.words) private var tr
    @ObservedObject var store: Store
    @State private var review: Review?
    @State private var selection = Set<String>()
    @State private var tab = SectionChoice.available
    @State private var pending: [Candidate] = []
    @State private var message = ""
    @State private var failures: [String] = []
    @State private var details = false
    @State private var restoring: Receipt?
    @State private var status = ""
    @State private var waiting = true
    @State private var showAudit = false
    @State private var showCaches = false

    private var available:[Candidate] { review?.items.filter { $0.reason == nil } ?? [] }
    private var deferred:[Candidate] { review?.items.filter(\.waitingForExit) ?? [] }
    private var locked:[Candidate] { review?.items.filter { $0.reason != nil && !$0.waitingForExit } ?? [] }
    private var bulk:[Candidate] { available.filter(\.canBulkSelect) }
    private var selected:[Candidate] { available.filter { selection.contains($0.id) } }
    private var key: ReviewKey { ReviewKey(date:store.latest?.date,scanning:store.scanning,roots:store.roots) }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            summary
            choices
            if !message.isEmpty { notice }
            if tab == .journal {
                records
            } else if waiting {
                VStack(spacing:12) {
                    ProgressView()
                    Text(tr("正在检查项目缓存、核对安装包和重复录屏…","Checking caches, archives and duplicate recordings…")).foregroundStyle(muted)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).card()
            } else {
                candidates
            }
            footer
        }
        .task(id:key) {
            review = nil
            waiting = true
            selection.removeAll()
            guard !store.scanning else { return }
            let roots = store.roots
            let job = Task.detached(priority:.utility) { try Cleanup.analyze(roots) }
            await withTaskCancellationHandler {
                do {
                    let result = try await job.value
                    guard !Task.isCancelled else { return }
                    review = result
                    waiting = false
                    if tab == .available && available.isEmpty {
                        tab = !deferred.isEmpty ? .deferred : !locked.isEmpty ? .locked : .available
                    } else if tab == .deferred && deferred.isEmpty { tab = .available }
                } catch {
                    if !Task.isCancelled { waiting = false; message = tr("分析未完成，请重新扫描","Analysis incomplete. Please rescan.") }
                }
            } onCancel: { job.cancel() }
        }
        .sheet(isPresented:$showAudit) {
            if let review, let project = review.items.first(where:{ $0.kind == .projectData }) {
                ProjectAuditSheet(review:review,project:project)
            }
        }
        .sheet(isPresented:$store.previewing) {
            PreviewSheet(items:pending) {
                store.previewing = false
                perform(pending)
            }
        }
        .alert(tr("放回原来的位置？","Restore to original location?"),isPresented:Binding(get:{ restoring != nil },set:{ if !$0 { restoring = nil } }),presenting:restoring) { record in
            Button(tr("取消","Cancel"),role:.cancel) {}
            Button(tr("放回","Put Back")) { restore(record) }
        } message: { record in Text(record.path+tr("\n遇到同名文件会停止，不会覆盖。","\nExisting files will not be overwritten.")) }
    }

    private var summary: some View {
        let now = available.reduce(Int64(0)) { $0+$1.bytes }
        let later = deferred.reduce(Int64(0)) { $0+$1.bytes }
        let retained = max(0,(review?.total ?? 0) - now - later)
        return HStack(spacing:14) {
            metric(tr("当前可选","Available"), now, "sparkles", mint)
            Divider().frame(height:44)
            metric(tr("退出应用后复查","After quitting"), later, "clock", amber)
            Divider().frame(height:44)
            metric(tr("其余保留","Retained"), retained, "lock.shield", muted)
            if review?.items.contains(where:{ $0.kind == .projectData }) == true {
                Button { showAudit = true } label: {
                    Label(tr("项目分析","Project review"),systemImage:"doc.text.magnifyingglass")
                }.disabled(store.busy).help(tr("查看 Antigravity 大文件与保留原因","Review large Antigravity files and why they are kept"))
            }
        }.padding(.horizontal,20).padding(.vertical,18).card()
    }

    private func metric(_ title:String,_ size:Int64,_ icon:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:7) {
            Label(title,systemImage:icon).foregroundStyle(color).font(.system(size:12,weight:.medium))
            Text(waiting ? "—" : bytes(size)).font(.system(size:24,weight:.bold,design:.rounded)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func count(_ choice:SectionChoice) -> Int {
        switch choice {
        case .available: return available.count
        case .deferred: return deferred.count
        case .locked: return locked.count
        case .journal: return store.receipts.count
        }
    }
    private var choices: some View {
        HStack(spacing:8) {
            ForEach(SectionChoice.allCases,id:\.self) { value in
                let n = count(value)
                Button { tab = value } label: {
                    Text("\(tr(value.rawValue))  \(n)").font(.system(size:13,weight:.medium))
                        .padding(.horizontal,tr.english ? 4 : 9).padding(.vertical,7)
                        .foregroundStyle(tab == value ? mint : muted)
                        .background(tab == value ? mint.opacity(0.1) : .clear,in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain).disabled(store.moving)
            }
            Spacer()
            if let review, review.skipped > 0 { Text(tr("跳过 \(review.skipped) 处","\(review.skipped) skipped")).foregroundStyle(amber) }
            if tab == .available && !bulk.isEmpty {
                Button(selection.isEmpty ? tr("选中缓存和依赖","Select caches & dependencies") : tr("取消选择","Deselect all")) {
                    selection = selection.isEmpty ? Set(bulk.map(\.id)) : []
                }.disabled(store.moving)
            }
        }
    }
    private var notice: some View {
        HStack {
            Label(message,systemImage:failures.isEmpty ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(failures.isEmpty ? mint : amber)
            if !failures.isEmpty {
                Button(tr("查看详情","Details")) { details = true }.popover(isPresented:$details) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:12) {
                            ForEach(failures.indices,id:\.self) { index in Text(failures[index]).textSelection(.enabled) }
                        }.padding()
                    }.frame(width:490,height:240)
                }
            }
            Spacer()
            Button { message = "" } label: { Image(systemName:"xmark") }.buttonStyle(.plain)
        }
    }
    private var candidates: some View {
        let items = tab == .available ? available : tab == .deferred ? deferred : locked
        let caches = items.filter { $0.kind == .pythonCache }
        return Group {
            if items.isEmpty {
                ContentUnavailableView(tab == .available ? tr("未发现符合规则的目录","No eligible folders found") : tr("没有需要保护的候选项","No protected items"),
                  systemImage:"checkmark.shield",description:Text(tr("可从扫描设置中添加项目目录，检查依赖和构建缓存。","Add a project in Settings to check dependencies and build caches.")))
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(items.filter { $0.kind != .pythonCache }) { item in
                            CleanupRow(item:item,selection:$selection)
                            Divider().padding(.horizontal,16)
                        }
                        if !caches.isEmpty {
                            let ids = Set(caches.map(\.id))
                            let count = selection.intersection(ids).count
                            HStack(spacing:12) {
                                Button { showCaches.toggle() } label: {
                                    Image(systemName: showCaches ? "chevron.down" : "chevron.right")
                                    Text(tr("Python 字节码 · \(ids.count) 个缓存目录","Python bytecode · \(ids.count) folders")).fontWeight(.medium)
                                }.buttonStyle(.plain)
                                Spacer()
                                if tab == .available {
                                    Text(tr("已选 \(count)","\(count) selected")).foregroundStyle(muted)
                                    Button(count == ids.count ? tr("取消此组","Clear group") : tr("勾选此组","Select group")) {
                                        if count == ids.count { selection.subtract(ids) }
                                        else { selection.formUnion(ids) }
                                    }
                                }
                                Text(bytes(caches.reduce(0){ $0+$1.bytes })).monospacedDigit().fontWeight(.medium)
                            }.padding(17)
                            if showCaches {
                                ForEach(caches) { item in
                                    CleanupRow(item:item,selection:$selection)
                                    Divider().padding(.horizontal,16)
                                }
                            }
                        }
                    }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).card().disabled(store.moving)
    }

    private var records: some View {
        Group {
            if store.receipts.isEmpty {
                ContentUnavailableView(tr("暂无清理记录","No cleanup history"),systemImage:"clock.arrow.circlepath",description:Text(tr("移到废纸篓的项目可在这里尝试放回。","Items moved to the Trash can be restored here if still available.")))
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(store.receipts) { item in
                            HStack {
                                VStack(alignment:.leading,spacing:5) {
                                    Text((item.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(item.path)
                                    Text(tr.date(item.date)+"  ·  "+bytes(item.bytes)).foregroundStyle(muted).font(.caption)
                                }
                                Spacer()
                                Button(tr("放回","Put Back")) { restoring = item }.disabled(store.busy)
                            }.padding(16)
                            Divider()
                        }
                    }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).card()
    }
    private var footer: some View {
        HStack {
            if store.moving {
                ProgressView().controlSize(.small)
                Text(status).lineLimit(1)
            } else if tab == .available {
                VStack(alignment:.leading,spacing:5) {
                    Text(tr("已选 \(selected.count) 项  ·  ","\(selected.count) selected  ·  ")+bytes(selected.reduce(0){$0+$1.bytes})).fontWeight(.medium)
                    Text(tr("解压件、录屏副本和旧版程序须单独勾选。清空废纸篓后才可能释放空间。","Select copies and old versions individually. Space is reclaimed after emptying the Trash.")).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Button {
                    pending = selected
                    store.previewing = true
                } label: {
                    Label(tr("预览清理","Preview"),systemImage:"list.bullet.rectangle").fontWeight(.semibold)
                        .padding(.horizontal,16).frame(height:36).foregroundStyle(buttonInk)
                        .background(mint,in:RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).disabled(selected.isEmpty || store.busy).opacity(selected.isEmpty ? 0.4 : 1)
            } else if tab == .deferred {
                Text(tr("完全退出对应应用后，点右上角「重新扫描」。不会自动退出应用或移动文件。","Quit the related app and click Rescan. AgentDust will not quit apps or move files automatically.")).foregroundStyle(muted).font(.callout)
            } else if tab == .locked {
                Text(tr("这里列出部分受保护路径。其余保留还包括会话、数据库、生成文件和其他未匹配内容。","Other retained data includes sessions, databases, generated files and unmatched paths.")).foregroundStyle(muted).font(.callout)
            } else {
                Text(tr("保留最近 200 条记录。若无访问权限，可在访达的废纸篓中使用「放回」。","The last 200 records are kept. If access is denied, use Put Back in Finder’s Trash.")).foregroundStyle(muted).font(.callout)
            }
        }.frame(minHeight:43)
    }

    private func perform(_ list:[Candidate]) {
        guard !store.moving, !list.isEmpty else { return }
        store.moving = true
        message = ""
        failures = []
        Task { @MainActor in
            var done = 0
            for (index,item) in list.enumerated() {
                status = tr("重新检查占用并移到废纸篓  \(index+1) / \(list.count)  ·  \(item.name)","Checking and moving to Trash  \(index+1) / \(list.count)  ·  \(item.name)")
                do {
                    let receipt = try await Task.detached(priority:.userInitiated) { try Cleanup.trash(item) }.value
                    store.receipts = Array(([receipt] + store.receipts).prefix(200))
                    done += 1
                    do { try CleanupJournal.save(store.receipts) }
                    catch { failures.append(tr("记录保存失败，请使用访达恢复 ","Log failed. Restore in Finder · ")+item.shortPath) }
                } catch { failures.append(item.shortPath+"\n"+tr(error.localizedDescription)) }
            }
            message = tr("已移到废纸篓 \(done) 项，跳过 \(list.count-done) 项","Moved to Trash · \(done)    Skipped · \(list.count-done)")
            store.moving = false
            selection.removeAll()
            if done > 0 { tab = .journal }
            store.scan()
        }
    }
    private func restore(_ record:Receipt) {
        guard !store.busy else { return }
        store.moving = true
        status = tr("正在放回原位置…","Restoring…")
        failures = []
        Task { @MainActor in
            do {
                try await Task.detached { try Cleanup.restore(record) }.value
                store.receipts.removeAll { $0.id == record.id }
                message = tr("已放回原位置","Restored to the original location")
                do { try CleanupJournal.save(store.receipts) } catch { failures = [tr("清理记录更新失败","Could not update cleanup history.")] }
            } catch {
                failures = [tr(error.localizedDescription)]
                message = tr("未能放回","Restore failed")
            }
            store.moving = false
            store.scan()
        }
    }
}

private struct CleanupRow: View {
    @Environment(\.words) private var tr
    let item: Candidate
    @Binding var selection:Set<String>
    var body: some View {
        HStack(spacing:13) {
            if item.reason == nil {
                Toggle("",isOn:Binding(get:{selection.contains(item.id)},set:{ on in
                    if on { selection.insert(item.id) } else { selection.remove(item.id) }
                })).toggleStyle(.checkbox).labelsHidden().accessibilityLabel(item.shortPath)
            } else {
                Image(systemName:"lock.fill").foregroundStyle(muted).frame(width:14)
            }
            let color = accent(item.source)
            Image(systemName:glyph(item.source)).font(.system(size:16)).foregroundStyle(color)
                .frame(width:34,height:34).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:9))
                .help(tr(item.source))
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:8) {
                    Text(tr.display(item)).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(item.kind == .recordingCopy && item.originalRecording == nil ? tr("录屏","Recording") : tr(item.kind.rawValue))
                        .foregroundStyle(color).font(.caption).fixedSize()
                    if let archive = item.retainedArchive {
                        Button { reveal(archive) } label: {
                            Label(tr("查看安装包","Archive"),systemImage:"lock.fill").font(.caption).foregroundStyle(mint)
                        }.buttonStyle(.plain).help(archive).fixedSize()
                    }
                    if let original = item.originalRecording {
                        Button { reveal(original) } label: {
                            Label(tr("查看原件","Original"),systemImage:"lock.fill").font(.caption).foregroundStyle(mint)
                        }.buttonStyle(.plain).help(original).fixedSize()
                    }
                }
                Text(item.shortPath).font(.callout).foregroundStyle(muted).truncationMode(.middle).lineLimit(1).help(item.path)
                Text(item.reason.map { tr($0) } ?? (item.originalRecording == nil ? tr(item.kind.explanation) : tr("已逐字节核对 \(item.files) 个文件 · 保留主目录原件","\(item.files) files matched byte for byte. Original kept."))).font(.caption).foregroundStyle(item.reason == nil ? muted : amber)
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.trailing,spacing:6) {
                Text(bytes(item.bytes)).monospacedDigit().fontWeight(.medium)
                Text(item.days == 0 ? tr("24 小时内写入","Within 24 hours") : tr("\(item.days) 天前写入","\(item.days)d ago")).foregroundStyle(muted).font(.caption)
            }
            Button { reveal(item.path) } label: { Image(systemName:"arrow.up.forward.square").foregroundStyle(muted) }
                .buttonStyle(.plain).help(tr("在访达中显示","Show in Finder"))
        }.padding(.horizontal,17).padding(.vertical,9).frame(minHeight:83)
    }
}

private struct PreviewSheet: View {
    @Environment(\.words) private var tr
    var items:[Candidate]
    var confirm:()->Void
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Text(tr("确认移到废纸篓？","Move to Trash?")).font(.title2.bold())
            Text(tr("\(items.count) 项，合计 ","Selected items · \(items.count) · ")+bytes(items.reduce(0){$0+$1.bytes})+tr("。请先关闭相关应用和构建任务。",". Close related apps and build tasks first."))
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(items) { item in
                        VStack(alignment:.leading,spacing:5) {
                            HStack {
                                Text(tr(item.source)+" · "+tr(item.kind.rawValue)).bold()
                                Spacer()
                                Text(bytes(item.bytes))
                            }
                            Text(item.path).textSelection(.enabled).font(.callout).fixedSize(horizontal:false,vertical:true)
                            if let archive = item.retainedArchive {
                                Label(tr("保留安装包 · 移走前再次逐字节核对","Archive kept · Contents rechecked before removal"),systemImage:"lock.fill")
                                    .foregroundStyle(mint).font(.callout)
                                Text(archive).textSelection(.enabled).font(.caption).foregroundStyle(muted)
                                    .fixedSize(horizontal:false,vertical:true)
                                Text(tr("引用此文件路径的脚本可能需要先重新解压才能运行。","Scripts that use this path may require you to extract the file again."))
                                    .font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                            } else if let original = item.originalRecording {
                                Label(tr("保留原件 · \(item.files) 个文件已逐字节核对","Original kept · \(item.files) files compared byte for byte"),systemImage:"lock.fill")
                                    .foregroundStyle(mint).font(.callout)
                                Text(original).textSelection(.enabled).font(.caption).foregroundStyle(muted)
                                    .fixedSize(horizontal:false,vertical:true)
                                Text(tr("移走此副本后，原来引用副本路径的历史任务可能无法回放。","Past tasks using this copy’s path may no longer play back."))
                                    .font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                            } else {
                                Text(tr(item.kind.explanation)).foregroundStyle(muted).font(.caption)
                            }
                        }
                        Divider()
                    }
                }
            }.frame(height:210)
            Text(items.contains { $0.kind == .recordingCopy }
                 ? tr("移走前会重新比对录屏，原件缺失或有变动就跳过。清空废纸篓前可尝试放回。","Recordings are compared again. Copies are skipped if the original is missing or changed. Restore before emptying the Trash.")
                 : tr("会复查路径和进程占用。手动修改也会一起移走，依赖可能需联网重装。清空废纸篓前可尝试放回。","Paths and open files will be rechecked. Local edits move too. Reinstalling may require a connection. Restore before emptying the Trash."))
                .foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button(tr("取消","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("移到废纸篓","Move to Trash"), role:.destructive, action:confirm)
            }
        }.padding(25).frame(width:535).background(panel)
    }
}

private struct ProjectAuditSheet: View {
    @Environment(\.words) private var tr
    let review: Review
    let project: Candidate
    @Environment(\.dismiss) var dismiss

    private func label(_ file:Entry) -> String {
        if let copy = review.items.first(where:{ $0.path == file.path && $0.kind == .archiveCopy }) {
            return copy.reason.map { tr($0) } ?? tr("可单独勾选 · 与安装包内容一致","Manual selection · Matches archive")
        }
        if file.path.contains("/raw-backup-") { return tr("原始备份 · 保留双读校验文件","Backup · Both reads kept for verification") }
        if file.path.contains("/session/") { return tr("会话文件 · 保留","Session file · Kept") }
        if file.name == "installer.cab" { return tr("源安装包 · 保留","Source archive · Kept") }
        return tr("未确认可重建 · 保留","Rebuild unverified · Kept")
    }

    var body: some View {
        let items = review.items.filter { $0.path.hasPrefix(project.path+"/") }
        let available = items.filter { $0.reason == nil }
        let now = available.reduce(Int64(0)){ $0+$1.bytes }
        let later = items.filter(\.waitingForExit).reduce(Int64(0)){ $0+$1.bytes }
        let py = available.filter { $0.kind == .pythonCache }
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("Antigravity 项目分析","Antigravity projects")).font(.title2.bold())
                Spacer()
                Button(tr("在访达中显示","Show in Finder")) { reveal(project.path) }
                Button(tr("完成","Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            HStack(spacing:16) {
                Text(tr("项目共 ","Total ")+bytes(project.bytes))
                Text(tr("当前可选 ","Available ")+bytes(now)).foregroundStyle(mint)
                if later > 0 { Text(tr("退出后复查 ","After quitting ")+bytes(later)).foregroundStyle(amber) }
                Text(tr("保留 ","Kept ")+bytes(max(0,project.bytes-now-later))).foregroundStyle(muted)
            }.fontWeight(.medium).monospacedDigit()
            if !py.isEmpty {
                Text(tr("可选范围含 \(py.count) 个 Python 字节码目录，共 ","Includes \(py.count) Python cache folders using ")+bytes(py.reduce(0){$0+$1.bytes})+tr("，均已找到对应源码。",". All source files found."))
                    .font(.callout).foregroundStyle(muted)
            }
            Divider()
            Text(tr("大文件 · 50 MB 及以上","Large files · 50 MB and up")).font(.headline)
            ScrollView {
                LazyVStack(spacing:10) {
                    ForEach(review.largeFiles) { file in
                        HStack(spacing:12) {
                            VStack(alignment:.leading,spacing:4) {
                                Text(file.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Text(String(file.path.dropFirst(project.path.count+1))).font(.caption)
                                    .foregroundStyle(muted).lineLimit(1).truncationMode(.middle).help(file.path)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            VStack(alignment:.trailing,spacing:4) {
                                Text(bytes(file.bytes)).monospacedDigit()
                                Text(label(file)).font(.caption)
                                    .foregroundStyle(available.contains { $0.path == file.path } ? mint : muted)
                                    .frame(maxWidth:210,alignment:.trailing)
                            }
                            Button { reveal(file.path) } label: { Image(systemName:"arrow.up.forward.square") }
                                .buttonStyle(.plain).help(tr("在访达中显示","Show in Finder"))
                        }
                        Divider()
                    }
                    if review.largeFiles.isEmpty { Text(tr("未发现大文件","No large files found")).foregroundStyle(muted) }
                }
            }
            Text(tr("项目目录始终保留。返回「当前可选」手动勾选解压件，使用前可能需要重新解压。","Projects are kept. Select extracted copies in Available. You may need to extract them again."))
                .font(.callout).foregroundStyle(muted)
        }.padding(24).frame(width:650,height:535).background(panel)
    }
}
