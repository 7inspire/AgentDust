import SwiftUI
import DiskCore

struct Dashboard: View {
    @Environment(\.words) private var tr
    @ObservedObject var store: Store
    @State private var search = ""
    @State private var day = false
    @State private var byChange = false
    @State private var inspector: Entry?
    @State private var showWarnings = false
    var baseline: Snapshot? { store.history.baseline(day: day) }
    var body: some View {
        HStack(spacing:0) {
            Sidebar(store:store).disabled(store.moving)
            Rectangle().fill(line).frame(width:1)
            VStack(alignment:.leading,spacing:19) {
                header
                if store.page == .cleanup {
                    CleanupPage(store:store)
                } else if let latest = store.latest {
                    if !latest.complete || store.issue != nil {
                        Button {
                            showWarnings = true
                        } label: {
                            Label(store.issue.map { tr($0) } ?? tr("有 \(latest.skipped) 处未能统计，本次暂停对比 · 查看详情","\(latest.skipped) skipped. Comparison paused · Details"), systemImage:"exclamationmark.triangle")
                                .foregroundStyle(amber)
                        }.buttonStyle(.plain)
                        .popover(isPresented:$showWarnings) {
                            VStack(alignment:.leading) {
                                Text(store.issue.map { tr($0) } ?? tr("部分路径无法访问或在扫描时发生变化","Some paths were inaccessible or changed during scanning.")).bold()
                                ForEach(Array(latest.warnings.enumerated()),id:\.offset) { _, path in Text(path).font(.caption) }
                            }.padding().frame(maxWidth:520)
                        }
                    }
                    let all = Change.rows(latest, baseline)
                    let rows = filtered(all)
                    if store.page == .overview && latest.total > 0 {
                        Distribution(groups: store.groups, total: latest.total) { store.page = .source($0) }
                    }
                    if store.page == .changes {
                        metrics(all)
                    }
                    if case .source = store.page {
                        Text(tr("当前占用   ","Storage used   ") + bytes(rows.reduce(0) { $0+$1.bytes })).font(.title2.bold()).foregroundStyle(accent(store.page.title))
                    }
                    Listing(rows: rows, page: store.page, search:$search, byChange:$byChange,
                            baseline: baseline?.date, day:$day, inspected: $inspector)
                        .id(store.page)
                } else {
                    Spacer()
                    VStack(spacing:14) {
                        if store.scanning { ProgressView().controlSize(.large) }
                        Text(store.scanning ? tr("正在分析本地目录…","Scanning local folders…") : tr("点击扫描以建立空间基线","Click Rescan to establish a baseline.")).foregroundStyle(muted)
                    }.frame(maxWidth:.infinity)
                    Spacer()
                }
            }
            .padding(.horizontal,28).padding(.top,39).padding(.bottom,24)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }
        .background(canvas).ignoresSafeArea()
        .sheet(isPresented:$store.settings) { Preferences(store: store) }
        .sheet(item:$inspector) { entry in Inspector(entry:entry) }
        .onChange(of: store.page) { _, new in search = ""; byChange = new == .changes }
    }
    var header: some View {
        HStack {
            VStack(alignment:.leading,spacing:6) {
                Text(tr(store.page.title)).font(.system(size:25, weight:.bold))
                HStack(spacing:6) {
                    Circle().fill(store.latest?.complete == false ? amber : mint).frame(width:6,height:6)
                    if store.scanning { Text(tr("正在扫描  ","Scanning  ") + tr(store.progress)) }
                    else if let s = store.latest {
                        Text(tr("上次扫描  ","Last scan  ") + tr.date(s.date) + tr("    ·    本地扫描","    ·    Local scan"))
                    } else { Text(tr("等待扫描","Waiting to scan")) }
                }.font(.system(size:12)).foregroundStyle(muted)
            }
            Spacer()
            Button { if store.scanning { store.stop() } else { store.scan() } } label: {
                Label(store.scanning ? tr("停止扫描","Stop scan") : tr("重新扫描","Rescan"),systemImage:store.scanning ? "stop.fill" : "arrow.clockwise")
                    .font(.system(size:13,weight:.semibold)).padding(.horizontal,15).frame(height:35)
                    .foregroundStyle(buttonInk).background(mint,in: RoundedRectangle(cornerRadius:10))
            }.buttonStyle(.plain).disabled(store.moving)
        }
    }
    func filtered(_ rows: [Change]) -> [Change] {
        rows.filter { row in
            switch store.page {
            case .cleanup: return false
            case .overview: return !row.removed
            case .changes: return (row.delta ?? 0) != 0
            case .workspaces: return !row.removed && row.entry.workspace
            case .source(let name): return !row.removed && row.entry.source == name
            }
        }
    }
    func metrics(_ all: [Change]) -> some View {
        let values = all.compactMap(\.delta)
        return HStack(spacing:12) {
            metric(tr("净变化","Net change"),values.reduce(0,+),.primary)
            metric(tr("增加","Increase"),values.filter { $0>0 }.reduce(0,+),amber)
            metric(tr("减少","Decrease"),values.filter { $0<0 }.reduce(0,+),mint)
        }
    }
    func metric(_ name: String, _ value: Int64, _ color: Color) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Text(name).foregroundStyle(muted)
            Text(baseline == nil ? "—" : deltaText(value)).font(.system(size:23,weight:.semibold,design:.rounded)).foregroundStyle(color)
        }.padding(19).frame(maxWidth:.infinity,alignment:.leading).card()
    }
}

