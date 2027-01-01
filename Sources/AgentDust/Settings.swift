import SwiftUI
import DiskCore

enum PreferenceTab:CaseIterable {
    case general, appearance, folders, about
    func label(_ tr:Words) -> String {
        switch self {
        case .general: return tr("通用","General")
        case .appearance: return tr("外观","Appearance")
        case .folders: return tr("扫描范围","Scan folders")
        case .about: return tr("关于","About")
        }
    }
    var icon:String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "circle.lefthalf.filled"
        case .folders: return "folder"
        case .about: return "info.circle"
        }
    }
}

enum Appearance:String,CaseIterable {
    case system, light, dark
    @MainActor func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named:.aqua)
        case .dark: NSApp.appearance = NSAppearance(named:.darkAqua)
        }
    }
    func label(_ tr:Words) -> String {
        switch self {
        case .system: return tr("跟随系统","System")
        case .light: return tr("浅色","Light")
        case .dark: return tr("深色","Dark")
        }
    }
}

struct Preferences: View {
    @ObservedObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.words) private var tr
    @AppStorage("compactRows") private var compact = false
    @State private var warning = false
    @State private var builtins = false

    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:8) {
                    Image(nsImage:AppArtwork.icon).resizable().frame(width:32,height:32)
                    Text(tr("设置","Settings")).font(.system(size:17,weight:.semibold))
                }.padding(.leading,6).padding(.bottom,18)
                ForEach(PreferenceTab.allCases,id:\.self) { tab in
                    SideButton(icon:tab.icon,label:tab.label(tr),selected:store.tab == tab) { store.tab = tab }
                }
                Spacer()
            }.padding(.horizontal,12).padding(.vertical,20).frame(width:188).background(rail)
            Divider()
            VStack(alignment:.leading,spacing:19) {
                HStack {
                    Text(store.tab.label(tr)).font(.title2.bold())
                    Spacer()
                    Button(tr("完成","Done")) { dismiss() }.keyboardShortcut(.defaultAction)
                }
                switch store.tab {
                case .general: general
                case .appearance: appearance
                case .folders: folders
                case .about: about
                }
                Spacer(minLength:0)
            }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }.frame(width:688,height:446).background(canvas)
    }

    private var general:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Label(tr("语言","Language"),systemImage:"globe")
                Spacer()
                Picker(tr("语言","Language"),selection:$store.language) {
                    Text(tr("跟随系统","System")).tag(AppLanguage.system)
                    Text("简体中文").tag(AppLanguage.chinese)
                    Text("English").tag(AppLanguage.english)
                }.labelsHidden().frame(width:155)
            }.padding(16).card()
            Text(tr("后台任务","Background tasks")).font(.headline)
            VStack(spacing:12) {
                scanRow(tr("启动时扫描","Scan at launch"),"power",$store.scanOnLaunch)
                Divider()
                scanRow(tr("应用运行期间每小时扫描","Scan hourly while AgentDust is open"),"clock",$store.auto)
                Divider()
                scanRow(tr("每天自动检查更新","Check for updates daily"),"arrow.down.circle",
                        Binding(get: { store.updates.automatic }, set: { store.updates.automatic = $0 }))
            }.toggleStyle(.switch).padding(16).card()
            Text(tr("自动扫描只统计占用，不会清理文件。扫描记录保留 7 天，仅存储在这台 Mac 上。",
                    "Automatic scans only measure storage. Scan history stays on this Mac for seven days."))
                .font(.callout).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
        }
    }

    private func scanRow(_ title:String,_ icon:String,_ value:Binding<Bool>) -> some View {
        HStack {
            Label(title,systemImage:icon)
            Spacer()
            Toggle(title,isOn:value).labelsHidden().accessibilityLabel(title)
        }
    }

    private var appearance:some View {
        VStack(alignment:.leading,spacing:17) {
            Text(tr("主题","Theme")).font(.headline)
            HStack(spacing:14) {
                ForEach(Appearance.allCases,id:\.self) { choice in
                    let selected = store.appearance == choice
                    Button { store.appearance = choice } label: {
                        VStack(spacing:10) {
                            ThemePreview(choice:choice)
                                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(selected ? mint : line,lineWidth:selected ? 2 : 1))
                            HStack(spacing:5) {
                                Image(systemName:selected ? "checkmark.circle.fill" : "circle")
                                Text(choice.label(tr))
                            }.foregroundStyle(selected ? mint : muted).fontWeight(selected ? .semibold : .regular)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.bottom,6)
            HStack {
                Text(tr("列表密度","List density"))
                Spacer()
                Picker(tr("列表密度","List density"),selection:$compact) {
                    Text(tr("标准","Standard")).tag(false)
                    Text(tr("紧凑","Compact")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:180)
            }.padding(15).card()
            Text(tr("调整占用明细和空间变化列表的行距。","Adjusts row spacing in storage and change lists."))
                .font(.callout).foregroundStyle(muted)
        }
    }

    private var folders:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tr("项目文件夹","Project folders")).font(.headline)
                Spacer()
                Button(tr("添加文件夹…","Add folder…"),action:add).disabled(store.busy)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:9) {
                    if store.folders.isEmpty {
                        Label(tr("尚未添加项目","No project folders yet"),systemImage:"folder")
                            .foregroundStyle(muted).frame(maxWidth:.infinity).padding(.vertical,14)
                    }
                    ForEach(store.folders,id:\.self) { path in
                        HStack {
                            Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(path)
                            Spacer()
                            Button { store.update(store.folders.filter { $0 != path }) } label: {
                                Image(systemName:"minus.circle")
                            }.buttonStyle(.plain).disabled(store.busy).help(tr("从扫描范围移除","Remove from scan"))
                        }
                    }
                    Divider()
                    DisclosureGroup(tr("内置工具目录","Built-in locations"),isExpanded:$builtins) {
                        ForEach(Root.defaults(),id:\.path) { root in
                            HStack(alignment:.top) {
                                Text(root.source).foregroundStyle(accent(root.source)).frame(width:92,alignment:.leading)
                                Text((root.path as NSString).abbreviatingWithTildeInPath)
                                    .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                            }.font(.caption).padding(.vertical,3)
                        }
                    }
                }.padding(14)
            }.card()
            if warning {
                Text(tr("已跳过范围过大或与现有范围重叠的路径。","Skipped overlapping or overly broad folders."))
                    .font(.callout).foregroundStyle(amber)
            }
            Text(tr("可添加项目或其父目录。更改扫描范围会重置历史对比，移除路径不会删除文件。",
                    "Add a project or its parent folder. Changes reset comparisons. Removing a folder leaves its files intact."))
                .foregroundStyle(muted).font(.callout).fixedSize(horizontal:false,vertical:true)
        }
    }

    private var about:some View {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.5.4"
        let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "10"
        return VStack(spacing:10) {
            Image(nsImage:AppArtwork.icon).resizable().frame(width:86,height:86)
            Text("AgentDust").font(.system(size:24,weight:.bold,design:.rounded))
            Text(tr("版本 ","Version ")+version+" (\(build))").foregroundStyle(muted).textSelection(.enabled)
            Button(tr("检查更新…","Check for Updates…")) { store.updates.check() }
            Text(tr("查看 AI 工具的磁盘占用，追踪变化并手动清理。","Track storage used by AI tools and review files for cleanup."))
                .multilineTextAlignment(.center).padding(.bottom,10)
            VStack(alignment:.leading,spacing:12) {
                Label(tr("仅在本机分析，清理前需手动确认。","Local analysis. Cleanup requires confirmation."),systemImage:"lock.shield")
                Divider()
                Label(tr("保留最近 200 条清理记录，可尝试从废纸篓放回。","Up to 200 Trash records are kept for possible recovery."),systemImage:"arrow.uturn.backward")
            }.font(.callout).frame(maxWidth:.infinity,alignment:.leading).padding(15).card()
        }.frame(maxWidth:.infinity)
    }

    private func add() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = true
        picker.prompt = tr("添加","Add")
        guard picker.runModal() == .OK else { return }
        warning = false
        var paths = store.folders
        let builtinPaths = Root.defaults().map(\.path)
        for url in picker.urls {
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard path != "/", path != NSHomeDirectory(), !(paths + builtinPaths).contains(where: {
                $0 == path || path.hasPrefix($0+"/") || $0.hasPrefix(path+"/")
            }) else { warning = true; continue }
            paths.append(path)
        }
        store.update(paths)
    }
}

