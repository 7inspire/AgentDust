import Darwin
import Foundation

public enum CleanupKind: String, Sendable, CaseIterable {
    case dependencies = "项目依赖"
    case build = "构建缓存"
    case browser = "应用缓存"
    case catalog = "目录缓存"
    case component = "下载缓存"
    case oldCLI = "Claude 旧版"
    case archiveCopy = "安装包解压件"
    case pythonCache = "Python 字节码"
    case projectData = "项目数据"
    case recordingCopy = "录屏副本"
    case recordings = "浏览器录屏"
    case worktree = "工作树"

    public var explanation: String {
        switch self {
        case .dependencies: return "有依赖清单和锁文件，移走后需重新安装依赖"
        case .build: return "发现构建工具标记，下次构建可能变慢"
        case .browser: return "网页、代码或图形缓存，可在应用重启后重建"
        case .component: return "组件下载包，移走后可能需要重新下载"
        case .catalog: return "远程目录缓存，下次联网时需重新获取"
        case .oldCLI: return "早于当前入口指向的版本，确认无脚本固定引用后单独勾选"
        case .archiveCopy: return "与保留的 CAB 包内文件逐字节一致，使用前可能需重新解压"
        case .pythonCache: return "对应 .py 源文件均在，运行 Python 时可重新生成"
        case .projectData: return "可能含原始备份和未提交的项目文件，只供查看"
        case .recordingCopy: return "与主目录原件逐文件一致，需单独勾选"
        case .recordings: return "保留原件或未识别的录屏，不参与清理"
        case .worktree: return "仅供检查，保留仓库、分支和本地文件"
        }
    }
}

struct Identity: Codable, Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    init(_ s: stat) { device = s.st_dev; inode = s.st_ino }
    static func at(_ path: String, file:Bool = false) -> Self? {
        var s = stat()
        guard lstat(path,&s) == 0, s.st_mode & S_IFMT == (file ? S_IFREG : S_IFDIR) else { return nil }
        return Self(s)
    }
}

struct Evidence: Equatable, Sendable {
    var latest: time_t = 0
    var fingerprint: UInt64 = 0
    var unsafe = false
    mutating func include(_ s: stat, name: String) {
        latest = max(latest,s.st_mtimespec.tv_sec)
        // Process-local metadata checksum. Order independent across readdir passes.
        var hash = Hasher()
        hash.combine(name); hash.combine(s.st_dev); hash.combine(s.st_ino)
        hash.combine(s.st_ctimespec.tv_sec); hash.combine(s.st_ctimespec.tv_nsec)
        hash.combine(s.st_mtimespec.tv_sec); hash.combine(s.st_mtimespec.tv_nsec)
        hash.combine(s.st_size)
        fingerprint &+= UInt64(truncatingIfNeeded: hash.finalize())
        let label = name.lowercased()
        if [".git",".hg",".svn",".env",".ssh",".npmrc"].contains(label) ||
            label.hasPrefix(".env.") || label.hasSuffix(".key") || label.hasSuffix(".pem") ||
            ![S_IFREG,S_IFDIR,S_IFLNK].contains(s.st_mode & S_IFMT) { unsafe = true }
    }
    mutating func merge(_ other: Self) {
        latest = max(latest,other.latest)
        fingerprint &+= other.fingerprint
        unsafe = unsafe || other.unsafe
    }
}

public struct Candidate: Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let source: String
    public let kind: CleanupKind
    public let bytes: Int64
    public let files: Int
    public internal(set) var reason: String?
    var archive: ArchiveReference? = nil
    var recording: RecordingReference? = nil
    public internal(set) var waitingForExit = false
    public var days: Int { max(0, Int(Date().timeIntervalSince1970 - Double(proof.latest)) / 86400) }
    public var name: String { (path as NSString).lastPathComponent }
    public var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }
    let identity: Identity
    let parent: Identity
    let proof: Evidence
    let root: Root
}

public struct Review: Sendable {
    public let largeFiles: [Entry]
    public let items: [Candidate]
    public let skipped: Int
    public let total: Int64
}

private func regular(_ path:String) -> Bool {
    var s = stat()
    return lstat(path,&s) == 0 && s.st_mode & S_IFMT == S_IFREG
}

