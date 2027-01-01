import SwiftUI
import DiskCore

// The former AgentDisk bundle may still be registered under the same ID.
// Resolve our own artwork rather than relying on the Launch Services cache.
@MainActor
enum AppArtwork {
    static let icon: NSImage = {
        if let file = Bundle.main.object(forInfoDictionaryKey:"CFBundleIconFile") as? String,
           let url = Bundle.main.url(forResource:file,withExtension:nil),
           let image = NSImage(contentsOf:url) { return image }
        return NSApp.applicationIconImage
    }()
}

@main
struct AgentDustApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        Window("AgentDust", id: "main") {
            Dashboard(store: store)
                .frame(minWidth: 930, minHeight: 650)
                .environment(\.words,store.language.words)
                .environment(\.locale,store.language.words.locale)
                .tint(mint)
                .onAppear {
                    NSApp.applicationIconImage = AppArtwork.icon
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    store.appearance.apply()
                    store.updates.start(store)
                    if !store.started && store.scanOnLaunch { store.scan() }
                }
        }
        .defaultSize(width: 1060, height: 740)
        .windowStyle(.hiddenTitleBar)
        .commands { AppCommands(store:store) }
        MenuBarExtra("AgentDust", systemImage: "internaldrive") {
            Tray(store: store)
                .environment(\.words,store.language.words)
                .environment(\.locale,store.language.words.locale)
        }
    }
}

struct AppCommands: Commands {
    @ObservedObject var store:Store
    @Environment(\.openWindow) var open
    private func present(_ tab:PreferenceTab) {
        open(id:"main")
        NSApp.activate(ignoringOtherApps:true)
        store.showSettings(tab)
    }
    var body: some Commands {
        let tr = store.language.words
        CommandGroup(replacing:.appInfo) {
            Button(tr("关于 AgentDust","About AgentDust")) { present(.about) }
                .disabled(store.moving || store.previewing)
            Button(tr("检查更新…","Check for Updates…")) { store.updates.check() }
                .disabled(store.moving || store.previewing)
        }
        CommandGroup(replacing:.appSettings) {
            Button(tr("设置…","Settings…")) { present(.general) }
                .keyboardShortcut(",").disabled(store.moving || store.previewing)
        }
        CommandGroup(replacing:.newItem) {
            Button(tr("重新扫描","Rescan")) { store.scan() }.keyboardShortcut("r").disabled(store.busy)
        }
    }
}