private struct ThemePreview:View {
    let choice:Appearance
    var body:some View {
        ZStack {
            sample(dark:choice == .dark)
            if choice == .system {
                sample(dark:true).mask(alignment:.trailing) {
                    GeometryReader { geo in
                        Rectangle().frame(width:geo.size.width/2).offset(x:geo.size.width/2)
                    }
                }
            }
        }.frame(height:85).clipShape(RoundedRectangle(cornerRadius:9))
    }
    private func sample(dark:Bool) -> some View {
        let ink = Color(dark ? 0xB9C2D0 : 0x627180)
        let tint = Color(dark ? 0x6AE3BD : 0x108266)
        return HStack(spacing:0) {
            VStack(spacing:6) {
                HStack(spacing:3) {
                    ForEach(0..<3) { _ in Circle().fill(ink.opacity(0.65)).frame(width:4,height:4) }
                }.padding(.bottom,3)
                ForEach(0..<3) { i in Capsule().fill(i == 0 ? tint : ink.opacity(0.4)).frame(width:20,height:4) }
                Spacer()
            }.padding(9).background(Color(dark ? 0x14161B : 0xDCE3EB))
            VStack(alignment:.leading,spacing:8) {
                Capsule().fill(ink).frame(width:34,height:5)
                ForEach(0..<3) { i in
                    HStack(spacing:5) {
                        Circle().fill(i == 0 ? tint : ink.opacity(0.55)).frame(width:7,height:7)
                        Capsule().fill(ink.opacity(0.28)).frame(height:4)
                    }
                }
            }.padding(11)
        }.background(Color(dark ? 0x262A31 : 0xFFFFFF))
    }
}