enum Rule {
    static let containers: Set<String> = ["node_modules",".git",".hg",".svn","checkouts","artifacts","repositories","target",".venv","venv","vendor","Pods","__pycache__",".Trash"]
    static func match(path: String, name: String, parent: String, root: Root) -> CleanupKind? {
        if let kind = ManagedRules.match(root,relative:String(path.dropFirst(root.path.count+1))) { return kind }
        if root.source != Root.custom {
            let relative = path.dropFirst(root.path.count)
            let project = ["/worktrees/","/repos/","/scratch/"].contains { relative.hasPrefix($0) }
            if !project && !(root.source == "OpenCode" && parent == root.path) { return nil }
        }
        if path.contains("/.venv/") && name != "__pycache__" { return nil }
        switch name {
        case "__pycache__":
            return PythonCache.environment(path) != nil ? .pythonCache : nil
        case "node_modules":
            guard regular(parent+"/package.json"),
                  ["package-lock.json","npm-shrinkwrap.json","yarn.lock","pnpm-lock.yaml","bun.lock","bun.lockb"]
                .contains(where:{ regular(parent+"/"+$0) }) else { return nil }
            return .dependencies
        case "target":
            return regular(parent+"/Cargo.toml") && regular(path+"/CACHEDIR.TAG") ? .build : nil
        case "debug","release":
            let build = (parent as NSString).deletingLastPathComponent
            let arch = (parent as NSString).lastPathComponent
            if ["arm64-apple-macosx","x86_64-apple-macosx"].contains(arch),
               (build as NSString).lastPathComponent == ".build",
               regular((build as NSString).deletingLastPathComponent+"/Package.swift"),
               regular(path+"/description.json") { return .build }
            return nil
        case ".pytest_cache":
            return regular(path+"/CACHEDIR.TAG") ? .build : nil
        case "cache":
            let base = parent as NSString
            if [".next",".turbo"].contains(base.lastPathComponent),
               regular(base.deletingLastPathComponent+"/package.json") { return .build }
            return nil
        default: return nil
        }
    }
}

struct CheckFailure: LocalizedError {
    let message:String
    init(_ message:String) { self.message = message }
    var errorDescription:String? { message }
}

// Commands never use a shell, stdin, hooks, optional index writes or network access.
struct Command {
    let code: Int32
    let output: Data
    let errors: Bool
    init?(_ program:String, _ arguments:[String], limit:Int = 16384) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath:program)
        p.arguments = arguments
        p.environment = ["PATH":"/usr/bin:/bin:/usr/sbin", "HOME":NSHomeDirectory(),
                         "GIT_OPTIONAL_LOCKS":"0","GIT_TERMINAL_PROMPT":"0","GIT_NO_LAZY_FETCH":"1",
                         "GIT_ALLOW_PROTOCOL":"","GIT_CONFIG_GLOBAL":"/dev/null","GIT_CONFIG_NOSYSTEM":"1"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = out
        do { try p.run() } catch { return nil }
        let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+12,execute:timeout)
        var data = Data()
        while true {
            let chunk = out.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if data.count < limit { data.append(chunk.prefix(limit-data.count)) }
        }
        p.waitUntilExit()
        timeout.cancel()
        guard p.terminationReason == .exit else { return nil }
        code = p.terminationStatus
        output = data
        errors = !data.isEmpty
    }
    static func git(_ directory:String, _ args:[String]) -> Command? {
        let git = ["/Applications/Xcode.app/Contents/Developer/usr/bin/git",
                   "/Library/Developer/CommandLineTools/usr/bin/git", "/usr/bin/git"]
            .first { FileManager.default.isExecutableFile(atPath:$0) } ?? "/usr/bin/git"
        return Command(git,["--no-optional-locks","-C",directory,
            "-c","core.fsmonitor=false","-c","core.hooksPath=/dev/null","-c","core.untrackedCache=false"]+args)
    }
}

extension Candidate {
    func gitProtection() -> String? {
        let target = kind == .pythonCache ? PythonCache.environment(path) ?? path : path
        let project = (target as NSString).deletingLastPathComponent
        let name = (target as NSString).lastPathComponent
        var repo = project
        while repo != "/" && !repo.isEmpty {
            var info = stat()
            if lstat(repo+"/.git",&info) == 0 { break }
            if errno != ENOENT { return "无法确认仓库状态" }
            repo = (repo as NSString).deletingLastPathComponent
        }
        guard repo != "/", !repo.isEmpty else { return nil }
        guard let tracked = Command.git(project,["ls-files","--cached","--",name]), tracked.code == 0 else {
            return "无法检查 Git 索引"
        }
        if tracked.errors { return "包含 Git 跟踪文件" }
        if kind != .archiveCopy {
            guard let ignored = Command.git(project,["check-ignore","-q","--",name+"/"]),
                  ignored.code == 0, !ignored.errors else { return "未被 Git 忽略或状态未知" }
        } else {
            // Even a staged deletion must not look like an untracked extraction.
            guard let committed = Command.git(project,["ls-tree","HEAD","--",name]),
                  committed.code == 0, !committed.errors else { return "文件属于提交历史或无法确认" }
        }
        // Avoid running clean/smudge programs defined by the repository.
        guard let filters = Command.git(repo,["config","--get-regexp","^filter\\..*\\.(clean|process)$"]),
              filters.code == 1, !filters.errors else { return "仓库使用自定义过滤器或配置未知" }
        guard let status = Command.git(repo,["status","--porcelain=v1",kind == .archiveCopy ? "--untracked-files=no" : "--untracked-files=normal","--ignore-submodules=all"]),
              status.code == 0 else { return "无法确认 Git 状态" }
        return status.errors ? "仓库有未提交的改动或 Git 警告" : nil
    }