struct Distribution: View {
    @Environment(\.words) private var tr
    let groups: [GroupSize]
    let total: Int64
    let select: (String)->Void
    @State private var focused: String?
    var body: some View {
        HStack(spacing: 35) {
            ZStack {
                Circle().stroke(line,lineWidth:17)
                ForEach(groups) { group in
                    let start = Double(groups.prefix { $0.id != group.id }.reduce(Int64(0)) { $0 + $1.size }) / Double(total)
                    let portion = Double(group.size)/Double(total)
                    let gap = groups.count == 1 ? 0 : min(0.003,portion * 0.13)
                    Circle().trim(from:start+gap,to:min(1,start+portion-gap))
                        .stroke(accent(group.id), lineWidth: focused == group.id ? 21 : 17)
                        .opacity(focused == nil || focused == group.id ? 1 : 0.35)
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing:5) {
                    let active = groups.first { $0.id == focused }
                    Text(active.map { tr($0.id) } ?? tr("总占用","Total used")).font(.system(size:12,weight:.medium)).foregroundStyle(muted)
                    Text(bytes(active?.size ?? total)).font(.system(size:25,weight:.bold,design:.rounded)).minimumScaleFactor(0.6).lineLimit(1)
                }.frame(width: 122)
            }.frame(width:157,height:157).padding(.horizontal,20)
            VStack(spacing:0) {
                HStack {
                    Text(tr("来源分布","Storage by source")).font(.system(size:15,weight:.semibold))
                    Spacer()
                    Text(tr("\(groups.count) 个来源","\(groups.count) sources")).font(.caption).foregroundStyle(muted)
                }.padding(.bottom,9)
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(groups) { group in
                            Button { select(group.id) } label: {
                                HStack(spacing:10) {
                                    RoundedRectangle(cornerRadius:3).fill(accent(group.id)).frame(width:10,height:10)
                                    Text(tr(group.id)).fontWeight(.medium)
                                    Spacer()
                                    let ratio = Double(group.size) / Double(total)
                                    Text(ratio < 0.001 ? "<0.1%" : String(format:"%.1f%%",ratio*100))
                                        .foregroundStyle(muted)
                                    Text(bytes(group.size)).fontWeight(.medium).frame(width:88,alignment:.trailing)
                                    Image(systemName:"chevron.right").font(.caption2).foregroundStyle(muted)
                                }.monospacedDigit().frame(height:32).contentShape(Rectangle())
                            }.buttonStyle(.plain).onHover { on in focused = on ? group.id : nil }
                        }
                    }
                }.frame(height:min(CGFloat(groups.count)*32,160))
            }.padding(.trailing,6)
        }.padding(.horizontal,26).frame(height:228).card()
    }
}

