import Foundation
import Darwin

/// Only match these direct children of known app/profile roots. Never walk a
/// project looking for arbitrary directories named Cache, Default or GPUCache.
enum ManagedRules {
    static let caches: Set<String> = [
        "Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache",
        "DawnWebGPUCache", "GraphiteDawnCache", "GrShaderCache", "ShaderCache"
    ]
    static func match(_ root: Root, relative: String) -> CleanupKind? {
        guard root.source != Root.custom else { return nil }
        if root.source == "Codex", root.path.hasSuffix("/.codex") {
            if ["cache/remote_plugin_catalog","cache/codex_app_directory"].contains(relative) { return .catalog }
            return nil
        }
        if root.source == "Antigravity", root.path.hasSuffix("/.gemini/antigravity"),
           relative == "scratch" { return .projectData }
        if root.source == "Antigravity", relative.hasPrefix("browser_recordings/"),
           relative.split(separator:"/").count == 2,
           root.path.hasSuffix("/.gemini/antigravity-ide") || root.path.hasSuffix("/.gemini/antigravity-backup") {
            return .recordingCopy
        }
        if root.source == "Antigravity", relative == "browser_recordings",
           ["antigravity","antigravity-ide","antigravity-backup"].contains((root.path as NSString).lastPathComponent) {
            return .recordings
        }
        guard ["Antigravity","Codex","Cursor","T3 Code"].contains(root.source) else { return nil }
        let support = root.path.hasSuffix("/Library/Application Support/"+root.source)
        let cache = root.path.hasSuffix("/Library/Caches/"+root.source)
        let profile = root.source == "Antigravity" && root.path.hasSuffix("/.gemini/antigravity-browser-profile")
        guard support || cache || profile else { return nil }
        if relative == "component_crx_cache" && support { return .component }
        let parts = relative.split(separator:"/").map(String.init)
        guard let last = parts.last, caches.contains(last) else { return nil }
        let parent = Array(parts.dropLast())
        if parent.isEmpty || parent == ["Default"] ||
            (parent.count == 2 && parent[0] == "Partitions") ||
            (parent.count == 3 && parent[0] == "Default" && parent[1] == "Partitions") {
            return .browser
        }
        return nil
    }

    static func cacheShape(_ path:String) -> Bool {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath:path), !entries.isEmpty else { return false }
        let children = Set(entries)
        switch (path as NSString).lastPathComponent {
        case "Cache":
            return children.contains("Cache_Data") && children.isSubset(of:["Cache_Data","No_Vary_Search"])
                && entries.allSatisfy { Identity.at(path+"/"+$0) != nil }
        case "Code Cache":
            return children.isSubset(of:["js","wasm","electron-preload"]) && entries.allSatisfy { Identity.at(path+"/"+$0) != nil }
        default:
            return children.isSuperset(of:["index","data_0"]) && entries.allSatisfy { child in
                var s = stat()
                let valid = ["index","data_0","data_1","data_2","data_3"].contains(child) ||
                    (child.hasPrefix("f_") && child.count == 8 && child.dropFirst(2).allSatisfy(\.isHexDigit))
                return valid && lstat(path+"/"+child,&s) == 0 && s.st_mode & S_IFMT == S_IFREG
            }
        }
    }

    static func version(_ name:String) -> [Int]? {
        let pieces = name.split(separator:".",omittingEmptySubsequences:false)
        guard pieces.count == 3 else { return nil }
        let result = pieces.compactMap { Int($0) }
        guard result.count == 3, result.allSatisfy({ $0 >= 0 }), result.map(String.init).joined(separator:".") == name else { return nil }
        return result
    }

    static func claudeFile(_ root:Root, path:String, info:stat) -> Bool {
        let name = (path as NSString).lastPathComponent
        return root.source == "Claude Code" && root.path.hasSuffix("/.local/share/claude")
            && path == root.path+"/versions/"+name && version(name) != nil
            && info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o111 != 0
            && info.st_nlink == 1 && info.st_size > 0 && info.st_uid == geteuid()
    }

    static func signedCLI(_ path:String) -> Bool {
        // Fail closed on unrecognized builds, including changes in publisher identity.
        let requirement = #"identifier "com.anthropic.claude-code" and anchor apple generic and certificate leaf[subject.OU] = "Q6L2SF6YDW""#
        return Command("/usr/bin/codesign",["--verify","--strict","-R="+requirement,path])?.code == 0
    }

    static func olderThanCurrent(_ root:Root, path:String, signer:(String)->Bool = signedCLI) -> Bool {
        let local = ((root.path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        let link = local + "/bin/claude"
        var info = stat()
        guard lstat(link,&info) == 0, info.st_mode & S_IFMT == S_IFLNK else { return false }
        let current = (link as NSString).resolvingSymlinksInPath
        guard lstat(current,&info) == 0, claudeFile(root,path:current,info:info),
              let installed = version((current as NSString).lastPathComponent),
              let candidate = version((path as NSString).lastPathComponent) else { return false }
        return candidate.lexicographicallyPrecedes(installed) && signer(current) && signer(path)
    }
}

struct Owners {
    let running: Set<String>?
    init(commands:String?) {
        guard let commands else { running = nil; return }
        var result = Set<String>()
        for line in commands.lowercased().split(separator:"\n") {
            let binary = line.split(separator:"/").last ?? line
            for name in ["Codex","Antigravity","Cursor","T3 Code","ChatGPT"] {
                let app = name.lowercased()
                if line.contains("/"+app+".app/") || binary == app || binary.hasPrefix(app+" helper") ||
                    binary.hasPrefix(app+" (") {
                    result.insert(name == "ChatGPT" ? "Codex" : name)
                }
            }
        }
        running = result
    }
    static func current() -> Self {
        let limit = 2 * 1024 * 1024
        guard let result = Command("/bin/ps",["-axww","-o","comm="],limit:limit),
              result.code == 0, !result.output.isEmpty, result.output.count < limit,
              let paths = String(data:result.output,encoding:.utf8), paths.contains("/bin/ps") else {
            return Self(commands:nil)
        }
        return Self(commands:paths)
    }
}

extension CleanupKind {
    public var needsExit:Bool { self == .browser || self == .component || self == .catalog || self == .recordingCopy || self == .archiveCopy }
    public var informational:Bool { self == .worktree || self == .recordings || self == .projectData }
}

extension Candidate {
    public var appName:String { source == "Codex" ? "ChatGPT / Codex" : source }
    public var file:Bool { kind == .oldCLI || kind == .archiveCopy }
    public var canBulkSelect:Bool { !file && kind != .recordingCopy && !kind.informational && reason == nil }
    func matchesRule() -> Bool {
        if kind == .archiveCopy {
            return Candidate.archiveFor(path,root:root) != nil && (try? Candidate.stamp(path)) != nil
        }
        if file {
            var s = stat()
            return lstat(path,&s) == 0 && ManagedRules.claudeFile(root,path:path,info:s)
        }
        return Rule.match(path:path,name:name,parent:(path as NSString).deletingLastPathComponent,root:root) == kind
    }
}