    func protection(checkedEnvironment:Bool = false, signer:(String)->Bool = ManagedRules.signedCLI) -> String? {
        if kind == .projectData || kind == .recordings { return kind.explanation }
        if kind == .worktree { return days >= 14 ? "闲置至少 14 天 · 保留整棵工作树" : "近期工作树 · 保留全部代码" }
        if proof.unsafe { return "包含仓库、敏感配置或特殊文件" }
        if kind == .oldCLI {
            guard ManagedRules.olderThanCurrent(root,path:path,signer:signer) else { return "当前或更新版本，或入口及签名无法验证" }
            if days < 30 { return "安装或变更不足 30 天" }
        }
        if (!kind.needsExit || kind == .recordingCopy || kind == .archiveCopy) && days < 1 { return "24 小时内有写入" }
        if (path as NSString).resolvingSymlinksInPath != path { return "路径经过符号链接" }
        if kind == .pythonCache {
            if !PythonCache.validated(path) { return "未能确认全部字节码均有源文件" }
            if checkedEnvironment { return nil }
        }
        if kind == .browser && !ManagedRules.cacheShape(path) { return "缓存结构异常，保留原目录" }
        if kind == .catalog || kind == .component {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath:path), !names.isEmpty,
                names.allSatisfy({ child in
                    let stem = kind == .catalog ? String(child.dropLast(5)) : child
                    let valid = kind == .catalog ? child.hasSuffix(".json") && [16,40,64].contains(stem.count) :
                        child == "metadata.json" || stem.count == 64
                    return regular(path+"/"+child) && valid && (stem.allSatisfy(\.isHexDigit) || child == "metadata.json")
                }) else { return "包含无法识别的缓存文件" }
        }
        if (!kind.needsExit || kind == .recordingCopy || kind == .archiveCopy), let reason = gitProtection() { return reason }
        return nil
    }
}

public enum Cleanup {
    public static func analyze(_ roots:[Root]) throws -> Review {
        try analyze(roots,owners:Owners.current())
    }
    static func analyze(_ roots:[Root],owners:Owners,signer:(String)->Bool = ManagedRules.signedCLI) throws -> Review {
        let result = try Scanner.inventory(roots)
        var items: [Candidate] = []
        var approvedEnvironments = Set<String>()
        for var item in result.items {
            try Task.checkCancellation()
            let env = item.kind == .pythonCache ? PythonCache.environment(item.path) : nil
            if item.reason == nil {
                item.reason = item.protection(checkedEnvironment:env.map(approvedEnvironments.contains) ?? false,signer:signer)
                if let env, item.reason == nil { approvedEnvironments.insert(env) }
            }
            if item.reason == nil && item.kind == .archiveCopy {
                do { item.archive = try item.compareArchive() }
                catch is CancellationError { throw CancellationError() }
                catch { item.reason = error.localizedDescription }
            }
            if item.reason == nil && item.kind == .recordingCopy {
                do { item.recording = try item.compareRecording() }
                catch is CancellationError { throw CancellationError() }
                catch { item.reason = error.localizedDescription }
            }
            if item.reason == nil && item.kind.needsExit {
                if let running = owners.running {
                    if running.contains(item.source) {
                        item.waitingForExit = true
                        item.reason = "退出 " + item.appName + " 后重新扫描，再检查文件占用"
                    }
                } else { item.reason = "无法确认应用是否退出" }
            }
            items.append(item)
        }
        items.sort { a,b in
            if (a.reason == nil) != (b.reason == nil) { return a.reason == nil }
            return a.bytes == b.bytes ? a.path < b.path : a.bytes > b.bytes
        }
        return Review(largeFiles:result.largeFiles,items:items,skipped:result.skipped,total:result.total)
    }
}

func isLinkedWorktree(_ path:String) -> Bool {
    guard let result = Command.git(path,["rev-parse","--absolute-git-dir"]), result.code == 0,
          let location = String(data:result.output,encoding:.utf8) else { return false }
    let dir = location.trimmingCharacters(in:.newlines)
    return dir.contains("/worktrees/") && regular(dir+"/commondir") && regular(dir+"/gitdir")
}

public struct Receipt: Codable, Identifiable, Sendable {
    public let id: UUID
    public let path: String
    public let destination: String?
    public let date: Date
    public let bytes: Int64
    let identity: Identity
    let parent: Identity
    let regularFile: Bool?
}