struct Listing: View {
    @Environment(\.words) private var tr
    let rows: [Change]
    let page: Page
    @Binding var search: String
    @Binding var byChange: Bool
    let baseline: Date?
    @Binding var day: Bool
    @Binding var inspected: Entry?
    var visible: [Change] {
        rows.filter { search.isEmpty || $0.entry.shortPath.localizedCaseInsensitiveContains(search) ||
            tr($0.entry.source).localizedCaseInsensitiveContains(search) }.sorted {
                let a = byChange ? abs($0.delta ?? 0) : $0.bytes
                let b = byChange ? abs($1.delta ?? 0) : $1.bytes
                return a == b ? $0.id < $1.id : a>b
            }
    }
    var body: some View {
        let data = visible
        let maximum = max(1,data.map(\.bytes).max() ?? 1)
        VStack(spacing:12) {
            HStack(spacing:9) {
                Text(page == .changes ? tr("变化明细","Change details") : tr("占用明细","Storage details")).font(.system(size:17,weight:.semibold))
                Text("\(data.count)").font(.caption.bold()).foregroundStyle(muted).padding(.horizontal,7).padding(.vertical,3).background(line,in:Capsule())
                Spacer()
                if page == .changes {
                    Picker("",selection:$day) {
                        Text(tr("上次扫描","Last scan")).tag(false)
                        Text(tr("最接近 24 小时前","About 24 hours ago")).tag(true)
                    }.labelsHidden().frame(width:155)
                }
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(muted)
                    TextField(tr("搜索名称或路径","Search name or path"),text:$search).textFieldStyle(.plain)
                    if !search.isEmpty { Button { search="" } label:{ Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
                }.padding(.horizontal,10).frame(width:188,height:30)
                    .background(panel,in:RoundedRectangle(cornerRadius:8))
            }
            VStack(spacing:0) {
                HStack(spacing:12) {
                    Text(tr("名称与路径","Name and path")).frame(maxWidth:.infinity,alignment:.leading)
                    Text(tr("来源","Source")).frame(width:100,alignment:.leading)
                    sort(tr("占用","Size"),false).frame(width:96,alignment:.trailing)
                    sort(tr("变化","Change"),true).frame(width:89,alignment:.trailing)
                    Color.clear.frame(width:22)
                }.foregroundStyle(muted).font(.system(size:11, weight:.medium))
                    .padding(.horizontal,16).frame(height:34).background(Color.primary.opacity(0.027))
                Divider()
                if data.isEmpty {
                    ContentUnavailableView(emptyText,systemImage: "folder",description:Text(emptyDescription))
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(data) { row in
                                DiskRow(row:row, maximum:maximum) { inspected = row.entry }
                                Divider().opacity(0.6).padding(.horizontal,16)
                            }
                        }
                    }
                }
            }.frame(maxHeight:.infinity).card()
            HStack {
                Text(baseline.map { tr("对比基准  ","Compared with  ") + tr.date($0) } ?? tr("暂无可比记录，完成两次同范围扫描后显示变化","Scan the same folders twice to compare changes."))
                Spacer()
                Label(tr("分配空间估算","Allocated size"),systemImage:"info.circle").help(tr("按已分配的文件块计算，忽略符号链接。APFS 克隆可能共享磁盘块，统计值不代表可释放空间。","Counts allocated blocks and skips symlinks. APFS clones may share blocks. Actual savings can vary."))
            }.font(.system(size:11)).foregroundStyle(muted)
        }
    }
    var emptyText: String {
        if !search.isEmpty { return tr("没有匹配的路径","No matching paths") }
        if page == .changes { return baseline == nil ? tr("等待下次扫描","Waiting for the next scan") : tr("空间没有变化","No changes in storage") }
        return tr("暂无可统计的目录","No folders found")
    }
    var emptyDescription: String {
        if !search.isEmpty { return tr("换一个名称或清空搜索框","Try a different name or clear the search.") }
        if page == .changes { return tr("再次扫描后可对比各路径的占用变化","Scan again to compare storage changes by path.") }
        return tr("在扫描设置中添加本地项目文件夹","Add a local project folder in Settings.")
    }
    func sort(_ title:String, _ value:Bool) -> some View {
        Button { byChange = value } label: {
            HStack(spacing:4) {
                Text(title)
                if byChange == value { Image(systemName:"arrow.down") }
            }
        }.buttonStyle(.plain).help(value ? tr("按变化绝对值从大到小","Largest absolute change first") : tr("按占用从大到小","Largest first"))
    }
}

struct DiskRow: View {
    @Environment(\.words) private var tr
    @AppStorage("compactRows") private var compact = false
    var row: Change
    var maximum: Int64
    var inspect: () -> Void
    @State private var hover = false
    var body: some View {
        let item = row.entry
        let tint = accent(item.source)
        HStack(spacing:12) {
            HStack(spacing:11) {
                Image(systemName:item.directory ? "folder.fill" : "doc.fill").foregroundStyle(tint)
                    .font(.system(size:15)).frame(width:32,height:32)
                    .background(tint.opacity(0.10), in:RoundedRectangle(cornerRadius:9))
                VStack(alignment:.leading,spacing:4) {
                    Text(item.name).fontWeight(.medium).strikethrough(row.removed)
                    Text(item.shortPath).font(.system(size:11)).foregroundStyle(muted)
                }.lineLimit(1).truncationMode(.middle).help(item.path)
            }.frame(maxWidth:.infinity,alignment:.leading)
            Text(tr(item.source)).font(.system(size:12)).foregroundStyle(Color.primary.opacity(0.84)).frame(width:100,alignment:.leading)
            VStack(alignment:.trailing,spacing:6) {
                Text(bytes(row.bytes)).fontWeight(.medium)
                Capsule().fill(line).frame(width:78,height:4).overlay(alignment:.leading) {
                    Capsule().fill(tint).frame(width:78*Double(row.bytes)/Double(maximum))
                }
            }.frame(width:96,alignment:.trailing)
            let change = row.delta ?? 0
            Text(change == 0 ? "—" : deltaText(change)).font(.system(size:12))
                .foregroundStyle(change > 0 ? amber : change < 0 ? mint : muted).frame(width:89,alignment:.trailing)
            Button { reveal(item.path) } label: {
                Image(systemName:"arrow.up.forward.square").foregroundStyle(hover ? .primary : muted).frame(width:22,height:26)
            }.buttonStyle(.plain).help(tr("在访达中显示","Show in Finder")).disabled(row.removed)
        }.padding(.horizontal,16).frame(height:compact ? 46 : 58).monospacedDigit()
            .background(Color.primary.opacity(hover ? 0.045 : 0)).contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture { if !row.removed { if item.directory { inspect() } else { reveal(item.path) } } }
            .contextMenu {
                if item.directory && !row.removed { Button(tr("查看子目录","Browse folder"),action:inspect) }
                Button(tr("在访达中显示","Show in Finder")) { reveal(item.path) }.disabled(row.removed)
                Button(tr("复制路径","Copy path")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.path,forType:.string) }
            }
    }
}