struct Tray: View {
    @Environment(\.words) private var tr
    @ObservedObject var store: Store
    @Environment(\.openWindow) var open
    var body: some View {
        Text("AgentDust  ·  " + (store.scanning ? tr("正在扫描…","Scanning…") : bytes(store.latest?.total ?? 0)))
        ForEach(store.groups) { g in Text("\(tr(g.id))    \(bytes(g.size))") }
        Divider()
        Button(tr("打开 AgentDust","Open AgentDust")) { open(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        Button(tr("重新扫描","Rescan")) { store.scan() }.disabled(store.busy)
        Button(tr("设置…","Settings…")) {
            open(id:"main")
            NSApp.activate(ignoringOtherApps:true)
            store.showSettings(.general)
        }.disabled(store.moving || store.previewing)
        Button(tr("检查更新…","Check for Updates…")) { store.updates.check() }
            .disabled(store.moving || store.previewing)
        Button(tr("退出","Quit")) { NSApp.terminate(nil) }
    }
}

struct GroupSize: Identifiable {
    var id: String
    var size: Int64
}

enum Page: Hashable {
    case overview, changes, workspaces, cleanup, source(String)
    var title: String {
        switch self {
        case .cleanup: return "智能清理"
        case .overview: return "存储概览"
        case .changes: return "空间变化"
        case .workspaces: return "项目目录"
        case .source(let name): return name
        }
    }
}

@MainActor
final class Store: ObservableObject {
    let updates = Updates()
    @Published var history = History()
    @Published var scanning = false
    @Published var settings = false
    @Published var tab = PreferenceTab.general
    @Published var language = AppLanguage(rawValue:UserDefaults.standard.string(forKey:"language") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(language.rawValue,forKey:"language") }
    }
    @Published var appearance = Appearance(rawValue:UserDefaults.standard.string(forKey:"appearance") ?? "") ?? .dark {
        didSet {
            UserDefaults.standard.set(appearance.rawValue,forKey:"appearance")
            appearance.apply()
        }
    }
    @Published var scanOnLaunch = UserDefaults.standard.object(forKey:"scanOnLaunch") as? Bool ?? true {
        didSet { UserDefaults.standard.set(scanOnLaunch,forKey:"scanOnLaunch") }
    }
    func showSettings(_ section:PreferenceTab) {
        guard !moving && !previewing else { return }
        tab = section
        settings = true
    }
    @Published var moving = false { didSet { updates.resumeIfSafe() } }
    @Published var previewing = false { didSet { updates.resumeIfSafe() } }
    @Published var receipts = CleanupJournal.load()
    var busy: Bool { scanning || moving || previewing }
    @Published var page = Page.overview
    @Published var progress = ""
    @Published var issue: String?
    @Published var folders = UserDefaults.standard.stringArray(forKey: "folders") ?? []
    @Published var auto = UserDefaults.standard.bool(forKey: "auto") {
        didSet { UserDefaults.standard.set(auto, forKey: "auto"); configureTimer() }
    }
    @Published var disk: (free: Int64, total: Int64) = (0,0)
    private var timer: Timer?
    private var task: Task<Snapshot,Error>?
    private(set) var started = false
    private let file = URL.applicationSupportDirectory.appending(path: "AgentDisk/history.json")
    var latest: Snapshot? { history.latest }
    var roots: [Root] { Root.defaults() + folders.map { Root($0,Root.custom) } }
    var groups: [GroupSize] {
        var totals: [String:Int64] = [:]
        for item in latest?.entries ?? [] { totals[item.source, default: 0] += item.bytes }
        let sizes = totals.map { GroupSize(id: $0.key, size: $0.value) }
        return sizes.sorted { a,b in
            if a.size == b.size { return a.id < b.id }
            return a.size > b.size
        }
    }
    init() {
        if let data = try? Data(contentsOf: file), let prior = try? JSONDecoder().decode(History.self, from: data),
           prior.latest?.roots == roots { history = prior }
        configureTimer()
        refreshDisk()
    }
    func refreshDisk() {
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let free = attrs[.systemFreeSize] as? NSNumber, let total = attrs[.systemSize] as? NSNumber {
            disk = (free.int64Value, total.int64Value)
        }
    }
    func configureTimer() {
        timer?.invalidate()
        if auto {
            timer = .scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.scan() }
            }
        }
    }
    func update(_ paths: [String]) {
        guard !busy, paths != folders else { return }
        folders = paths
        UserDefaults.standard.set(paths, forKey: "folders")
        history = History()
        page = .overview
        scan()
    }
    func stop() { task?.cancel() }
    func scan() {
        guard !busy else { return }
        started = true
        scanning = true
        issue = nil
        let targets = roots
        let operation = Task.detached(priority: .utility) { [weak self] in
            try Scanner.scan(targets) { [weak self] name in
                Task { @MainActor in self?.progress = name }
            }
        }
        task = operation
        Task {
            defer { scanning = false; task = nil }
            do {
                let result = try await operation.value
                guard !operation.isCancelled else { return }
                history.record(result)
                refreshDisk()
                if case .source(let name) = page, !groups.contains(where: { $0.id == name }) { page = .overview }
                do {
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                        withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                    try JSONEncoder().encode(history).write(to: file, options: .atomic)
                } catch { issue = "无法保存本地历史记录" }
            } catch is CancellationError { }
              catch { issue = error.localizedDescription }
        }
    }
}