extension Cleanup {
    public static func trash(_ item:Candidate) throws -> Receipt {
        try move(item, activeCheck: checkUsage) { url in
            var result: NSURL?
            try FileManager.default.trashItem(at:url,resultingItemURL:&result)
            return result?.path
        }
    }

    static func checkUsage(_ path:String) throws {
        let args = regular(path) ? ["-nP","-t",path] : ["-nP","-t","+D",path]
        guard let result = Command("/usr/sbin/lsof",args) else {
            throw CheckFailure("无法检查文件占用")
        }
        guard result.code == 1 && !result.errors else {
            throw CheckFailure(result.code == 0 ? "目录正在使用，请关闭相关应用" : "无法排除进程占用")
        }
    }

    static func move(_ item:Candidate, signer:(String)->Bool = ManagedRules.signedCLI, owners:()->Owners = Owners.current, activeCheck:(String)throws->Void,
                     recycle:(URL)throws->String?) throws -> Receipt {
        let parent = (item.path as NSString).deletingLastPathComponent
        guard !item.kind.informational, item.reason == nil,
              item.path.hasPrefix(item.root.path+"/"),
              item.matchesRule(),
              Identity.at(parent) == item.parent,
              Identity.at(item.path,file:item.file) == item.identity else { throw CheckFailure("目录已受保护或识别条件已变化") }
        if let reason = item.protection(signer:signer) { throw CheckFailure(reason) }
        func verifyOwner() throws {
            if item.kind.needsExit && owners().running?.contains(item.source) != false {
                throw CheckFailure("请先退出 " + item.appName + " 并重新扫描")
            }
        }
        try verifyOwner()
        try activeCheck(item.path)
        guard try Scanner.verify(item) == item.proof,
              (item.path as NSString).resolvingSymlinksInPath == item.path,
              Identity.at(parent) == item.parent,
              Identity.at(item.path,file:item.file) == item.identity else { throw CheckFailure("扫描后目录有变化，请重新分析") }
        try verifyOwner()
        if item.kind == .pythonCache && !PythonCache.validated(item.path) {
            throw CheckFailure("字节码或对应源码已变化")
        }
        if item.kind == .archiveCopy {
            guard let retained = item.archive else { throw CheckFailure("缺少安装包验证记录") }
            try activeCheck(retained.path)
            guard try item.compareArchive() == retained else { throw CheckFailure("安装包已变化") }
            try verifyOwner()
            if let reason = item.gitProtection() { throw CheckFailure(reason) }
            guard try Scanner.verify(item) == item.proof, try Candidate.stamp(retained.path) == retained.proof, Identity.at(parent) == item.parent else { throw CheckFailure("解包文件已变化") }
        }
        if item.kind == .oldCLI {
            // Re-read the link immediately before moving. Signature checks above
            // can take a moment on large executables.
            guard ManagedRules.olderThanCurrent(item.root,path:item.path,signer:signer),
                  try Scanner.verify(item) == item.proof else { throw CheckFailure("Claude 版本已变化") }
        }
        if item.kind == .recordingCopy {
            guard let retained = item.recording else { throw CheckFailure("尚未验证原件") }
            try activeCheck(retained.path)
            guard try item.compareRecording() == retained else { throw CheckFailure("原件已变化，已跳过副本") }
            try verifyOwner()
            guard Identity.at(retained.path) == retained.identity, Identity.at(item.path) == item.identity,
                  Identity.at(parent) == item.parent else { throw CheckFailure("录屏路径发生变化") }
        }
        try Task.checkCancellation()
        let destination = try recycle(URL(fileURLWithPath:item.path,isDirectory:!item.file))
        return Receipt(id:UUID(),path:item.path,destination:destination,date:Date(),bytes:item.bytes,
                       identity:item.identity,parent:item.parent,regularFile:item.file)
    }

    public static func restore(_ receipt:Receipt) throws {
        guard let from = receipt.destination, Identity.at(from,file:receipt.regularFile == true) == receipt.identity else {
            throw CheckFailure("无法访问废纸篓中的原项目，请在访达中检查或使用「放回」")
        }
        let parent = (receipt.path as NSString).deletingLastPathComponent
        guard Identity.at(parent) == receipt.parent, (parent as NSString).resolvingSymlinksInPath == parent else {
            throw CheckFailure("原父目录已更换或不存在，请在访达中手动恢复")
        }
        guard renamex_np(from,receipt.path,UInt32(RENAME_EXCL)) == 0 else {
            throw CheckFailure(errno == EEXIST ? "原位置已有同名文件，未覆盖" : "无法恢复，请在访达的废纸篓中使用「放回」")
        }
    }
}
